/* The stress test of imports.S's bodies (#404) and barging CS (#451), a Win64 program for Wine:
 * the arm64 engine on the runner (the addon job), and x86_64 Wine, where the same binary has
 * to pass.
 *
 * Default mode (imports=count, GW2_UI_SCALE_BARGE_CS unset): installs the standard bodies into its
 * own import table, verifies all eight slots hold the counting entries, then runs the unwind check,
 * SList fault guard check, and 8-thread + reaper stress test.
 *
 * Barging mode (`barge [<rounds> [<seconds>]]`, GW2_UI_SCALE_BARGE_CS=1): installs the barging
 * exact-sleeper critical section bodies, checks uncontended enter/leave, nested recursion 1..8,
 * TryEnterCriticalSection, spin-resolved zero-wake contention, 1- and 2-waiter park-and-wake
 * handoffs, GW2-shaped THREAD_PRIORITY_HIGHEST game-thread matching, and runs 17 ABOVE_NORMAL
 * worker threads + 1 NORMAL helper thread + 1 spawned THREAD_PRIORITY_HIGHEST game thread (with
 * main() idle) hammering one shared critical section.
 *
 * Probe mode (`probe [<phases> [<seconds>]]`): installs the queue's counting probe (#551) over a
 * made-up image and checks its counts through the written code (queue_fixture.h).
 *
 * Queue mode (`queue <joined|overflow|late> [<seconds>]`): installs the queue's lock-free pool (#555)
 * over a made-up image and has 17 workers append through the written jumps (lockfree_fixture.h).
 * joined: as the game does it, all done before each drain. overflow: the same with a pool of 512, so
 * most entries go to the list, and gates that close in the middle of drains. late: drains while the
 * workers append and fill. Every entry has to run once, whole and in its thread's order, and nothing
 * may wait in the first two.
 *
 * Spin mode (`spin [<rounds>]`): the game thread's spin and the reads of its priority (#735) on this
 * engine's clock and wineserver, then rounds of 1,000 enters against 8 workers, with the time they took
 * and the sleeps and wakes. Its numbers compare two builds of the addon.
 *
 *   x86_64-w64-mingw32-gcc -O2 -I addon/ui-scale -o stress.exe addon/ui-scale/test/stress.c addon/ui-scale/imports.S
 *   wine stress.exe [<rounds> [<seconds> [freed=bodies]]]
 *   wine stress.exe barge [<rounds> [<seconds>]]
 *   wine stress.exe probe [<phases> [<seconds>]]
 *   wine stress.exe queue <joined|overflow|late> [<seconds>]
 *   wine stress.exe spin [<rounds>]
 * scripts/build-addon.sh builds it. */
#include "../ui_scale.c"

#define THREADS 8
#define NCS     4
#define NPOOL   64      /* the pool list's entries, never freed */
#define NFREED  16      /* the freed list's entries, each on its own allocation */
#define MAGIC   0x5eed5eed5eed5eedull

typedef struct { SLIST_ENTRY e; volatile LONG taken; LONG64 uses; } pool_t;
typedef struct { SLIST_ENTRY e; uint64_t magic; } freed_t;

/* the two ways in: the import table (the bodies) and kernel32's exports */
typedef struct {
  DWORD (WINAPI *tid)(void);
  LPVOID (WINAPI *tls)(DWORD);
  BOOL (WINAPI *try_enter)(CRITICAL_SECTION *);
  void (WINAPI *enter)(CRITICAL_SECTION *);
  void (WINAPI *leave)(CRITICAL_SECTION *);
  PSLIST_ENTRY (WINAPI *pop)(PSLIST_HEADER);
  PSLIST_ENTRY (WINAPI *push)(PSLIST_HEADER, PSLIST_ENTRY);
  USHORT (WINAPI *depth)(PSLIST_HEADER);
} way_t;
static way_t bodies, k32;

static CRITICAL_SECTION cs[NCS];
static volatile DWORD holder[NCS];
static LONG64 inside[NCS];
static SLIST_HEADER pool_list, freed_list, guard_list;
static pool_t pool[NPOOL] __attribute__((aligned(16)));
static DWORD tls_lo, tls_hi;
static LONG64 rounds_each;
static int freed_bodies;  /* freed=bodies */
static volatile LONG failed, workers_left;
static volatile LONG64 progress[THREADS + 1];
static LONG64 waiters_seen[THREADS], counted[THREADS][NCS], pool_pops[THREADS], pool_pushes[THREADS], freed_pops[THREADS], reaped;

static void fail(const char *fmt, ...)
{
  if (InterlockedIncrement(&failed) > 20) return;
  char line[512];
  va_list a;
  va_start(a, fmt);
  vsnprintf(line, sizeof line, fmt, a);
  va_end(a);
  printf("FAIL %s\n", line);
  fflush(stdout);
}

static freed_t *new_freed(void)
{
  freed_t *f = VirtualAlloc(NULL, sizeof *f, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
  if (!f) { fail("VirtualAlloc: %lu", GetLastError()); return NULL; }
  f->magic = MAGIC;
  return f;
}

static DWORD WINAPI stress_thread(LPVOID arg)
{
  int t = (int)(intptr_t)arg;
  const way_t *w = t & 1 ? &k32 : &bodies;
  DWORD me = k32.tid();
  if (tls_lo != TLS_OUT_OF_INDEXES) TlsSetValue(tls_lo, (void *)(uintptr_t)(0x1000 + t));
  TlsSetValue(tls_hi, (void *)(uintptr_t)(0x2000 + t));
  for (LONG64 r = 0; r < rounds_each && !failed; r++) {
    int k = (int)((r * 7 + t) & (NCS - 1));
    if (r & 1) { if (!w->try_enter(&cs[k])) w->enter(&cs[k]); }
    else w->enter(&cs[k]);
    if ((DWORD)(uintptr_t)cs[k].OwningThread != me || cs[k].RecursionCount < 1)
      fail("thread %d round %lld: section %d owned by %lu, recursion %ld", t, (long long)r, k,
           (unsigned long)(uintptr_t)cs[k].OwningThread, (long)cs[k].RecursionCount);
    if (holder[k]) fail("thread %d round %lld: section %d also held by %lu", t, (long long)r, k, (unsigned long)holder[k]);
    holder[k] = me;
    if (cs[k].LockCount > 0) waiters_seen[t]++;  /* another thread waits: Leave has to wake it */
    inside[k]++;
    counted[t][k]++;
    if (!(r & 15)) {  /* recursion, through both calls */
      if (!w->try_enter(&cs[k])) fail("thread %d: TryEnterCriticalSection refused its own section", t);
      w->enter(&cs[k]);
      if (cs[k].RecursionCount != 3) fail("thread %d: recursion %ld, want 3", t, (long)cs[k].RecursionCount);
      inside[k]++;
      counted[t][k]++;
      w->leave(&cs[k]);
      w->leave(&cs[k]);
    }
    if (holder[k] != me) fail("thread %d round %lld: section %d taken over by %lu", t, (long long)r, k, (unsigned long)holder[k]);
    holder[k] = 0;
    w->leave(&cs[k]);

    if (!(r & 3)) {
      if (w->tid() != me) fail("thread %d: GetCurrentThreadId %lu, want %lu", t, (unsigned long)w->tid(), (unsigned long)me);
      SetLastError(123);
      if (tls_lo != TLS_OUT_OF_INDEXES && (w->tls(tls_lo) != (void *)(uintptr_t)(0x1000 + t) || GetLastError() != 0))
        fail("thread %d: TlsGetValue(%lu) wrong or the last error kept", t, (unsigned long)tls_lo);
      SetLastError(123);
      if (w->tls(tls_hi) != (void *)(uintptr_t)(0x2000 + t) || GetLastError() != 0)
        fail("thread %d: TlsGetValue(%lu) wrong or the last error kept", t, (unsigned long)tls_hi);
      pool_t *p = (pool_t *)w->pop(&pool_list);
      if (p) {
        pool_pops[t]++;
        if (InterlockedExchange(&p->taken, 1)) fail("thread %d: pool entry %d popped twice", t, (int)(p - pool));
        p->uses++;
        InterlockedExchange(&p->taken, 0);
        w->push(&pool_list, &p->e);
        pool_pushes[t]++;
      }
      if (w->depth(&pool_list) > NPOOL) fail("thread %d: pool depth %u", t, w->depth(&pool_list));
    }
    if ((r & 3) == 2) {
      const way_t *fw = freed_bodies ? &bodies : w;
      freed_t *f = (freed_t *)fw->pop(&freed_list);
      if (f) {
        freed_pops[t]++;
        if (f->magic != MAGIC) fail("thread %d: a freed-list entry without its mark", t);
        fw->push(&freed_list, &f->e);
      }
    }
    progress[t] = r;
  }
  InterlockedDecrement(&workers_left);
  return 0;
}

/* the ninth thread: pops from the freed list, unmaps the entry's memory and pushes a new one,
 * alternating the two ways, until the workers are done */
static DWORD WINAPI reaper(LPVOID arg)
{
  (void)arg;
  for (LONG64 n = 0; workers_left && !failed; n++) {
    const way_t *w = n & 1 && !freed_bodies ? &k32 : &bodies;
    freed_t *f = (freed_t *)w->pop(&freed_list);
    if (!f) { YieldProcessor(); continue; }
    if (f->magic != MAGIC) fail("reaper: an entry without its mark");
    if (!VirtualFree(f, 0, MEM_RELEASE)) fail("VirtualFree: %lu", GetLastError());
    reaped++;
    if ((f = new_freed())) w->push(&freed_list, &f->e);
    progress[THREADS] = n;
  }
  return 0;
}

/* flushes the guard list through kernel32 once the pop has restarted at least once, or after 10 s */
static DWORD WINAPI flusher(LPVOID arg)
{
  (void)arg;
  for (int i = 0; i < 10000 && !imp_restarts; i++) Sleep(1);
  InterlockedFlushSList(&guard_list);
  return 0;
}

/* An unwind from inside the pop's body, at its load, with the caller's rbx in the home space and
 * another rbx in the register: the unwind record has to give the caller its own back */
static void check_unwind(void)
{
  uint64_t stack[4] = { 0x140001234, 0x5eed0bb, 0, 0 };  /* the return address, then the home slot */
  CONTEXT c;
  memset(&c, 0, sizeof c);
  c.Rip = (uintptr_t)imp_slist_pop_load;
  c.Rsp = (uintptr_t)stack;
  c.Rbx = 0xbad;
  DWORD64 base = 0;
  PRUNTIME_FUNCTION f = RtlLookupFunctionEntry(c.Rip, &base, NULL);
  if (!f) { fail("the SList pop has no unwind record"); return; }
  void *data = NULL;
  DWORD64 frame = 0;
  RtlVirtualUnwind(UNW_FLAG_NHANDLER, base, c.Rip, f, &c, &data, &frame, NULL);
  printf("unwind from the pop's load: rip %p, rbx %#llx\n", (void *)c.Rip, (unsigned long long)c.Rbx);
  if (c.Rip != 0x140001234 || c.Rbx != 0x5eed0bb || c.Rsp != (uintptr_t)&stack[1])
    fail("the unwind from the pop gave rip %p rsp %p rbx %#llx", (void *)c.Rip, (void *)c.Rsp, (unsigned long long)c.Rbx);
  if (!RtlLookupFunctionEntry(imp_bodies[IMP_POP + 1], &base, NULL)) fail("the SList push has no unwind record");
}

/* After imp_guard: an access violation in the pop's body that it didn't take ends the program,
 * saying where (one in Wine's own pop is Wine's to catch) */
static LONG CALLBACK unhandled(EXCEPTION_POINTERS *e)
{
  uintptr_t rip = e->ContextRecord->Rip;
  if (e->ExceptionRecord->ExceptionCode == EXCEPTION_ACCESS_VIOLATION && rip >= imp_bodies[IMP_POP] &&
      rip < imp_bodies[IMP_POP + 1]) {
    printf("FAIL an access violation at rip %p, the pop's load is at %p\n", (void *)e->ContextRecord->Rip,
           (void *)imp_slist_pop_load);
    fflush(stdout);
    ExitProcess(3);
  }
  return EXCEPTION_CONTINUE_SEARCH;
}

#define IMP(name) extern void *__imp_##name;
IMP(GetCurrentThreadId) IMP(TlsGetValue) IMP(TryEnterCriticalSection) IMP(EnterCriticalSection)
IMP(LeaveCriticalSection) IMP(InterlockedPopEntrySList) IMP(InterlockedPushEntrySList) IMP(QueryDepthSList)
IMP(QueryPerformanceCounter)

/* ---- barging 3-state critical section tests (`imports-stress.exe barge`, #451) ---- */
#define BARGE_WORKERS 17
#define BARGE_HELPERS 1
#define BARGE_THREADS (BARGE_WORKERS + BARGE_HELPERS + 1)

typedef struct {
  CRITICAL_SECTION *cs;
  void (WINAPI *enter)(CRITICAL_SECTION *);
  void (WINAPI *leave)(CRITICAL_SECTION *);
  HANDLE held_ev, release_ev;
  DWORD tid;
} holder_ctx_t;

static DWORD WINAPI barge_holder_thread(LPVOID arg)
{
  holder_ctx_t *h = (holder_ctx_t *)arg;
  h->tid = GetCurrentThreadId();
  h->enter(h->cs);
  SetEvent(h->held_ev);
  WaitForSingleObject(h->release_ev, INFINITE);
  h->leave(h->cs);
  return 0;
}

static wait_addr_fn probe_real_wait_addr;
static wake_addr_fn probe_real_wake_single;
static const volatile void *probe_wait_target;
static HANDLE probe_wait_entered_ev;
static volatile LONG probe_wait_entered, probe_wait_returned, probe_wake_calls;

static LONG WINAPI probe_wait_addr(const volatile void *addr, const void *cmp, SIZE_T size,
                                   const LARGE_INTEGER *timeout)
{
  int hit = addr == probe_wait_target;
  if (hit) {
    InterlockedIncrement(&probe_wait_entered);
    if (probe_wait_entered_ev) SetEvent(probe_wait_entered_ev);
  }
  LONG r = probe_real_wait_addr(addr, cmp, size, timeout);
  if (hit) InterlockedIncrement(&probe_wait_returned);
  return r;
}

static void WINAPI probe_wake_single(const volatile void *addr)
{
  if (addr == probe_wait_target) InterlockedIncrement(&probe_wake_calls);
  probe_real_wake_single(addr);
}

static DWORD WINAPI barge_waiter_thread(LPVOID arg)
{
  holder_ctx_t *h = (holder_ctx_t *)arg;
  SetEvent(h->held_ev);
  h->enter(h->cs);
  h->tid = GetCurrentThreadId();
  SetEvent(h->release_ev);
  h->leave(h->cs);
  return 0;
}

typedef struct {
  CRITICAL_SECTION *cs;
  void (WINAPI *enter)(CRITICAL_SECTION *);
  void (WINAPI *leave)(CRITICAL_SECTION *);
  volatile LONG start_flag, held_flag;
} spin_ctx_t;

static DWORD WINAPI barge_short_holder(LPVOID arg)
{
  spin_ctx_t *s = (spin_ctx_t *)arg;
  while (!InterlockedCompareExchange(&s->start_flag, 0, 0)) YieldProcessor();
  s->enter(s->cs);
  InterlockedExchange(&s->held_flag, 1);
  for (int i = 0; i < 16; i++) YieldProcessor();
  s->leave(s->cs);
  return 0;
}

static void check_barge_unit(BOOL (WINAPI *try_fn)(CRITICAL_SECTION *),
                             void (WINAPI *enter_fn)(CRITICAL_SECTION *),
                             void (WINAPI *leave_fn)(CRITICAL_SECTION *),
                             const char *label)
{
  DWORD me = GetCurrentThreadId();
  CRITICAL_SECTION c, cspin;
  InitializeCriticalSection(&c);
  InitializeCriticalSectionAndSpinCount(&cspin, 4000);
  if (c.LockCount != -1 || c.RecursionCount != 0 || c.OwningThread != NULL || c.LockSemaphore != NULL)
    fail("%s: pre-initialized CS bad: LockCount=%ld rec=%ld owner=%p sem=%p", label, (long)c.LockCount,
         (long)c.RecursionCount, (void *)c.OwningThread, (void *)c.LockSemaphore);
  if (cspin.LockCount != -1 || cspin.RecursionCount != 0 || cspin.OwningThread != NULL || cspin.LockSemaphore != NULL)
    fail("%s: pre-initialized spin CS bad: LockCount=%ld rec=%ld owner=%p sem=%p", label, (long)cspin.LockCount,
         (long)cspin.RecursionCount, (void *)cspin.OwningThread, (void *)cspin.LockSemaphore);
  DeleteCriticalSection(&cspin);

  probe_wait_target = &c.LockCount;
  probe_wait_entered = probe_wait_returned = probe_wake_calls = 0;
  probe_wait_entered_ev = NULL;
  probe_real_wait_addr = imp_wait_addr;
  probe_real_wake_single = imp_wake_single;
  imp_wait_addr = probe_wait_addr;
  imp_wake_single = probe_wake_single;

  /* uncontended enter/leave */
  enter_fn(&c);
  if (c.LockCount != 0 || c.RecursionCount != 1 || (DWORD)(uintptr_t)c.OwningThread != me || c.LockSemaphore != NULL)
    fail("%s: uncontended enter: LockCount=%ld rec=%ld owner=%p want %lu sem=%p", label, (long)c.LockCount,
         (long)c.RecursionCount, (void *)c.OwningThread, (unsigned long)me, (void *)c.LockSemaphore);
  leave_fn(&c);
  if (c.LockCount != -1 || c.RecursionCount != 0 || c.OwningThread != NULL || c.LockSemaphore != NULL ||
      probe_wake_calls != 0)
    fail("%s: uncontended leave: LockCount=%ld rec=%ld owner=%p wake_calls=%ld", label, (long)c.LockCount,
         (long)c.RecursionCount, (void *)c.OwningThread, (long)probe_wake_calls);

  /* nested recursion depth 1..8 */
  for (int d = 1; d <= 8; d++) {
    if (d & 1) enter_fn(&c);
    else if (!try_fn(&c)) fail("%s: recursive TryEnter failed at depth %d", label, d);
    if (c.RecursionCount != d || c.LockCount != 0 || (DWORD)(uintptr_t)c.OwningThread != me)
      fail("%s: recursion depth %d: LockCount=%ld rec=%ld owner=%p", label, d, (long)c.LockCount,
           (long)c.RecursionCount, (void *)c.OwningThread);
  }
  for (int d = 8; d >= 2; d--) {
    leave_fn(&c);
    if (c.RecursionCount != d - 1 || c.LockCount != 0 || (DWORD)(uintptr_t)c.OwningThread != me)
      fail("%s: unwind %d: LockCount=%ld rec=%ld owner=%p", label, d, (long)c.LockCount,
           (long)c.RecursionCount, (void *)c.OwningThread);
  }
  leave_fn(&c);
  if (c.LockCount != -1 || c.RecursionCount != 0 || c.OwningThread != NULL || probe_wake_calls != 0)
    fail("%s: after depth-8 unwind: LockCount=%ld rec=%ld owner=%p wake_calls=%ld", label, (long)c.LockCount,
         (long)c.RecursionCount, (void *)c.OwningThread, (long)probe_wake_calls);

  /* TryEnterCriticalSection: free, recursive, held by another thread */
  if (!try_fn(&c) || c.LockCount != 0 || c.RecursionCount != 1)
    fail("%s: TryEnter on free CS failed", label);
  if (!try_fn(&c) || c.LockCount != 0 || c.RecursionCount != 2)
    fail("%s: TryEnter recursive failed", label);
  leave_fn(&c);
  leave_fn(&c);
  if (c.LockCount != -1 || probe_wake_calls != 0)
    fail("%s: CS not free or spurious wake after TryEnter leaves (lc=%ld wake_calls=%ld)",
         label, (long)c.LockCount, (long)probe_wake_calls);

  holder_ctx_t hctx = { &c, enter_fn, leave_fn, CreateEventA(NULL, TRUE, FALSE, NULL),
                        CreateEventA(NULL, TRUE, FALSE, NULL), 0 };
  if (!hctx.held_ev || !hctx.release_ev) {
    fail("%s: CreateEvent failed (%lu)", label, (unsigned long)GetLastError());
    if (hctx.held_ev) CloseHandle(hctx.held_ev);
    if (hctx.release_ev) CloseHandle(hctx.release_ev);
    imp_wait_addr = probe_real_wait_addr;
    imp_wake_single = probe_real_wake_single;
    probe_wait_target = NULL;
    DeleteCriticalSection(&c);
    return;
  }
  HANDLE hth = CreateThread(NULL, 0, barge_holder_thread, &hctx, 0, NULL);
  if (!hth) {
    fail("%s: CreateThread failed (%lu)", label, (unsigned long)GetLastError());
    CloseHandle(hctx.held_ev);
    CloseHandle(hctx.release_ev);
    imp_wait_addr = probe_real_wait_addr;
    imp_wake_single = probe_real_wake_single;
    probe_wait_target = NULL;
    DeleteCriticalSection(&c);
    return;
  }
  WaitForSingleObject(hctx.held_ev, INFINITE);
  if (try_fn(&c)) fail("%s: TryEnter succeeded while another thread held CS", label);
  if (c.LockCount != 0 || c.RecursionCount != 1 || (DWORD)(uintptr_t)c.OwningThread != hctx.tid)
    fail("%s: TryEnter disturbed held CS: LockCount=%ld rec=%ld owner=%p want %lu", label,
         (long)c.LockCount, (long)c.RecursionCount, (void *)c.OwningThread, (unsigned long)hctx.tid);
  SetEvent(hctx.release_ev);
  WaitForSingleObject(hth, INFINITE);
  CloseHandle(hth);
  CloseHandle(hctx.held_ev);
  CloseHandle(hctx.release_ev);
  if (c.LockCount != -1 || !try_fn(&c)) fail("%s: TryEnter after other thread left failed", label);
  leave_fn(&c);
  if (probe_wake_calls != 0) fail("%s: spurious wake after uncontended holder (%ld)", label, (long)probe_wake_calls);

  /* Spin-resolved short contention: whenever no thread parked (probe_wait_entered == 0),
   * RtlWakeAddressSingle must be called 0 times (exact sleeper tracking). */
  for (int i = 0; i < 8; i++) {
    spin_ctx_t sctx = { &c, enter_fn, leave_fn, 0, 0 };
    probe_wait_entered = probe_wait_returned = probe_wake_calls = 0;
    HANDLE sth = CreateThread(NULL, 0, barge_short_holder, &sctx, 0, NULL);
    if (!sth) { fail("%s: CreateThread for short holder failed (%lu)", label, (unsigned long)GetLastError()); break; }
    InterlockedExchange(&sctx.start_flag, 1);
    while (!InterlockedCompareExchange(&sctx.held_flag, 0, 0)) YieldProcessor();
    enter_fn(&c);
    leave_fn(&c);
    WaitForSingleObject(sth, INFINITE);
    CloseHandle(sth);
    if (probe_wait_entered == 0 && probe_wake_calls != 0)
      fail("%s: spin-resolved round %d had %ld spurious RtlWakeAddressSingle calls", label, i, (long)probe_wake_calls);
    if (c.LockCount != -1 || c.LockSemaphore != NULL)
      fail("%s: spin-resolved round %d left LockCount=%ld sem=%p", label, i, (long)c.LockCount, (void *)c.LockSemaphore);
  }

  /* Deterministic single-waiter park-and-wake handoff: waiter parks with LockCount == 6 (wake=1,
   * 1 sleeper, LockSemaphore == NULL), main's Leave makes 1 RtlWakeAddressSingle call (6 -> 3),
   * and waiter acquires 3 -> 0 and leaves 0 -> -1 with ZERO second (spurious) wake call. */
  enter_fn(&c);
  holder_ctx_t wctx = { &c, enter_fn, leave_fn, CreateEventA(NULL, TRUE, FALSE, NULL),
                        CreateEventA(NULL, TRUE, FALSE, NULL), 0 };
  probe_wait_entered_ev = CreateEventA(NULL, TRUE, FALSE, NULL);
  if (!wctx.held_ev || !wctx.release_ev || !probe_wait_entered_ev) {
    fail("%s: CreateEvent for waiter failed (%lu)", label, (unsigned long)GetLastError());
    if (wctx.held_ev) CloseHandle(wctx.held_ev);
    if (wctx.release_ev) CloseHandle(wctx.release_ev);
    if (probe_wait_entered_ev) CloseHandle(probe_wait_entered_ev);
    probe_wait_entered_ev = NULL;
    imp_wait_addr = probe_real_wait_addr;
    imp_wake_single = probe_real_wake_single;
    probe_wait_target = NULL;
    leave_fn(&c);
    DeleteCriticalSection(&c);
    return;
  }
  probe_wait_entered = probe_wait_returned = probe_wake_calls = 0;

  HANDLE wth = CreateThread(NULL, 0, barge_waiter_thread, &wctx, 0, NULL);
  if (!wth) {
    imp_wait_addr = probe_real_wait_addr;
    imp_wake_single = probe_real_wake_single;
    probe_wait_target = NULL;
    fail("%s: CreateThread for waiter failed (%lu)", label, (unsigned long)GetLastError());
    CloseHandle(wctx.held_ev);
    CloseHandle(wctx.release_ev);
    CloseHandle(probe_wait_entered_ev);
    probe_wait_entered_ev = NULL;
    leave_fn(&c);
    DeleteCriticalSection(&c);
    return;
  }
  if (WaitForSingleObject(probe_wait_entered_ev, 5000) != WAIT_OBJECT_0) {
    printf("FAIL %s: waiter did not enter RtlWaitOnAddress (LockCount=%ld)\n", label, (long)c.LockCount);
    fflush(stdout);
    ExitProcess(2);
  }
  /* Wait briefly after entering RtlWaitOnAddress so the kernel park completes, then confirm
   * RtlWaitOnAddress has not returned early and LockCount == 6 (locked, wake=1, 1 exact sleeper). */
  Sleep(20);
  if (*(volatile LONG *)&c.LockCount != 6 || c.LockSemaphore != NULL || probe_wait_entered < 1 ||
      probe_wait_returned != 0 || probe_wake_calls != 0 || WaitForSingleObject(wctx.release_ev, 0) != WAIT_TIMEOUT)
    fail("%s: waiter did not stay parked before Leave (LockCount=%ld sem=%p entered=%ld returned=%ld wakes=%ld)", label,
         (long)c.LockCount, (void *)c.LockSemaphore, (long)probe_wait_entered, (long)probe_wait_returned,
         (long)probe_wake_calls);
  leave_fn(&c);
  if (WaitForSingleObject(wctx.release_ev, 5000) != WAIT_OBJECT_0 ||
      WaitForSingleObject(wth, 5000) != WAIT_OBJECT_0) {
    printf("FAIL %s: Leave did not wake parked waiter or thread hung (entered=%ld returned=%ld)\n",
           label, (long)probe_wait_entered, (long)probe_wait_returned);
    fflush(stdout);
    ExitProcess(2);
  }
  if (probe_wait_returned < 1 || probe_wake_calls != 1)
    fail("%s: expected 1 wake for 1 parked waiter (returned=%ld wake_calls=%ld)", label,
         (long)probe_wait_returned, (long)probe_wake_calls);
  CloseHandle(wth);
  CloseHandle(wctx.held_ev);
  CloseHandle(wctx.release_ev);
  if (c.LockCount != -1 || c.RecursionCount != 0 || c.OwningThread != NULL || c.LockSemaphore != NULL)
    fail("%s: CS not free after parked waiter left: LockCount=%ld rec=%ld sem=%p", label,
         (long)c.LockCount, (long)c.RecursionCount, (void *)c.LockSemaphore);

  /* Two-waiter park-and-wake handoff: both waiters park (LockCount == 10, wake=1, 2 sleepers,
   * LockSemaphore == NULL) and drain back to LockCount == -1 after Leave. Tolerates a valid
   * mismatch retry if waiter 1 was delayed until waiter 2 registered 6 -> 10. */
  enter_fn(&c);
  holder_ctx_t w1 = { &c, enter_fn, leave_fn, CreateEventA(NULL, TRUE, FALSE, NULL),
                      CreateEventA(NULL, TRUE, FALSE, NULL), 0 };
  holder_ctx_t w2 = { &c, enter_fn, leave_fn, CreateEventA(NULL, TRUE, FALSE, NULL),
                      CreateEventA(NULL, TRUE, FALSE, NULL), 0 };
  probe_wait_entered = probe_wait_returned = probe_wake_calls = 0;
  ResetEvent(probe_wait_entered_ev);
  HANDLE t1 = (w1.held_ev && w1.release_ev && w2.held_ev && w2.release_ev)
            ? CreateThread(NULL, 0, barge_waiter_thread, &w1, 0, NULL) : NULL;
  if (!t1) {
    fail("%s: 2-waiter setup failed (%lu)", label, (unsigned long)GetLastError());
    leave_fn(&c);
  } else {
    if (WaitForSingleObject(probe_wait_entered_ev, 5000) != WAIT_OBJECT_0) {
      printf("FAIL %s: waiter 1 did not enter RtlWaitOnAddress (LockCount=%ld)\n", label, (long)c.LockCount);
      fflush(stdout);
      ExitProcess(2);
    }
    HANDLE t2 = CreateThread(NULL, 0, barge_waiter_thread, &w2, 0, NULL);
    if (!t2) {
      fail("%s: CreateThread for waiter 2 failed (%lu)", label, (unsigned long)GetLastError());
      leave_fn(&c);
      WaitForSingleObject(t1, 5000);
      CloseHandle(t1);
    } else {
      DWORD deadline = GetTickCount() + 5000;
      while ((*(volatile LONG *)&c.LockCount != 10 || probe_wait_entered < 2) && GetTickCount() < deadline)
        Sleep(1);
      Sleep(20);
      if (c.LockSemaphore != NULL || probe_wake_calls != 0 ||
          WaitForSingleObject(w1.release_ev, 0) != WAIT_TIMEOUT ||
          WaitForSingleObject(w2.release_ev, 0) != WAIT_TIMEOUT)
        fail("%s: 2 waiters disturbed held CS before Leave (LockCount=%ld sem=%p entered=%ld returned=%ld wakes=%ld)",
             label, (long)c.LockCount, (void *)c.LockSemaphore, (long)probe_wait_entered, (long)probe_wait_returned,
             (long)probe_wake_calls);
      leave_fn(&c);
      HANDLE both[2] = { t1, t2 };
      if (WaitForMultipleObjects(2, both, TRUE, 5000) != WAIT_OBJECT_0) {
        printf("FAIL %s: 2 waiters did not finish after Leave (LockCount=%ld wakes=%ld)\n",
               label, (long)c.LockCount, (long)probe_wake_calls);
        fflush(stdout);
        ExitProcess(2);
      }
      CloseHandle(t1);
      CloseHandle(t2);
      if (probe_wake_calls < 1 || c.LockCount != -1 || c.RecursionCount != 0 ||
          c.OwningThread != NULL || c.LockSemaphore != NULL)
        fail("%s: 2-waiter drain bad (lc=%ld rec=%ld sem=%p wake_calls=%ld)", label, (long)c.LockCount,
             (long)c.RecursionCount, (void *)c.LockSemaphore, (long)probe_wake_calls);
    }
  }
  if (w1.held_ev) CloseHandle(w1.held_ev);
  if (w1.release_ev) CloseHandle(w1.release_ev);
  if (w2.held_ev) CloseHandle(w2.held_ev);
  if (w2.release_ev) CloseHandle(w2.release_ev);
  CloseHandle(probe_wait_entered_ev);
  probe_wait_entered_ev = NULL;
  imp_wait_addr = probe_real_wait_addr;
  imp_wake_single = probe_real_wake_single;
  probe_wait_target = NULL;

  DeleteCriticalSection(&c);
}

static CRITICAL_SECTION barge_hot;
static volatile DWORD barge_holder_tid;
static volatile LONG barge_ready;
static LONG64 barge_inside, barge_rounds_each;
static LONG64 barge_counted[BARGE_THREADS], barge_contended[BARGE_THREADS];
static volatile LONG64 barge_progress[BARGE_THREADS];
static HANDLE barge_done_ev;
static DWORD barge_timeout_sec;

static DWORD WINAPI barge_watchdog(LPVOID arg)
{
  (void)arg;
  if (WaitForSingleObject(barge_done_ev, barge_timeout_sec * 1000) == WAIT_TIMEOUT) {
    printf("FAIL a hang: barge stress not done after %lu s. Rounds done:", (unsigned long)barge_timeout_sec);
    for (int t = 0; t < BARGE_THREADS; t++) printf(" %lld", (long long)barge_progress[t]);
    printf("\n");
    fflush(stdout);
    ExitProcess(2);
  }
  return 0;
}

static void barge_work(int t)
{
  DWORD me = GetCurrentThreadId();
  InterlockedIncrement(&barge_ready);
  while (__atomic_load_n(&barge_ready, __ATOMIC_ACQUIRE) < BARGE_THREADS && !failed) YieldProcessor();
  for (LONG64 r = 0; r < barge_rounds_each && !failed; r++) {
    if (r & 1) {
      if (!TryEnterCriticalSection(&barge_hot)) EnterCriticalSection(&barge_hot);
    } else {
      EnterCriticalSection(&barge_hot);
    }
    LONG lc = *(volatile LONG *)&barge_hot.LockCount;
    if ((DWORD)(uintptr_t)barge_hot.OwningThread != me || barge_hot.RecursionCount != 1 ||
        lc < 0 || (lc & 1) != 0 || lc == 2 || lc > 4 * (BARGE_THREADS - 1) + 2 || barge_hot.LockSemaphore != NULL)
      fail("barge thread %d round %lld: LockCount=%ld rec=%ld owner=%lu want %lu sem=%p", t, (long long)r,
           (long)lc, (long)barge_hot.RecursionCount, (unsigned long)(uintptr_t)barge_hot.OwningThread,
           (unsigned long)me, (void *)barge_hot.LockSemaphore);
    if (barge_holder_tid)
      fail("barge thread %d round %lld: section also held by %lu", t, (long long)r, (unsigned long)barge_holder_tid);
    barge_holder_tid = me;
    if (lc >= 4) barge_contended[t]++;
    barge_inside++;
    barge_counted[t]++;
    if (!(r & 15)) {
      if (!TryEnterCriticalSection(&barge_hot)) fail("barge thread %d: recursive TryEnter failed", t);
      EnterCriticalSection(&barge_hot);
      EnterCriticalSection(&barge_hot);
      LONG lc2 = *(volatile LONG *)&barge_hot.LockCount;
      if (barge_hot.RecursionCount != 4 || lc2 < 0 || (lc2 & 1) != 0 || lc2 == 2 || lc2 > 4 * (BARGE_THREADS - 1) + 2)
        fail("barge thread %d: rec=%ld LockCount=%ld", t, (long)barge_hot.RecursionCount, (long)lc2);
      barge_inside += 3;
      barge_counted[t] += 3;
      if (t == 0 && r == 0) Sleep(1);
      LeaveCriticalSection(&barge_hot);
      LeaveCriticalSection(&barge_hot);
      LeaveCriticalSection(&barge_hot);
    }
    if (barge_holder_tid != me)
      fail("barge thread %d round %lld: section taken over by %lu", t, (long long)r, (unsigned long)barge_holder_tid);
    barge_holder_tid = 0;
    LeaveCriticalSection(&barge_hot);
    barge_progress[t] = r;
  }
}

static DWORD barge_worker_tids[BARGE_WORKERS];
static DWORD barge_helper_tid;
static DWORD barge_game_tid;

static DWORD WINAPI barge_worker(LPVOID arg)
{
  int idx = (int)(intptr_t)arg;
  if (!SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL) ||
      GetThreadPriority(GetCurrentThread()) != THREAD_PRIORITY_ABOVE_NORMAL)
    fail("barge worker %d: SetThreadPriority(ABOVE_NORMAL) failed (prio=%d)", idx,
         GetThreadPriority(GetCurrentThread()));
  barge_worker_tids[idx - 1] = GetCurrentThreadId();
  barge_work(idx);
  return 0;
}

static DWORD WINAPI barge_helper(LPVOID arg)
{
  int idx = (int)(intptr_t)arg;
  if (GetThreadPriority(GetCurrentThread()) != THREAD_PRIORITY_NORMAL)
    fail("barge helper: expected THREAD_PRIORITY_NORMAL, got %d", GetThreadPriority(GetCurrentThread()));
  barge_helper_tid = GetCurrentThreadId();
  barge_work(idx);
  return 0;
}

static DWORD WINAPI barge_game_thread(LPVOID arg)
{
  (void)arg;
  if (!SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST) ||
      GetThreadPriority(GetCurrentThread()) != THREAD_PRIORITY_HIGHEST)
    fail("barge game thread: SetThreadPriority(HIGHEST) failed (prio=%d)", GetThreadPriority(GetCurrentThread()));
  barge_game_tid = GetCurrentThreadId();
  barge_work(0);
  return 0;
}

/* Deterministic GW2-shaped layout check (#469, #473): DllMain startup thread stays idle, an
 * ABOVE_NORMAL (+1) worker and a NORMAL (0) helper contend and stay on worker spin, then a spawned
 * THREAD_PRIORITY_HIGHEST (+2) game thread contends and is identified into imp_main_tid (gets main
 * spin) while the ABOVE_NORMAL holder stays on worker spin. */
typedef struct {
  CRITICAL_SECTION *cs;
  HANDLE held_ev, done_ev;
  int rounds, prio;
  DWORD tid;
  int final_is_main;
} gw2_drive_t;

static DWORD WINAPI gw2_holder_thread(LPVOID arg)
{
  gw2_drive_t *d = (gw2_drive_t *)arg;
  if (!SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL) ||
      GetThreadPriority(GetCurrentThread()) != THREAD_PRIORITY_ABOVE_NORMAL)
    fail("gw2 layout holder: SetThreadPriority(ABOVE_NORMAL) failed");
  d->tid = GetCurrentThreadId();
  for (int i = 0; i < d->rounds && !failed; i++) {
    EnterCriticalSection(d->cs);
    SetEvent(d->held_ev);
    if (WaitForSingleObject(probe_wait_entered_ev, 5000) != WAIT_OBJECT_0) {
      fail("gw2 layout holder: contender did not enter RtlWaitOnAddress on round %d", i);
      LeaveCriticalSection(d->cs);
      break;
    }
    LeaveCriticalSection(d->cs);
    if (WaitForSingleObject(d->done_ev, 5000) != WAIT_OBJECT_0) {
      fail("gw2 layout holder: contender did not finish round %d", i);
      break;
    }
  }
  d->final_is_main = barge_cs_is_main(d->cs, d->tid);
  return 0;
}

static DWORD WINAPI gw2_contender_thread(LPVOID arg)
{
  gw2_drive_t *d = (gw2_drive_t *)arg;
  if (d->prio != THREAD_PRIORITY_NORMAL) {
    if (!SetThreadPriority(GetCurrentThread(), d->prio) || GetThreadPriority(GetCurrentThread()) != d->prio)
      fail("gw2 layout contender: SetThreadPriority(%d) failed (got %d)", d->prio, GetThreadPriority(GetCurrentThread()));
  } else if (GetThreadPriority(GetCurrentThread()) != THREAD_PRIORITY_NORMAL) {
    fail("gw2 layout helper: expected THREAD_PRIORITY_NORMAL, got %d", GetThreadPriority(GetCurrentThread()));
  }
  d->tid = GetCurrentThreadId();
  for (int i = 0; i < d->rounds && !failed; i++) {
    if (WaitForSingleObject(d->held_ev, 5000) != WAIT_OBJECT_0) {
      fail("gw2 layout contender: timed out waiting for holder on round %d", i);
      break;
    }
    EnterCriticalSection(d->cs);
    LeaveCriticalSection(d->cs);
    SetEvent(d->done_ev);
  }
  d->final_is_main = barge_cs_is_main(d->cs, d->tid);
  return 0;
}

/* One phase: an ABOVE_NORMAL holder and a contender of priority prio, 8 rounds; 1 when both ran, with
 * what they saw in *h and *c */
static int gw2_layout_phase(const char *phase, CRITICAL_SECTION *cs, HANDLE held_ev, HANDLE done_ev, int prio,
                            gw2_drive_t *h, gw2_drive_t *c)
{
  *h = (gw2_drive_t){ cs, held_ev, done_ev, 8, THREAD_PRIORITY_ABOVE_NORMAL, 0, -1 };
  *c = (gw2_drive_t){ cs, held_ev, done_ev, 8, prio, 0, -1 };
  ResetEvent(held_ev);
  ResetEvent(done_ev);
  ResetEvent(probe_wait_entered_ev);
  HANDLE pair[2] = { CreateThread(NULL, 0, gw2_holder_thread, h, 0, NULL),
                     CreateThread(NULL, 0, gw2_contender_thread, c, 0, NULL) };
  int ran = pair[0] && pair[1];
  if (!ran) {
    fail("gw2 layout: CreateThread for %s phase failed (%lu)", phase, (unsigned long)GetLastError());
    for (int i = 0; i < 2; i++) if (pair[i]) WaitForSingleObject(pair[i], 5000);
  } else if (WaitForMultipleObjects(2, pair, TRUE, 15000) != WAIT_OBJECT_0) {
    printf("FAIL gw2 layout: %s phase timed out\n", phase);
    fflush(stdout);
    ExitProcess(2);
  }
  for (int i = 0; i < 2; i++) if (pair[i]) CloseHandle(pair[i]);
  return ran;
}

static void check_barge_gw2_layout(void)
{
  DWORD startup_tid = GetCurrentThreadId();
  barge_tid_reset(startup_tid);

  CRITICAL_SECTION gw2_cs;
  InitializeCriticalSection(&gw2_cs);
  HANDLE held_ev = CreateEventA(NULL, FALSE, FALSE, NULL);
  HANDLE done_ev = CreateEventA(NULL, FALSE, FALSE, NULL);
  probe_wait_entered_ev = CreateEventA(NULL, FALSE, FALSE, NULL);
  if (!held_ev || !done_ev || !probe_wait_entered_ev) {
    fail("gw2 layout: CreateEvent failed (%lu)", (unsigned long)GetLastError());
    if (held_ev) CloseHandle(held_ev);
    if (done_ev) CloseHandle(done_ev);
    if (probe_wait_entered_ev) { CloseHandle(probe_wait_entered_ev); probe_wait_entered_ev = NULL; }
    DeleteCriticalSection(&gw2_cs);
    return;
  }

  probe_wait_target = &gw2_cs.LockCount;
  probe_wait_entered = probe_wait_returned = probe_wake_calls = 0;
  probe_real_wait_addr = imp_wait_addr;
  imp_wait_addr = probe_wait_addr;

  /* 1. An ABOVE_NORMAL worker, then a NORMAL helper (0a78-shaped), contends while startup_tid is
   * idle: never promoted. */
  static const struct { const char *phase; int prio; } stay[2] =
    { { "ABOVE_NORMAL worker", THREAD_PRIORITY_ABOVE_NORMAL }, { "NORMAL helper", THREAD_PRIORITY_NORMAL } };
  gw2_drive_t h, w[2], g;
  for (int i = 0; i < 2; i++) {
    if (!gw2_layout_phase(stay[i].phase, &gw2_cs, held_ev, done_ev, stay[i].prio, &h, &w[i])) continue;
    DWORD cur_main = __atomic_load_n(&imp_main_tid, __ATOMIC_ACQUIRE);
    if (cur_main != startup_tid)
      fail("gw2 layout: %s promoted to imp_main_tid (%04lx, want startup %04lx)", stay[i].phase,
           (unsigned long)cur_main, (unsigned long)startup_tid);
    if (w[i].final_is_main != 0 || h.final_is_main != 0)
      fail("gw2 layout: %s or ABOVE_NORMAL holder classified as main (%d, holder=%d)", stay[i].phase,
           w[i].final_is_main, h.final_is_main);
  }

  /* 2. Spawned THREAD_PRIORITY_HIGHEST game thread contends: identified as main. */
  if (gw2_layout_phase("game", &gw2_cs, held_ev, done_ev, THREAD_PRIORITY_HIGHEST, &h, &g)) {
    DWORD cur_main = __atomic_load_n(&imp_main_tid, __ATOMIC_ACQUIRE);
    if (cur_main != g.tid || cur_main == startup_tid)
      fail("gw2 layout: spawned HIGHEST game thread %04lx not identified (imp_main_tid=%04lx startup=%04lx)",
           (unsigned long)g.tid, (unsigned long)cur_main, (unsigned long)startup_tid);
    if (g.final_is_main != 1 || h.final_is_main != 0)
      fail("gw2 layout: wrong classification after HIGHEST identification (game=%d holder=%d)",
           g.final_is_main, h.final_is_main);
    printf("barge cs gw2 layout: startup %04lx idle, identified HIGHEST game thread %04lx (worker %04lx and NORMAL helper %04lx stayed worker)\n",
           (unsigned long)startup_tid, (unsigned long)g.tid, (unsigned long)w[0].tid, (unsigned long)w[1].tid);
  }

  imp_wait_addr = probe_real_wait_addr;
  probe_wait_target = NULL;
  CloseHandle(probe_wait_entered_ev);
  probe_wait_entered_ev = NULL;
  CloseHandle(held_ev);
  CloseHandle(done_ev);
  DeleteCriticalSection(&gw2_cs);
}

/* The addon's install on this program's own imports, counting, with barge_cs= and fast_qpc= as given:
 * the eight slots have to point at its entries, and QueryPerformanceCounter's (whose import before the
 * install it returns) stays as it was without fast_qpc */
static void *install_counted(const char *who, const char *barge_cs, const char *fast_qpc)
{
  void *orig_qpc = __imp_QueryPerformanceCounter;
  SetEnvironmentVariableA("GW2_UI_SCALE_IMPORTS", "count");
  SetEnvironmentVariableA("GW2_UI_SCALE_BARGE_CS", barge_cs);
  SetEnvironmentVariableA("GW2_UI_SCALE_FAST_QPC", fast_qpc);
  read_config();
  imp_install((uintptr_t)GetModuleHandleW(NULL));
  void *const slots[IMP_BASE_N] = { __imp_GetCurrentThreadId, __imp_TlsGetValue, __imp_TryEnterCriticalSection,
                                    __imp_EnterCriticalSection, __imp_LeaveCriticalSection, __imp_InterlockedPopEntrySList,
                                    __imp_InterlockedPushEntrySList, __imp_QueryDepthSList };
  for (int i = 0; i < IMP_BASE_N; i++) {
    uintptr_t want = barge_cs && i >= IMP_CS_FIRST && i <= IMP_LEAVE ? imp_barge_cs_counted[i - IMP_CS_FIRST] : imp_counted[i];
    if ((uintptr_t)slots[i] != want)
      fail("%s: import slot %s is %p, want %p", who, imp_names[i], slots[i], (void *)want);
  }
  if (!fast_qpc && (__imp_QueryPerformanceCounter != orig_qpc || imp_old[IMP_QPC]))
    fail("%s: QueryPerformanceCounter was touched while GW2_UI_SCALE_FAST_QPC was unset", who);
  return orig_qpc;
}

static int run_barge_stress(LONG64 rounds, DWORD seconds)
{
  setvbuf(stdout, NULL, _IONBF, 0);
  InitializeCriticalSection(&log_lock);
  install_counted("barge", "1", NULL);
  if (!imp_wait_addr || !imp_wake_single) fail("barge: RtlWaitOnAddress or RtlWakeAddressSingle not resolved");
  if (failed) return 1;

  /* Unit checks through both the counted IAT slots and the uncounted barging bodies directly */
  check_barge_unit(TryEnterCriticalSection, EnterCriticalSection, LeaveCriticalSection, "barge counted");
  check_barge_unit((BOOL (WINAPI *)(CRITICAL_SECTION *))imp_barge_cs[0],
                   (void (WINAPI *)(CRITICAL_SECTION *))imp_barge_cs[1],
                   (void (WINAPI *)(CRITICAL_SECTION *))imp_barge_cs[2], "barge uncounted");
  check_barge_gw2_layout();
  if (failed) return 1;

  /* 17 ABOVE_NORMAL worker threads + 1 NORMAL helper thread + 1 spawned THREAD_PRIORITY_HIGHEST
   * game thread hammering one shared CS while main() (DllMain's startup thread) stays idle,
   * matching GW2's thread priorities (#469, #473). */
  DWORD startup_tid = GetCurrentThreadId();
  barge_tid_reset(startup_tid);
  LONG64 prev_main_enter = imp_main_calls[IMP_ENTER], prev_main_leave = imp_main_calls[IMP_LEAVE];
  memset(barge_worker_tids, 0, sizeof barge_worker_tids);
  barge_helper_tid = 0;
  barge_game_tid = 0;
  barge_rounds_each = rounds / BARGE_THREADS;
  if (barge_rounds_each < 1) barge_rounds_each = 1;
  barge_timeout_sec = seconds;
  barge_ready = 0;
  InitializeCriticalSection(&barge_hot);
  barge_done_ev = CreateEventA(NULL, TRUE, FALSE, NULL);
  HANDLE wd = barge_done_ev ? CreateThread(NULL, 0, barge_watchdog, NULL, 0, NULL) : NULL;
  if (!barge_done_ev || !wd) { fail("barge: watchdog setup failed (%lu)", (unsigned long)GetLastError()); return 1; }

  printf("barge cs: %d ABOVE_NORMAL workers + 1 NORMAL helper + 1 spawned HIGHEST game thread (startup %04lx idle), %lld rounds each\n",
         BARGE_WORKERS, (unsigned long)startup_tid, (long long)barge_rounds_each);
  DWORD start = GetTickCount();
  HANDLE th_all[BARGE_THREADS];
  for (int i = 0; i < BARGE_WORKERS; i++) {
    th_all[i] = CreateThread(NULL, 0, barge_worker, (LPVOID)(intptr_t)(i + 1), 0, NULL);
    if (!th_all[i]) { fail("barge: CreateThread worker %d failed (%lu)", i, (unsigned long)GetLastError()); return 1; }
  }
  th_all[BARGE_WORKERS] = CreateThread(NULL, 0, barge_helper, (LPVOID)(intptr_t)(BARGE_WORKERS + 1), 0, NULL);
  if (!th_all[BARGE_WORKERS]) { fail("barge: CreateThread helper failed (%lu)", (unsigned long)GetLastError()); return 1; }
  th_all[BARGE_WORKERS + 1] = CreateThread(NULL, 0, barge_game_thread, NULL, 0, NULL);
  if (!th_all[BARGE_WORKERS + 1]) { fail("barge: CreateThread game thread failed (%lu)", (unsigned long)GetLastError()); return 1; }
  WaitForMultipleObjects(BARGE_THREADS, th_all, TRUE, INFINITE);
  SetEvent(barge_done_ev);
  WaitForSingleObject(wd, INFINITE);
  printf("barge cs: done in %.1f s\n", (GetTickCount() - start) / 1000.0);

  for (int i = 0; i < BARGE_THREADS; i++) CloseHandle(th_all[i]);
  CloseHandle(wd);
  CloseHandle(barge_done_ev);

  LONG64 want = 0, contended_main = barge_contended[0], contended_workers = 0;
  for (int t = 0; t < BARGE_THREADS; t++) {
    want += barge_counted[t];
    if (t > 0) contended_workers += barge_contended[t];
  }
  if (barge_inside != want)
    fail("barge: shared counter %lld != expected %lld", (long long)barge_inside, (long long)want);
  if (barge_hot.LockCount != -1 || barge_hot.RecursionCount != 0 || barge_hot.OwningThread != NULL ||
      barge_hot.LockSemaphore != NULL)
    fail("barge: section not free at end: LockCount=%ld rec=%ld owner=%p sem=%p", (long)barge_hot.LockCount,
         (long)barge_hot.RecursionCount, (void *)barge_hot.OwningThread, (void *)barge_hot.LockSemaphore);
  if (contended_main + contended_workers == 0)
    fail("barge: saw no sleeper contention (LockCount >= 4 never observed)");
  DWORD final_main = __atomic_load_n(&imp_main_tid, __ATOMIC_ACQUIRE);
  for (int i = 0; i < BARGE_WORKERS; i++)
    if (final_main == barge_worker_tids[i])
      fail("barge: ABOVE_NORMAL worker %d (%04lx) was promoted to imp_main_tid", i, (unsigned long)final_main);
  if (final_main == barge_helper_tid)
    fail("barge: NORMAL helper (%04lx) was promoted to imp_main_tid", (unsigned long)final_main);
  if (barge_rounds_each >= 1000 && (final_main != barge_game_tid || final_main == startup_tid))
    fail("barge: spawned HIGHEST game thread %04lx not identified during stress (imp_main_tid=%04lx startup=%04lx)",
         (unsigned long)barge_game_tid, (unsigned long)final_main, (unsigned long)startup_tid);
  if (barge_rounds_each >= 1000 &&
      (imp_main_calls[IMP_ENTER] <= prev_main_enter || imp_main_calls[IMP_LEAVE] <= prev_main_leave))
    fail("barge: promoted game thread did not accumulate imp_main_calls (enter %lld->%lld, leave %lld->%lld)",
         (long long)prev_main_enter, (long long)imp_main_calls[IMP_ENTER],
         (long long)prev_main_leave, (long long)imp_main_calls[IMP_LEAVE]);
  if (!imp_calls[2] || !imp_calls[3] || !imp_calls[4] || !imp_main_calls[3] || !imp_main_calls[4])
    fail("barge: missing counted calls (%lld/%lld/%lld, main %lld/%lld)",
         (long long)imp_calls[2], (long long)imp_calls[3], (long long)imp_calls[4],
         (long long)imp_main_calls[3], (long long)imp_main_calls[4]);
  DeleteCriticalSection(&barge_hot);

  printf("barge cs: %lld ops, active game tid=%04lx (startup=%04lx), contended entries main=%lld workers=%lld; calls TryEnter=%lld Enter=%lld Leave=%lld (main %lld/%lld/%lld)\n",
         (long long)barge_inside, (unsigned long)final_main, (unsigned long)startup_tid,
         (long long)contended_main, (long long)contended_workers,
         (long long)imp_calls[2], (long long)imp_calls[3], (long long)imp_calls[4],
         (long long)imp_main_calls[2], (long long)imp_main_calls[3], (long long)imp_main_calls[4]);
  if (failed) { printf("barge cs stress: FAILED (%ld)\n", (long)failed); return 1; }
  printf("barge cs stress: passed\n");
  return 0;
}

/* ---- fast user-space QueryPerformanceCounter tests (`imports-stress.exe qpc`, #452) ---- */
#define QPC_THREADS 8

extern void imp_qpc_scale(void);

/* Drives a synthetic 64-bit TSC value directly through imports.S's imp_qpc_scale assembly body
 * (shl + or + sub + jb fallback + 128-bit mul + shrd + add + store) with zero C mirroring. */
static BOOL call_asm_qpc_scale(uint64_t synthetic_tsc, LARGE_INTEGER *out)
{
  uint64_t rax = (uint32_t)synthetic_tsc;
  uint64_t rdx = (uint32_t)(synthetic_tsc >> 32);
  register LARGE_INTEGER *r9 __asm__("r9") = out;
  __asm__ volatile ("call imp_qpc_scale"
                    : "+a"(rax), "+d"(rdx), "+r"(r9)
                    :
                    : "rcx", "r8", "cc", "memory");
  return (BOOL)rax;
}

static volatile LONG qpc_null_spy_calls, qpc_reset_spy_calls;
static int64_t qpc_reset_spy_val = 0x123456789abcdefll;
static BOOL WINAPI qpc_spy_old(LARGE_INTEGER *p)
{
  if (p == NULL) {
    InterlockedIncrement(&qpc_null_spy_calls);
    return 0;
  }
  InterlockedIncrement(&qpc_reset_spy_calls);
  p->QuadPart = qpc_reset_spy_val;
  return 1;
}

static int qpc_bracket_pair(BOOL (WINAPI *real_qpc)(LARGE_INTEGER *), int64_t *real_out, int64_t *fast_out)
{
  int64_t best_gap = INT64_MAX, best_real = 0, best_fast = 0;
  int ok = 0;
  for (int i = 0; i < 8; i++) {
    LARGE_INTEGER r0, f, r1;
    if (!real_qpc(&r0) || !QueryPerformanceCounter(&f) || !real_qpc(&r1)) return 0;
    if (r1.QuadPart >= r0.QuadPart && (!ok || (r1.QuadPart - r0.QuadPart) < best_gap)) {
      best_gap = r1.QuadPart - r0.QuadPart;
      best_real = r0.QuadPart + ((r1.QuadPart - r0.QuadPart) >> 1);
      best_fast = f.QuadPart;
      ok = 1;
    }
  }
  if (!ok) return 0;
  *real_out = best_real;
  *fast_out = best_fast;
  return 1;
}

static LONG64 qpc_mt_rounds;
static CRITICAL_SECTION qpc_handoff_cs;
static int64_t qpc_handoff_last;
static volatile LONG64 qpc_atomic_ts;
static HANDLE qpc_done_ev;
static DWORD qpc_timeout_sec;

static DWORD WINAPI qpc_watchdog(LPVOID arg)
{
  (void)arg;
  if (WaitForSingleObject(qpc_done_ev, qpc_timeout_sec * 1000) == WAIT_TIMEOUT) {
    printf("FAIL a hang: the stress test not done after %lu s\n", (unsigned long)qpc_timeout_sec);
    fflush(stdout);
    ExitProcess(2);
  }
  return 0;
}

static DWORD WINAPI qpc_stress_worker(LPVOID arg)
{
  int t = (int)(intptr_t)arg;
  LARGE_INTEGER prev, cur;
  if (!QueryPerformanceCounter(&prev)) { fail("qpc thread %d: initial call returned FALSE", t); return 0; }
  for (LONG64 r = 0; r < qpc_mt_rounds && !failed; r++) {
    if (!QueryPerformanceCounter(&cur)) { fail("qpc thread %d round %lld: returned FALSE", t, (long long)r); break; }
    if (cur.QuadPart < prev.QuadPart)
      fail("qpc thread %d round %lld: went backwards (%lld -> %lld)", t, (long long)r,
           (long long)prev.QuadPart, (long long)cur.QuadPart);
    prev = cur;
    /* Lock-free acquire/release handoff: verifies ordered counter read after acquire */
    if ((r & 63) == 0) {
      LONG64 seen = __atomic_load_n(&qpc_atomic_ts, __ATOMIC_ACQUIRE);
      LARGE_INTEGER after;
      if (!QueryPerformanceCounter(&after)) fail("qpc thread %d: atomic handoff QPC returned FALSE", t);
      else {
        if (after.QuadPart < seen)
          fail("qpc thread %d: acquire/release handoff went backwards (%lld -> %lld)", t,
               (long long)seen, (long long)after.QuadPart);
        if (after.QuadPart > seen)
          __atomic_store_n(&qpc_atomic_ts, after.QuadPart, __ATOMIC_RELEASE);
      }
    }
    if ((r & 4095) == 0) {
      EnterCriticalSection(&qpc_handoff_cs);
      LARGE_INTEGER now;
      if (!QueryPerformanceCounter(&now)) fail("qpc thread %d: handoff QPC returned FALSE", t);
      else if (now.QuadPart < qpc_handoff_last)
        fail("qpc thread %d: cross-thread handoff went backwards (%lld -> %lld)", t,
             (long long)qpc_handoff_last, (long long)now.QuadPart);
      else qpc_handoff_last = now.QuadPart;
      LeaveCriticalSection(&qpc_handoff_cs);
    }
  }
  return 0;
}

static int run_qpc_stress(LONG64 rounds, DWORD seconds)
{
  setvbuf(stdout, NULL, _IONBF, 0);
  InitializeCriticalSection(&log_lock);
  void *orig_qpc = install_counted("fast qpc", NULL, "1");
  int qpc_mode = -1;
  if ((uintptr_t)__imp_QueryPerformanceCounter == imp_fast_qpc_counted[QPC_MODE_SERIALIZE]) qpc_mode = QPC_MODE_SERIALIZE;
  else if ((uintptr_t)__imp_QueryPerformanceCounter == imp_fast_qpc_counted[QPC_MODE_RDTSCP]) qpc_mode = QPC_MODE_RDTSCP;
  else fail("fast qpc: import slot QueryPerformanceCounter is %p, not a fast_qpc counted body", __imp_QueryPerformanceCounter);
  if ((void *)imp_old[IMP_QPC] != orig_qpc)
    fail("fast qpc: imp_old[IMP_QPC] is %p, want %p", (void *)imp_old[IMP_QPC], orig_qpc);
  if (!imp_fast_qpc_active || !qpc_mul || qpc_shift > 63)
    fail("fast qpc: invalid state active=%d mul=%llu shift=%u", imp_fast_qpc_active,
         (unsigned long long)qpc_mul, qpc_shift);
  if (failed) return 1;

  BOOL (WINAPI *real_qpc)(LARGE_INTEGER *) = (BOOL (WINAPI *)(LARGE_INTEGER *))imp_old[IMP_QPC];
  BOOL (WINAPI *fast_uncounted)(LARGE_INTEGER *) = (BOOL (WINAPI *)(LARGE_INTEGER *))imp_fast_qpc[qpc_mode];
  LARGE_INTEGER freq;
  if (!QueryPerformanceFrequency(&freq) || freq.QuadPart <= 0) {
    fail("fast qpc: QueryPerformanceFrequency failed");
    return 1;
  }

  /* 1. Calibration accuracy against real QPC over a 200 ms Sleep interval */
  int64_t r0 = 0, f0 = 0, r1 = 0, f1 = 0;
  if (!qpc_bracket_pair(real_qpc, &r0, &f0)) fail("fast qpc: initial bracket failed");
  Sleep(200);
  if (!qpc_bracket_pair(real_qpc, &r1, &f1)) fail("fast qpc: final bracket failed");
  int64_t rdelta = r1 - r0, fdelta = f1 - f0;
  int64_t drift = fdelta >= rdelta ? fdelta - rdelta : rdelta - fdelta;
  int64_t offset0 = f0 >= r0 ? f0 - r0 : r0 - f0;
  printf("fast qpc (%s) drift over 200 ms: real=%lld fast=%lld drift=%lld ticks offset=%lld ticks (mul=%llu shift=%u)\n",
         qpc_mode == QPC_MODE_RDTSCP ? "rdtscp" : "serialize+rdtsc",
         (long long)rdelta, (long long)fdelta, (long long)drift, (long long)offset0,
         (unsigned long long)qpc_mul, qpc_shift);
  if (rdelta <= 0 || fdelta <= 0 || drift * 1000 > rdelta * 5)
    fail("fast qpc: drift %lld ticks exceeds 0.5%% of %lld", (long long)drift, (long long)rdelta);
  if (offset0 > freq.QuadPart / 20)
    fail("fast qpc: initial offset %lld ticks exceeds 50 ms", (long long)offset0);

  /* 2. Strict monotonicity across tight loops (counted IAT + uncounted body) */
  LARGE_INTEGER prev, cur;
  if (!QueryPerformanceCounter(&prev)) fail("fast qpc: tight loop start returned FALSE");
  int64_t start_ts = prev.QuadPart;
  for (LONG64 r = 0; r < rounds && !failed; r++) {
    if (!QueryPerformanceCounter(&cur)) { fail("fast qpc: tight loop returned FALSE"); break; }
    if (cur.QuadPart < prev.QuadPart)
      fail("fast qpc: tight loop went backwards at %lld (%lld -> %lld)", (long long)r,
           (long long)prev.QuadPart, (long long)cur.QuadPart);
    prev = cur;
  }
  if (prev.QuadPart <= start_ts) fail("fast qpc: tight loop did not advance (%lld)", (long long)start_ts);

  if (!fast_uncounted(&prev)) fail("fast qpc: uncounted start returned FALSE");
  for (int r = 0; r < 100000 && !failed; r++) {
    if (!fast_uncounted(&cur)) { fail("fast qpc: uncounted returned FALSE"); break; }
    if (cur.QuadPart < prev.QuadPart)
      fail("fast qpc: uncounted went backwards (%lld -> %lld)", (long long)prev.QuadPart, (long long)cur.QuadPart);
    prev = cur;
  }

  /* 3. Multi-threaded monotonicity (8 threads, lock-free acquire/release + CS-ordered handoffs) */
  qpc_mt_rounds = rounds / QPC_THREADS;
  if (qpc_mt_rounds < 1000) qpc_mt_rounds = 1000;
  qpc_timeout_sec = seconds;
  InitializeCriticalSection(&qpc_handoff_cs);
  qpc_handoff_last = 0;
  qpc_atomic_ts = 0;
  qpc_done_ev = CreateEventA(NULL, TRUE, FALSE, NULL);
  HANDLE wd = qpc_done_ev ? CreateThread(NULL, 0, qpc_watchdog, NULL, 0, NULL) : NULL;
  if (!qpc_done_ev || !wd) { fail("fast qpc: watchdog setup failed"); return 1; }
  HANDLE th[QPC_THREADS - 1];
  for (int i = 0; i < QPC_THREADS - 1; i++) {
    th[i] = CreateThread(NULL, 0, qpc_stress_worker, (LPVOID)(intptr_t)(i + 1), 0, NULL);
    if (!th[i]) { fail("fast qpc: CreateThread %d failed", i); return 1; }
  }
  qpc_stress_worker(0);
  WaitForMultipleObjects(QPC_THREADS - 1, th, TRUE, INFINITE);
  SetEvent(qpc_done_ev);
  WaitForSingleObject(wd, INFINITE);
  for (int i = 0; i < QPC_THREADS - 1; i++) CloseHandle(th[i]);
  CloseHandle(wd);
  CloseHandle(qpc_done_ev);
  DeleteCriticalSection(&qpc_handoff_cs);

  /* 4. 128-bit scaling overflow safety for large deltas (days / years / UINT64_MAX) directly
   * through imports.S's imp_qpc_scale assembly body */
  uint64_t saved_base_tsc = qpc_base_tsc, saved_mul = qpc_mul;
  int64_t saved_base_qpc = qpc_base_qpc;
  uint32_t saved_shift = qpc_shift;
  uint64_t test_mul = 0;
  uint32_t test_shift = 0;
  if (!qpc_compute_scale(10000000ull, 1536000000ull, &test_mul, &test_shift))
    fail("fast qpc: qpc_compute_scale(10M, 1.536G) failed");
  qpc_base_tsc = 0x1000000000000ull;
  qpc_base_qpc = 987654321000ll;
  qpc_mul = test_mul;
  qpc_shift = test_shift;
  const uint64_t secs[] = { 86400ull, 365ull * 86400ull, 3650ull * 86400ull, 36500ull * 86400ull };
  for (size_t i = 0; i < sizeof secs / sizeof *secs; i++) {
    LARGE_INTEGER out = { .QuadPart = -1 };
    uint64_t syn_tsc = qpc_base_tsc + secs[i] * 1536000000ull;
    int64_t want = qpc_base_qpc + (int64_t)(secs[i] * 10000000ull);
    if (call_asm_qpc_scale(syn_tsc, &out) != 1)
      fail("fast qpc: asm imp_qpc_scale returned != 1 for %llus", (unsigned long long)secs[i]);
    int64_t err = out.QuadPart >= want ? out.QuadPart - want : want - out.QuadPart;
    if (err > 1)
      fail("fast qpc: asm %llus scaling error %lld ticks (got=%lld want=%lld)",
           (unsigned long long)secs[i], (long long)err, (long long)out.QuadPart, (long long)want);
  }
  qpc_base_tsc = 0;
  qpc_base_qpc = 0;
  LARGE_INTEGER max_out = { .QuadPart = -1 };
  if (call_asm_qpc_scale(UINT64_MAX, &max_out) != 1 || max_out.QuadPart <= 0)
    fail("fast qpc: asm UINT64_MAX delta overflowed (%lld)", (long long)max_out.QuadPart);
  qpc_base_tsc = saved_base_tsc;
  qpc_base_qpc = saved_base_qpc;
  qpc_mul = saved_mul;
  qpc_shift = saved_shift;

  /* 5. NULL pointer & counter-reset (hibernation) delegation on both real imports.S bodies */
  uintptr_t saved_old = imp_old[IMP_QPC];
  qpc_null_spy_calls = qpc_reset_spy_calls = 0;
  imp_old[IMP_QPC] = (uintptr_t)qpc_spy_old;
  if (QueryPerformanceCounter(NULL) != 0 || qpc_null_spy_calls != 1)
    fail("fast qpc: counted QueryPerformanceCounter(NULL) did not delegate (calls=%ld)", (long)qpc_null_spy_calls);
  if (fast_uncounted(NULL) != 0 || qpc_null_spy_calls != 2)
    fail("fast qpc: uncounted QueryPerformanceCounter(NULL) did not delegate (calls=%ld)", (long)qpc_null_spy_calls);

  qpc_base_tsc = qpc_rdtsc_ordered(qpc_mode) + 10000000000ull;
  LARGE_INTEGER reset_out = { .QuadPart = -1 };
  if (!QueryPerformanceCounter(&reset_out) || reset_out.QuadPart != qpc_reset_spy_val || qpc_reset_spy_calls != 1)
    fail("fast qpc: counter reset (counted) did not delegate to imp_old[IMP_QPC]");
  reset_out.QuadPart = -1;
  if (!fast_uncounted(&reset_out) || reset_out.QuadPart != qpc_reset_spy_val || qpc_reset_spy_calls != 2)
    fail("fast qpc: counter reset (uncounted) did not delegate to imp_old[IMP_QPC]");
  qpc_base_tsc = saved_base_tsc;
  imp_old[IMP_QPC] = saved_old;

  /* 6. imports=count accounting */
  if (imp_calls[IMP_QPC] < rounds + qpc_mt_rounds * QPC_THREADS || imp_main_calls[IMP_QPC] < rounds)
    fail("fast qpc: call counts too low (all=%lld main=%lld)",
         (long long)imp_calls[IMP_QPC], (long long)imp_main_calls[IMP_QPC]);

  printf("fast qpc: calls all=%lld main=%lld\n", (long long)imp_calls[IMP_QPC], (long long)imp_main_calls[IMP_QPC]);
  if (failed) { printf("fast qpc stress: FAILED (%ld)\n", (long)failed); return 1; }
  printf("fast qpc stress: passed\n");
  return 0;
}

/* ---- the queue's counting probe (`imports-stress.exe probe`, #551) ---- */
#define QF_CHECK(c, ...) do { if (!(c)) fail("queue: " __VA_ARGS__); } while (0)
#define QF_YIELD() SwitchToThread()
#include "queue_fixture.h"

static DWORD WINAPI qf_thread(LPVOID arg) { qf_worker((int)(intptr_t)arg); return 0; }

/* The addon's install over a made-up image, then the counts through the written jumps and
 * trampolines: on one thread, and with 17 workers appending between the drains */
static int run_queue_probe(int phases, DWORD seconds)
{
  setvbuf(stdout, NULL, _IONBF, 0);
  InitializeCriticalSection(&log_lock);
  uint8_t *m = VirtualAlloc(NULL, QF_SIZE, MEM_RESERVE | MEM_COMMIT, PAGE_EXECUTE_READWRITE);
  if (!m) { printf("FAIL VirtualAlloc: %lu\n", GetLastError()); return 1; }
  qf_build(m, qf_append_body, qf_drain_body);
  SetEnvironmentVariableA("GW2_UI_SCALE_QUEUE_PROBE", "1");
  read_config();
  probe_install((uintptr_t)m);
  if (!probe_on || m[QF_APPEND] != 0xe9 || m[QF_DRAIN] != 0xe9) { printf("FAIL the queue probe didn't go in\n"); return 1; }
  qf_append = (queue_fn)(uintptr_t)(m + QF_APPEND);
  qf_drain = (queue_fn)(uintptr_t)(m + QF_DRAIN);
  qf_check_counts();

  HANDLE th[BARGE_WORKERS];
  qpc_timeout_sec = seconds;
  qpc_done_ev = CreateEventA(NULL, TRUE, FALSE, NULL);
  HANDLE wd = qpc_done_ev ? CreateThread(NULL, 0, qpc_watchdog, NULL, 0, NULL) : NULL;
  if (!wd) { printf("FAIL queue probe: watchdog setup failed\n"); return 1; }
  qf_phases_begin(BARGE_WORKERS, phases);
  for (int i = 0; i < BARGE_WORKERS; i++) {
    th[i] = CreateThread(NULL, 0, qf_thread, (LPVOID)(intptr_t)i, 0, NULL);
    if (!th[i]) { printf("FAIL queue probe: CreateThread %d failed\n", i); return 1; }
  }
  qf_phases_drain();
  WaitForMultipleObjects(BARGE_WORKERS, th, TRUE, INFINITE);
  SetEvent(qpc_done_ev);
  WaitForSingleObject(wd, INFINITE);
  ui_scale_stop();
  printf("queue probe: %d phases of %d workers, %lld appends, max %ld a drain\n", phases, BARGE_WORKERS,
         (long long)probe.drained, (long)probe.max);
  if (failed) { printf("queue probe stress: FAILED (%ld)\n", (long)failed); return 1; }
  printf("queue probe stress: passed\n");
  return 0;
}

/* ---- the queue's lock-free pool (`imports-stress.exe queue`, #555) ---- */
static CRITICAL_SECTION lff_cs;
#define LFF_LOCK()   EnterCriticalSection(&lff_cs)
#define LFF_UNLOCK() LeaveCriticalSection(&lff_cs)
#include "lockfree_fixture.h"

static DWORD WINAPI lff_thread(LPVOID arg) { lff_worker((int)(intptr_t)arg); return 0; }

static DWORD lff_start, lff_ms;
static int lff_more(int phase) { return phase <= 16 || GetTickCount() - lff_start < lff_ms; }

static int run_queue_lockfree(const char *name, DWORD seconds)
{
  static const char *const names[] = { [LFF_JOINED] = "joined", [LFF_OVERFLOW] = "overflow", [LFF_LATE] = "late" };
  int mode = 0;
  while (mode < 3 && strcmp(name, names[mode])) mode++;
  if (mode == 3) { printf("FAIL queue: no mode %s\n", name); return 1; }
  setvbuf(stdout, NULL, _IONBF, 0);
  InitializeCriticalSection(&log_lock);
  InitializeCriticalSection(&lff_cs);
  uint8_t *m = VirtualAlloc(NULL, QF_SIZE, MEM_RESERVE | MEM_COMMIT, PAGE_EXECUTE_READWRITE);
  if (!m) { printf("FAIL VirtualAlloc: %lu\n", GetLastError()); return 1; }
  lff_build(m);
  if (mode == LFF_OVERFLOW) lockfree.cap = 512;
  SetEnvironmentVariableA("GW2_UI_SCALE_QUEUE_LOCKFREE", "1");
  read_config();
  lockfree_install((uintptr_t)m);
  if (!lockfree_on || m[QF_APPEND] != 0xe9 || m[QF_DRAIN] != 0xe9) { printf("FAIL the lock-free pool didn't go in\n"); return 1; }
  qf_append = (queue_fn)(uintptr_t)(m + QF_APPEND);
  qf_drain = (queue_fn)(uintptr_t)(m + QF_DRAIN);

  HANDLE th[BARGE_WORKERS];
  qpc_timeout_sec = seconds + 110;
  qpc_done_ev = CreateEventA(NULL, TRUE, FALSE, NULL);
  HANDLE wd = qpc_done_ev ? CreateThread(NULL, 0, qpc_watchdog, NULL, 0, NULL) : NULL;
  if (!wd) { printf("FAIL queue: watchdog setup failed\n"); return 1; }
  lff_phases_begin(mode, BARGE_WORKERS);
  for (int i = 0; i < BARGE_WORKERS; i++) {
    th[i] = CreateThread(NULL, 0, lff_thread, (LPVOID)(intptr_t)(i + 1), 0, NULL);
    if (!th[i]) { printf("FAIL queue: CreateThread %d failed\n", i); return 1; }
  }
  lff_start = GetTickCount();
  lff_ms = seconds * 1000;
  int phases = lff_phases_drain(lff_more);
  WaitForMultipleObjects(BARGE_WORKERS, th, TRUE, INFINITE);
  SetEvent(qpc_done_ev);
  WaitForSingleObject(wd, INFINITE);
  ui_scale_stop();
  printf("queue %s: %d phases of %d workers, pool of %u: %lld entries, largest %lld, spilled %lld, waits %lld, aborted %lld\n",
         name, phases, BARGE_WORKERS, (unsigned)lockfree.cap, (long long)lff_ran, (long long)lockfree.largest,
         (long long)lockfree.spilled, (long long)lockfree.waits, (long long)lockfree.aborted);
  if (failed) { printf("queue %s stress: FAILED (%ld)\n", name, (long)failed); return 1; }
  printf("queue %s stress: passed\n", name);
  return 0;
}

/* ---- the game thread's spin and the reads of its priority (`imports-stress.exe spin`, #735) ---- */
#define SPIN_LOCKS   8
#define SPIN_WORKERS 8
#define SPIN_TRIES   200
#define SPIN_ENTERS  1000  /* a round */

/* (128 bytes, a cache line of Apple's cores: no thread slows down one that uses another section) */
typedef struct __attribute__((aligned(128))) { CRITICAL_SECTION cs; LONG64 inside; } spin_section_t;
typedef struct __attribute__((aligned(128))) { uint64_t rng; LONG64 enters; double enter_us, leave_us; } spin_thread_t;
static spin_section_t spin_sec[SPIN_LOCKS];
static DWORD spin_game_tid;
static uintptr_t spin_real_prio;
static LONG spin_sleeps, spin_reads;  /* the game thread's */
static double spin_slept_at, spin_hold_us;
static volatile LONG spin_wakes, spin_stop;
static volatile LONG spin_step;  /* 1 hold it, 2 held, 3 the game thread enters, 0 left */

static double now_us(void)
{
  static LARGE_INTEGER f;
  LARGE_INTEGER t;
  if (!f.QuadPart) QueryPerformanceFrequency(&f);
  QueryPerformanceCounter(&t);
  return (double)t.QuadPart * 1e6 / (double)f.QuadPart;
}

static void busy_us(double us)
{
  for (double end = now_us() + us; now_us() < end;) ;
}

static LONG WINAPI spin_wait_addr(const volatile void *addr, const void *cmp, SIZE_T size, const LARGE_INTEGER *timeout)
{
  if (GetCurrentThreadId() == spin_game_tid) {
    spin_sleeps++;
    if (!spin_slept_at) spin_slept_at = now_us();
  }
  return probe_real_wait_addr(addr, cmp, size, timeout);
}

static void WINAPI spin_wake_single(const volatile void *addr)
{
  InterlockedIncrement(&spin_wakes);
  probe_real_wake_single(addr);
}

static int WINAPI spin_read_prio(HANDLE thread)
{
  if (GetCurrentThreadId() == spin_game_tid) spin_reads++;
  return ((int (WINAPI *)(HANDLE))spin_real_prio)(thread);
}

static DWORD WINAPI spin_holder(LPVOID arg)
{
  (void)arg;
  while (!spin_stop) {
    if (spin_step != 1) { YieldProcessor(); continue; }
    EnterCriticalSection(&spin_sec[0].cs);
    spin_step = 2;
    while (spin_step != 3) YieldProcessor();
    busy_us(spin_hold_us);
    LeaveCriticalSection(&spin_sec[0].cs);
    spin_step = 0;
  }
  return 0;
}

/* The game thread enters a section that its holder leaves after hold_us: how long it spun before it
 * slept, or 0 when it took the section in its spin */
static double spin_enter_held(double hold_us)
{
  spin_hold_us = hold_us;
  spin_slept_at = 0;
  spin_step = 1;
  while (spin_step != 2) YieldProcessor();
  double t = now_us();
  spin_step = 3;
  EnterCriticalSection(&spin_sec[0].cs);
  LeaveCriticalSection(&spin_sec[0].cs);
  while (spin_step) YieldProcessor();
  return spin_slept_at ? spin_slept_at - t : 0;
}

static void spin_hold_random(spin_thread_t *w, double hold_us)
{
  w->rng = w->rng * 6364136223846793005ull + 1442695040888963407ull;
  spin_section_t *s = &spin_sec[w->rng >> 61];
  double t = now_us();
  EnterCriticalSection(&s->cs);
  w->enter_us += now_us() - t;
  w->enters++;
  s->inside++;
  busy_us(hold_us);
  t = now_us();
  LeaveCriticalSection(&s->cs);
  w->leave_us += now_us() - t;
}

static DWORD WINAPI spin_worker(LPVOID arg)
{
  spin_thread_t *w = arg;
  if (!SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL)) fail("spin: SetThreadPriority(ABOVE_NORMAL)");
  while (!spin_stop) {
    busy_us(4);
    int r = (int)((w->rng >> 32) % 100);
    spin_hold_random(w, r < 85 ? 3 + r % 10 : 60);
  }
  return 0;
}

static int by_double(const void *a, const void *b)
{
  double x = *(const double *)a, y = *(const double *)b;
  return (x > y) - (x < y);
}

static int run_spin(int rounds)
{
  static double us[SPIN_TRIES];
  setvbuf(stdout, NULL, _IONBF, 0);
  InitializeCriticalSection(&log_lock);
  for (int k = 0; k < SPIN_LOCKS; k++) InitializeCriticalSection(&spin_sec[k].cs);
  double *ms = calloc((size_t)rounds, sizeof *ms);
  qpc_timeout_sec = 480;
  qpc_done_ev = CreateEventA(NULL, TRUE, FALSE, NULL);
  HANDLE wd = qpc_done_ev ? CreateThread(NULL, 0, qpc_watchdog, NULL, 0, NULL) : NULL;
  if (!ms || !wd) { printf("FAIL game spin: setup failed\n"); return 1; }

  /* the addon's install on this program's own imports, with the settings of the game */
  SetEnvironmentVariableA("GW2_UI_SCALE_IMPORTS", "1");
  SetEnvironmentVariableA("GW2_UI_SCALE_BARGE_CS", "1");
  SetEnvironmentVariableA("GW2_UI_SCALE_FAST_QPC", "1");
  read_config();
  imp_install((uintptr_t)GetModuleHandleW(NULL));
  if (!imp_fast_qpc_active || (uintptr_t)__imp_EnterCriticalSection != imp_barge_cs[1] ||
      redirect((uintptr_t)GetModuleHandleW(NULL), "GetThreadPriority", (uintptr_t)spin_read_prio, &spin_real_prio) != 1) {
    printf("FAIL game spin: the install (see gw2-ui-scale.log)\n");
    return 1;
  }
  probe_real_wait_addr = imp_wait_addr;
  probe_real_wake_single = imp_wake_single;
  imp_wait_addr = spin_wait_addr;
  imp_wake_single = spin_wake_single;
  spin_game_tid = GetCurrentThreadId();
  if (!SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST)) fail("spin: SetThreadPriority(HIGHEST)");

  /* its priority, over the contended enters of a few seconds of play */
  double t = now_us();
  for (int i = 0; i < 65536; i++) barge_cs_is_main(&spin_sec[0].cs, spin_game_tid);
  LONG reads = spin_reads;
  double took = now_us() - t;
  t = now_us();
  for (int i = 0; i < 200000; i++) barge_cs_is_main(&spin_sec[0].cs, spin_game_tid);
  printf("game spin: %ld reads of its priority in 65,536 contended enters (%.2f ms), %ld in the next 200,000 (%.2f ms)\n",
         (long)reads, took / 1000, (long)(spin_reads - reads), (now_us() - t) / 1000);
  if (reads != 17 || spin_reads != reads) fail("spin: want 17 reads of the game thread's priority, then none");
  if (!barge_cs_is_main(&spin_sec[0].cs, spin_game_tid)) fail("spin: HIGHEST is not the game thread's class");

  /* a hold that outlasts the spin, then holds that end in it */
  HANDLE holder = CreateThread(NULL, 0, spin_holder, NULL, 0, NULL);
  if (!holder) { printf("FAIL game spin: CreateThread\n"); return 1; }
  for (int i = 0; i < SPIN_TRIES; i++) us[i] = spin_enter_held(60);
  qsort(us, SPIN_TRIES, sizeof *us, by_double);
  int slept = 0;
  for (int i = 0; i < SPIN_TRIES; i++) slept += spin_enter_held(3 + i % 8) != 0;
  printf("game spin: held for 60 us, it spins %.1f us before it sleeps (median of %d, %.1f to %.1f); "
         "held for 3 to 10 us, it slept %d times of %d\n", us[SPIN_TRIES / 2], SPIN_TRIES, us[SPIN_TRIES / 20],
         us[SPIN_TRIES - 1 - SPIN_TRIES / 20], slept, SPIN_TRIES);
  if (us[SPIN_TRIES / 2] < 14.5 || us[SPIN_TRIES / 2] > 30) fail("spin: %.1f us, want 15", us[SPIN_TRIES / 2]);
  if (slept > SPIN_TRIES / 4) fail("spin: it slept in %d of %d holds shorter than its spin", slept, SPIN_TRIES);
  spin_stop = 1;
  WaitForSingleObject(holder, INFINITE);
  spin_stop = 0;

  static spin_thread_t w[SPIN_WORKERS + 1];  /* the last one is the game thread */
  HANDLE th[SPIN_WORKERS];
  for (int i = 0; i <= SPIN_WORKERS; i++) w[i].rng = (uint64_t)(i + 1) * 0x9e3779b97f4a7c15ull;
  for (int i = 0; i < SPIN_WORKERS; i++) {
    th[i] = CreateThread(NULL, 0, spin_worker, &w[i], 0, NULL);
    if (!th[i]) { printf("FAIL game spin: CreateThread %d\n", i); return 1; }
  }
  Sleep(50);
  spin_thread_t *game = &w[SPIN_WORKERS];
  LONG sleeps = spin_sleeps, wakes = spin_wakes;
  reads = spin_reads;
  for (int r = 0; r < rounds; r++) {
    double before = game->enter_us;
    for (int i = 0; i < SPIN_ENTERS; i++) {
      busy_us(2.5);
      spin_hold_random(game, 1);
    }
    ms[r] = (game->enter_us - before) / 1000;
  }
  sleeps = spin_sleeps - sleeps;
  wakes = spin_wakes - wakes;
  spin_stop = 1;
  WaitForMultipleObjects(SPIN_WORKERS, th, TRUE, INFINITE);

  LONG64 inside = 0, enters = 0;
  double enter_us = 0, leave_us = 0;
  for (int i = 0; i < SPIN_WORKERS; i++) { enters += w[i].enters; enter_us += w[i].enter_us; leave_us += w[i].leave_us; }
  for (int k = 0; k < SPIN_LOCKS; k++) {
    const CRITICAL_SECTION *c = &spin_sec[k].cs;
    inside += spin_sec[k].inside;
    if (c->LockCount != -1 || c->OwningThread)
      fail("spin: section %d not free at the end: LockCount %ld, owner %p", k, (long)c->LockCount, (void *)c->OwningThread);
  }
  if (inside != enters + game->enters)
    fail("spin: %lld entries counted inside, the threads counted %lld", (long long)inside, (long long)(enters + game->enters));
  qsort(ms, (size_t)rounds, sizeof *ms, by_double);
  printf("game spin: %d rounds of 1,000 enters against %d workers: %.2f ms in a round's enters (median; 5%% %.2f, "
         "95%% %.2f), %.0f sleeps, %ld reads of the priority in all\n", rounds, SPIN_WORKERS, ms[rounds / 2],
         ms[rounds / 20], ms[rounds - 1 - rounds / 20], (double)sleeps / rounds, (long)(spin_reads - reads));
  printf("game spin: the workers took %.2f us to enter and %.2f us to leave (means of %lld); %.0f wakes a round by all\n",
         enter_us / (double)enters, leave_us / (double)enters, (long long)enters, (double)wakes / rounds);
  SetEvent(qpc_done_ev);
  WaitForSingleObject(wd, INFINITE);
  if (failed) { printf("game spin stress: FAILED (%ld)\n", (long)failed); return 1; }
  printf("game spin stress: passed\n");
  return 0;
}

int main(int argc, char **argv)
{
  if (argc > 1 && !strcmp(argv[1], "spin")) return run_spin(argc > 2 && atoi(argv[2]) > 0 ? atoi(argv[2]) : 100);
  if (argc > 2 && !strcmp(argv[1], "queue")) return run_queue_lockfree(argv[2], argc > 3 ? (DWORD)atoi(argv[3]) : 10);
  if (argc > 1 && !strcmp(argv[1], "probe"))
    return run_queue_probe(argc > 2 ? atoi(argv[2]) : 5000, argc > 3 ? (DWORD)atoi(argv[3]) : 480);
  if (argc > 1 && !strcmp(argv[1], "barge")) {
    LONG64 rounds = argc > 2 ? _atoi64(argv[2]) : 540000;
    DWORD seconds = argc > 3 ? (DWORD)atoi(argv[3]) : 480;
    return run_barge_stress(rounds, seconds);
  }
  if (argc > 1 && !strcmp(argv[1], "qpc")) {
    LONG64 rounds = argc > 2 ? _atoi64(argv[2]) : 1000000;
    DWORD seconds = argc > 3 ? (DWORD)atoi(argv[3]) : 480;
    return run_qpc_stress(rounds, seconds);
  }
  LONG64 rounds = argc > 1 ? _atoi64(argv[1]) : 10000000;
  DWORD seconds = argc > 2 ? (DWORD)atoi(argv[2]) : 600;
  rounds_each = rounds / THREADS;
  freed_bodies = argc > 3 && !strcmp(argv[3], "freed=bodies");
  setvbuf(stdout, NULL, _IONBF, 0);
  InitializeCriticalSection(&log_lock);

  HMODULE k = GetModuleHandleA("kernel32.dll");
  k32 = (way_t){ (void *)GetProcAddress(k, "GetCurrentThreadId"), (void *)GetProcAddress(k, "TlsGetValue"),
                 (void *)GetProcAddress(k, "TryEnterCriticalSection"), (void *)GetProcAddress(k, "EnterCriticalSection"),
                 (void *)GetProcAddress(k, "LeaveCriticalSection"), (void *)GetProcAddress(k, "InterlockedPopEntrySList"),
                 (void *)GetProcAddress(k, "InterlockedPushEntrySList"), (void *)GetProcAddress(k, "QueryDepthSList") };

  /* the addon's install, on this program's own imports; its log goes to stdout's folder */
  install_counted("imports", NULL, NULL);
  if (failed) return 1;
  /* (each read of a function's name reads its import slot: now the counting entries) */
  bodies = (way_t){ GetCurrentThreadId, TlsGetValue, TryEnterCriticalSection, EnterCriticalSection, LeaveCriticalSection,
                    InterlockedPopEntrySList, InterlockedPushEntrySList, QueryDepthSList };
  AddVectoredExceptionHandler(0, unhandled);

  check_unwind();

  /* the guard on its own */
  freed_t *g = VirtualAlloc(NULL, 0x10000, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
  InitializeSListHead(&guard_list);
  k32.push(&guard_list, &g->e);
  VirtualFree(g, 0x10000, MEM_DECOMMIT);  /* reserved, so nothing else is mapped there */
  HANDLE fl = CreateThread(NULL, 0, flusher, NULL, 0, NULL);
  PSLIST_ENTRY got = bodies.pop(&guard_list);
  WaitForSingleObject(fl, INFINITE);
  LONG restarts = imp_restarts;
  printf("fault guard: the pop restarted %ld times on an unmapped entry, then returned %p\n", (long)restarts, (void *)got);
  if (got || restarts < 1) fail("the pop from an unmapped entry returned %p after %ld restarts", (void *)got, (long)restarts);

  /* the threads */
  InitializeCriticalSectionAndSpinCount(&cs[0], 4000);
  for (int i = 1; i < NCS; i++) InitializeCriticalSection(&cs[i]);
  /* one TLS index under 64 (the body's own read) and one above (kernel32's): the first free ones
   * of each. 0.1.x's engine has none under 64 left by the time main runs */
  DWORD spare[80];
  int nspare = 0;
  tls_lo = tls_hi = TLS_OUT_OF_INDEXES;
  for (DWORD i = TlsAlloc(); i != TLS_OUT_OF_INDEXES && nspare < 80; i = TlsAlloc()) {
    if (i < 64 && tls_lo == TLS_OUT_OF_INDEXES) tls_lo = i;
    else if (i >= 64) { tls_hi = i; break; }
    else spare[nspare++] = i;
  }
  if (tls_hi == TLS_OUT_OF_INDEXES) fail("no TLS index of 64 or more");
  if (tls_lo == TLS_OUT_OF_INDEXES) printf("no TLS index under 64 free: only the one above is read\n");
  InitializeSListHead(&pool_list);
  InitializeSListHead(&freed_list);
  for (int i = 0; i < NPOOL; i++) k32.push(&pool_list, &pool[i].e);
  for (int i = 0; i < NFREED; i++) { freed_t *f = new_freed(); if (f) k32.push(&freed_list, &f->e); }
  if (failed) return 1;

  printf("%d threads, %lld rounds each, the even ones through the bodies, the odd ones through kernel32%s\n", THREADS,
         (long long)rounds_each, freed_bodies ? " (on the freed list through the bodies too)" : "");
  DWORD start = GetTickCount();
  HANDLE h[THREADS + 1];
  workers_left = THREADS;
  for (int t = 0; t < THREADS; t++) h[t] = CreateThread(NULL, 0, stress_thread, (LPVOID)(intptr_t)t, 0, NULL);
  h[THREADS] = CreateThread(NULL, 0, reaper, NULL, 0, NULL);
  if (WaitForMultipleObjects(THREADS + 1, h, TRUE, seconds * 1000) != WAIT_OBJECT_0) {
    printf("FAIL a hang: not done after %lu s. Rounds done:", (unsigned long)seconds);
    for (int t = 0; t <= THREADS; t++) printf(" %lld", (long long)progress[t]);
    printf("\n");
    fflush(stdout);
    ExitProcess(2);
  }
  printf("done in %.1f s\n", (GetTickCount() - start) / 1000.0);

  for (int k = 0; k < NCS; k++) {
    LONG64 want = 0;
    for (int t = 0; t < THREADS; t++) want += counted[t][k];
    if (inside[k] != want) fail("section %d: %lld entries counted inside, the threads counted %lld", k, (long long)inside[k], (long long)want);
    if (cs[k].LockCount != -1 || cs[k].RecursionCount || cs[k].OwningThread)
      fail("section %d not free at the end: LockCount %ld, recursion %ld, owner %p", k, (long)cs[k].LockCount,
           (long)cs[k].RecursionCount, (void *)cs[k].OwningThread);
  }
  LONG64 pops = 0, pushes = 0, uses = 0, fpops = 0, waits[2] = { 0, 0 };
  for (int t = 0; t < THREADS; t++) { pops += pool_pops[t]; pushes += pool_pushes[t]; fpops += freed_pops[t]; waits[t & 1] += waiters_seen[t]; }
  printf("sections: a waiter seen at %lld entries through the bodies, %lld through kernel32\n", (long long)waits[0], (long long)waits[1]);
  if (!waits[0] || !waits[1]) fail("no contention through one of the two ways: the wake isn't tested");
  for (int i = 0; i < NPOOL; i++) uses += pool[i].uses;
  if (!reaped) fail("the ninth thread unmapped no entry while the others popped");
  if (pops != pushes || uses != pops) fail("pool: %lld pops, %lld pushes, %lld uses", (long long)pops, (long long)pushes, (long long)uses);
  int n = 0;
  for (PSLIST_ENTRY e = k32.pop(&pool_list); e; e = k32.pop(&pool_list)) n++;
  if (n != NPOOL) fail("pool: %d entries at the end, want %d", n, NPOOL);
  if (bodies.depth(&freed_list) != NFREED) fail("freed list: depth %u at the end, want %d", bodies.depth(&freed_list), NFREED);
  n = 0;
  for (freed_t *f = (freed_t *)bodies.pop(&freed_list); f; f = (freed_t *)bodies.pop(&freed_list))
    n += f->magic == MAGIC;
  if (n != NFREED) fail("freed list: %d marked entries at the end, want %d", n, NFREED);
  printf("pool: %lld pops and pushes; freed list: %lld pops by the threads, %lld entries freed and unmapped; "
         "the pop restarted after a fault %ld times in all\n", (long long)pops, (long long)fpops, (long long)reaped,
         (long)imp_restarts);
  printf("calls through the bodies:");
  for (int i = 0; i < IMP_BASE_N; i++) {
    printf(" %s %lld", imp_names[i], (long long)imp_calls[i]);
    if (!imp_calls[i]) fail("no call reached the body of %s", imp_names[i]);
  }
  printf("\n");
  for (int i = 0; i < nspare; i++) TlsFree(spare[i]);
  if (failed) { printf("imports stress: FAILED (%ld)\n", (long)failed); return 1; }
  printf("imports stress: passed\n");
  return 0;
}
