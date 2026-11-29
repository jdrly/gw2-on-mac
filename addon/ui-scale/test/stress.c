/* The stress test of imports.S's bodies (#404), a Win64 program for Wine: the arm64 engine on the
 * runner (Checks' addon job), and x86_64 Wine, where the same binary has to pass.
 *
 * It installs the bodies into its own import table with the addon's code (imports=count, the
 * mode with the most code in the way), and fails unless all eight of its slots then hold the
 * counting entries. Then:
 *   - an unwind from inside the SList pop has to give the caller its rbx back;
 *   - the fault guard on its own: a pop from a list whose first entry is on a page with no memory
 *     behind it faults on the entry's Next until another thread flushes the list through
 *     kernel32, and then returns NULL. The guard has to have sent it back at least once;
 *   - eight threads, the even ones calling through the bodies (the import table), the odd ones
 *     through kernel32's exports (GetProcAddress), on four critical sections (one with a spin
 *     count) and two SLists, with contention and recursion, for <rounds> rounds in all (10 million
 *     by default). A ninth thread pops entries from the second list, frees and unmaps their pages
 *     and pushes new ones, while the others pop and push it, and has to unmap at least one.
 * Every counter has to balance: each section's count against what the threads counted inside it,
 * no two threads inside one section, a waiter seen inside the sections through both ways, each
 * section free at the end; each list's depth, entries and pops against its pushes; the thread id
 * and the TLS slots (one under 64 where one is free, one above) as the thread set them, with the
 * last error cleared. A thread that hasn't finished after <seconds> (600) is a hang. Prints
 * "imports stress: passed" and exits 0, or names what failed and exits 1; a hang exits 2.
 *
 * With a third argument, freed=bodies, kernel32's pop stays off the freed list. On my rented M1
 * (2026-11-30), 0.1.x's x86_64 Wine (wine-11.0 of CrossOver 26.3) under Rosetta ended the program
 * when its own RtlInterlockedPopEntrySList caught the fault Wine guards it for: it came back with
 * the list pointer (r9) holding the exception code and faulted on that, with or without the addon.
 *
 *   x86_64-w64-mingw32-gcc -O2 -I addon/ui-scale -o stress.exe addon/ui-scale/test/stress.c addon/ui-scale/imports.S
 *   wine stress.exe [<rounds> [<seconds> [freed=bodies]]]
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

int main(int argc, char **argv)
{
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
  SetEnvironmentVariableA("GW2_UI_SCALE_IMPORTS", "count");
  read_config();
  imp_install((uintptr_t)GetModuleHandleW(NULL));
  void *const slots[IMP_N] = { __imp_GetCurrentThreadId, __imp_TlsGetValue, __imp_TryEnterCriticalSection,
                               __imp_EnterCriticalSection, __imp_LeaveCriticalSection, __imp_InterlockedPopEntrySList,
                               __imp_InterlockedPushEntrySList, __imp_QueryDepthSList };
  for (int i = 0; i < IMP_N; i++)
    if ((uintptr_t)slots[i] != imp_counted[i]) fail("the import of %s is %p, not the addon's", imp_names[i], slots[i]);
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
  for (int i = 0; i < IMP_N; i++) {
    printf(" %s %lld", imp_names[i], (long long)imp_calls[i]);
    if (!imp_calls[i]) fail("no call reached the body of %s", imp_names[i]);
  }
  printf("\n");
  for (int i = 0; i < nspare; i++) TlsFree(spare[i]);
  if (failed) { printf("imports stress: FAILED (%ld)\n", (long)failed); return 1; }
  printf("imports stress: passed\n");
  return 0;
}
