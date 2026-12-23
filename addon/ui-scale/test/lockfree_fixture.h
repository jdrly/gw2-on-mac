/* The lock-free pool's tests (queue_lockfree=, #555), shared by test.c (native) and stress.c (Win64,
 * under Wine and FEX): queue_fixture.h's image grown to all four functions the install checks. The
 * code in them is mine and calls the C bodies below; only its displacements sit where the install
 * reads them, and the bodies' hashes are made here. Every entry carries its thread, its number and
 * values made from both, so an entry lost, run twice, torn or out of its thread's order shows. The
 * includer has included queue_fixture.h and defines LFF_LOCK() and LFF_UNLOCK(), a recursive lock. */
#pragma once

#define LFF_OP0   0x1300
#define LFF_OP12  0x1500
#define LFF_ENTER 0x1600
#define LFF_LEAVE 0x1620
#define LFF_LINK  0x1640
#define LFF_CS    0x2040
#define LFF_LIST  0x2080
#define LFF_FREE  0x20c0

static const int lff_target[QT_N] = {
  [QT_GATE1] = QF_GATE1, [QT_GATE2] = QF_GATE2, [QT_LOCK] = LFF_CS, [QT_LIST] = LFF_LIST, [QT_FREE] = LFF_FREE,
  [QT_ENTER] = LFF_ENTER, [QT_LEAVE] = LFF_LEAVE, [QT_LINK] = LFF_LINK, [QT_OP0] = LFF_OP0, [QT_OP12] = LFF_OP12,
  [QT_APPEND] = QF_APPEND,
};
static int lff_body(int b)
{
  static const int at[QB_N] = { QF_DRAIN, QF_APPEND, LFF_OP0, LFF_OP0, LFF_OP12 };
  return at[b] + queue_bodies[b].start;
}
static queue_body_t lff_bodies[QB_N];

/* An entry on the image's own list: the fields the game's has, in the same places */
typedef struct {
  uint64_t links[2];
  uint32_t op, unused;
  uintptr_t arg2, arg1, arg3;
  uint32_t min[3], max[3];
} lff_node_t;
_Static_assert(sizeof(lff_node_t) == 0x48, "the game's entry");

#define LFF_THREADS 18
static LONG64 lff_ran, lff_spilled, lff_freed, lff_bad, lff_pool_freed;
static uintptr_t lff_last[LFF_THREADS];     /* per thread, the last entry's number */
static uintptr_t lff_seen[64];              /* the first entries' numbers, as they ran */
static int lff_any_order, lff_depth;
static lff_node_t *lff_tail;
static void (*lff_in_enter)(void);          /* before the lock is taken, once */
static void (*lff_before)(void), (*lff_after)(void);  /* around an entry's work */

static uint64_t *lff_first(int list) { return (uint64_t *)(qf_image + list + QUEUE_FIRST); }
static int lff_closed(void) { return __atomic_load_n(qf_gate(0), __ATOMIC_SEQ_CST) || __atomic_load_n(qf_gate(1), __ATOMIC_SEQ_CST); }

static void *WINAPI lff_enter(void **guard, void *lock)
{
  void (*hook)(void) = lff_in_enter;
  if (hook) { lff_in_enter = NULL; hook(); }
  LFF_LOCK();
  lff_depth++;
  if (lock != qf_image + LFF_CS) lff_bad++;
  *guard = lock;
  return guard;
}
static void WINAPI lff_leave(void *guard)
{
  if (guard != qf_image + LFF_CS || --lff_depth < 0) lff_bad++;
  LFF_UNLOCK();
}

/* The two functions' work, under the lock their code has just taken */
static uintptr_t WINAPI lff_append_body(void)
{
  uint64_t *list = lff_first(LFF_LIST), *unused = lff_first(LFF_FREE);
  lff_node_t *n = *unused & 1 ? malloc(sizeof *n) : (lff_node_t *)(uintptr_t)*unused;
  if (!(*unused & 1)) *unused = n->links[0];
  n->links[0] = 1;
  if (*list & 1) *list = (uintptr_t)n;
  else lff_tail->links[0] = (uintptr_t)n;
  lff_tail = n;
  lff_spilled++;
  lff_leave(qf_image + LFF_CS);
  return (uintptr_t)n;
}

static void lff_run(uint32_t op, uintptr_t w, uintptr_t s, uintptr_t arg3, const uint32_t *min, const uint32_t *max);
static uintptr_t WINAPI lff_drain_body(void)
{
  uint64_t *list = lff_first(LFF_LIST), *unused = lff_first(LFF_FREE);
  /* (the game's goes round the list while a gate is closed; mine stops, so one thread can test it) */
  while (!(*list & 1) && !lff_closed()) {
    lff_node_t *n = (lff_node_t *)(uintptr_t)*list;
    *list = n->links[0];
    lff_run(n->op, n->arg1, n->arg2, n->arg3, n->min, n->max);
    if ((uint8_t *)n >= (uint8_t *)lockfree.pool && (uint8_t *)n < (uint8_t *)(lockfree.pool + lockfree.cap)) lff_pool_freed++;
    n->links[0] = *unused;
    *unused = (uintptr_t)n;
    lff_freed++;
  }
  lff_leave(qf_image + LFF_CS);
  return 0;
}

/* Fills an entry as the game does: all but the last field, then that one */
static uint32_t lff_f(uintptr_t s, int i) { return (uint32_t)(s * 8 + i) & 0x3fffffff; }
static void lff_fill(uintptr_t entry, uint32_t op, uintptr_t w, uintptr_t s)
{
  lff_node_t *n = (lff_node_t *)entry;
  if (!op) __atomic_store_n(&n->op, 0, __ATOMIC_RELEASE);
  n->arg2 = s;
  n->arg1 = w;
  if (op) return;
  n->arg3 = s ^ (w << 24);
  for (int i = 0; i < 3; i++) n->min[i] = lff_f(s, i);
  n->max[0] = lff_f(s, 3);
  n->max[1] = lff_f(s, 4);
}
static void lff_finish(uintptr_t entry, uint32_t op, uintptr_t s)
{
  lff_node_t *n = (lff_node_t *)entry;
  if (op) __atomic_store_n(&n->op, op, __ATOMIC_RELEASE);
  else __atomic_store_n(&n->max[2], lff_f(s, 5), __ATOMIC_RELEASE);
}
#define LFF_OP(s) ((uint32_t)((s) % 3))
static uintptr_t lff_put(uintptr_t w, uintptr_t s)
{
  uintptr_t e = qf_append(0, 0, 0, 0);
  lff_fill(e, LFF_OP(s), w, s);
  lff_finish(e, LFF_OP(s), s);
  return e;
}
static void lff_drain(void) { qf_drain(0, 0, 0, 0); }

/* One entry's work: while a gate is closed it appends itself again, as the game's does */
static void lff_run(uint32_t op, uintptr_t w, uintptr_t s, uintptr_t arg3, const uint32_t *min, const uint32_t *max)
{
  if (lff_before) lff_before();
  if (lff_closed()) {
    uintptr_t e = qf_append(0, 0, 0, 0);
    lff_fill(e, op, w, s);
    lff_finish(e, op, s);
    return;
  }
  int ok = op == LFF_OP(s) && w < LFF_THREADS && (lff_any_order || s == lff_last[w] + 1);
  if (ok && !op) {
    ok = arg3 == (s ^ (w << 24));
    for (int i = 0; i < 3; i++) ok &= min[i] == lff_f(s, i) && max[i] == lff_f(s, 3 + i);
  }
  if (!ok && ++lff_bad <= 3)
    printf("  bad entry: op %x, thread %llu, number %llu after %llu\n", (unsigned)op, (unsigned long long)w, (unsigned long long)s,
           w < LFF_THREADS ? (unsigned long long)lff_last[w] : 0ull);
  if (w < LFF_THREADS) lff_last[w] = s;
  if (lff_ran < 64) lff_seen[lff_ran] = s;
  lff_ran++;
  if (lff_after) lff_after();
}
static void WINAPI lff_op0(uintptr_t a, uintptr_t b, uintptr_t c, const void *min, const void *max) { lff_run(0, a, b, c, min, max); }
static void WINAPI lff_op12(uintptr_t a, uintptr_t b, uint32_t is_op2) { lff_run(is_op2 ? is_op2 + 1 : 1, a, b, 0, NULL, NULL); }

static void lff_far(int at, uintptr_t to)  /* mov rax,to; jmp rax */
{
  memcpy(qf_image + at, "\x48\xb8", 2);
  memcpy(qf_image + at + 2, &to, 8);
  memcpy(qf_image + at + 10, "\xff\xe0", 2);
}

/* The image in m, whose four functions the install accepts, and lff_bodies for them */
static void lff_rehash(void)
{
  for (int b = 0; b < QB_N; b++) {
    lff_bodies[b] = queue_bodies[b];
    lff_bodies[b].hash = queue_body_hash(qf_image + lff_body(b), &lff_bodies[b]);
  }
}
static void lff_build(uint8_t *m)
{
  qf_build(m, lff_append_body, lff_drain_body);
  /* the drain's code after its pattern moves behind the displacements the install reads */
  uint8_t *d = m + QF_DRAIN, code[17];
  memcpy(code, d + 0x2f, sizeof code);
  memset(d + 0x2f, 0xcc, queue_bodies[QB_DRAIN].len - 0x2f);
  memcpy(d + 0x2f, "\xeb\x19", 2);                     /* jmp +0x19 */
  memcpy(d + 0x4a, code, sizeof code);
  qf_rel(QF_DRAIN + 13, QF_DRAIN + 17, QF_DRAIN + 0x56);  /* the gates' jumps, to add rsp,0x38; ret */
  qf_rel(QF_DRAIN + 26, QF_DRAIN + 30, QF_DRAIN + 0x56);
  lff_far(LFF_OP0, (uintptr_t)lff_op0);
  lff_far(LFF_OP12, (uintptr_t)lff_op12);
  lff_far(LFF_ENTER, (uintptr_t)lff_enter);
  lff_far(LFF_LEAVE, (uintptr_t)lff_leave);
  m[LFF_OP0 + queue_bodies[QB_OP0_END].start] = m[LFF_OP12 + QUEUE_OP12_CALL] = 0xe8;
  for (int r = 0; r < QUEUE_NREFS; r++) {
    const queue_ref_t *f = &queue_refs[r];
    int at = lff_body(f->body) + f->disp;
    qf_rel(at, at + 4 + f->imm, lff_target[f->what] + f->add);
  }
  *lff_first(LFF_LIST) = *lff_first(LFF_FREE) = 1;
  lff_rehash();
  lockfree_bodies = lff_bodies;
}

/* The pool, the image's lists and the counts as after an install */
static void lff_reset(void)
{
  for (uint32_t i = 0; i < lockfree.cap; i++) { lockfree.pool[i].op = OP_EMPTY; lockfree.pool[i].max[2] = MAX_EMPTY; }
  lockfree.tail = lockfree.head = 0;
  lockfree.draining = lockfree.stuck_logged = 0;
  lockfree.ran = lockfree.spilled = lockfree.spilled_ran = lockfree.drains = lockfree.aborted = lockfree.waits = lockfree.largest = 0;
  *lff_first(LFF_LIST) = *lff_first(LFF_FREE) = 1;
  *qf_gate(0) = *qf_gate(1) = 0;
  lff_ran = lff_spilled = lff_freed = lff_bad = lff_pool_freed = 0;
  memset(lff_last, 0, sizeof lff_last);
  lff_any_order = lff_depth = 0;
  lff_in_enter = lff_before = lff_after = NULL;
}
/* Everything ran whole and in order, nothing is left, and no slot of the pool is on the free list */
static int lff_clean(LONG64 want)
{
  int empty = !lockfree_left() && !lockfree_listed() && !lockfree.tail && !lockfree.head && !lockfree.draining && !lff_depth;
  if (lff_ran == want && !lff_bad && empty && lff_freed == lff_spilled && !lff_pool_freed && lockfree.spilled == lff_spilled) return 1;
  printf("  ran %lld of %lld, bad %lld, tail %u, head %u, list %d, freed %lld of %lld, pool slots freed %lld, lock depth %d\n",
         (long long)lff_ran, (long long)want, (long long)lff_bad, (unsigned)lockfree.tail, (unsigned)lockfree.head,
         lockfree_listed(), (long long)lff_freed, (long long)lff_spilled, (long long)lff_pool_freed, lff_depth);
  return 0;
}

/* Phases with threads. JOINED: as the game has them, the threads append while a gate is closed and are
 * done before the drain. OVERFLOW: the same, and entries close a gate again in the middle of drains.
 * LATE: the gates stay open and drains run while the threads append and fill, which the game
 * shouldn't do; the pool never fills up, since the list's own entries have no marker. */
enum { LFF_JOINED, LFF_OVERFLOW, LFF_LATE };
static int lff_mode, lff_workers;
static LONG lff_epoch, lff_done, lff_stop;

static LONG lff_count(int phase, int w)
{
  uint32_t h = (uint32_t)(phase * 7919 + w * 104729) * 2654435761u >> 16;
  if (lff_mode == LFF_LATE) return h % 900;
  return phase % 16 == 0 ? 1100 : phase % 5 == 0 ? 0 : h % 300;
}

static void lff_worker(int w)  /* from 1 */
{
  uintptr_t s = 0;
  for (int p = 1;; p++) {
    while (__atomic_load_n(&lff_epoch, __ATOMIC_SEQ_CST) < p) {
      if (__atomic_load_n(&lff_stop, __ATOMIC_SEQ_CST)) return;
      QF_YIELD();
    }
    for (LONG k = lff_count(p, w); k > 0; k--) {
      s++;
      if (lff_mode == LFF_LATE && s % 64 == 0) {  /* the last store late */
        uint32_t op = LFF_OP(s);
        uintptr_t e = qf_append(0, 0, 0, 0);
        lff_fill(e, op, (uintptr_t)w, s);
        QF_YIELD();
        lff_finish(e, op, s);
      } else lff_put((uintptr_t)w, s);
    }
    __atomic_add_fetch(&lff_done, 1, __ATOMIC_SEQ_CST);
  }
}

static void lff_after_phase_entry(void)
{
  if (lff_ran % 977 == 0) lff_drain();  /* nested: returns at once */
  if (lff_mode == LFF_OVERFLOW && lff_ran % 1500 == 0) __atomic_store_n(qf_gate(lff_ran % 3000 == 0), 1, __ATOMIC_SEQ_CST);
}

/* Before the threads start, then the drains with them until more() says no; the phases done */
static void lff_phases_begin(int mode, int workers)
{
  lff_reset();
  lff_mode = mode;
  lff_workers = workers;
  lff_epoch = lff_done = lff_stop = 0;
  lff_after = lff_after_phase_entry;
}
static int lff_phases_drain(int (*more)(int phase))
{
  LONG64 made = 0;
  int p = 1;
  for (; more(p); p++) {
    for (int w = 1; w <= lff_workers; w++) made += lff_count(p, w);
    __atomic_store_n(qf_gate(0), lff_mode != LFF_LATE, __ATOMIC_SEQ_CST);
    __atomic_store_n(&lff_epoch, p, __ATOMIC_SEQ_CST);
    do {
      lff_drain();  /* gated but for LATE */
      QF_YIELD();
    } while (__atomic_load_n(&lff_done, __ATOMIC_SEQ_CST) < p * lff_workers);
    for (int tries = 0; tries == 0 || (lff_ran < made && tries < 100); tries++) {
      __atomic_store_n(qf_gate(0), 0, __ATOMIC_SEQ_CST);
      __atomic_store_n(qf_gate(1), 0, __ATOMIC_SEQ_CST);
      lff_drain();
    }
    /* (a gate the very last entry closed, with nothing after it to run) */
    __atomic_store_n(qf_gate(0), 0, __ATOMIC_SEQ_CST);
    __atomic_store_n(qf_gate(1), 0, __ATOMIC_SEQ_CST);
    lff_drain();
    if (!lff_clean(made)) { QF_CHECK(0, "phase %d", p); p++; break; }
  }
  __atomic_store_n(&lff_stop, 1, __ATOMIC_SEQ_CST);
  QF_CHECK(lff_mode == LFF_LATE || !lockfree.waits, "%lld waits though the threads were done", (long long)lockfree.waits);
  QF_CHECK(lff_mode != LFF_OVERFLOW || (lockfree.spilled && lockfree.aborted), "no overflow or no gate closed in a drain");
  QF_CHECK(lockfree.ran + lockfree.spilled == made, "%lld entries counted, want %lld",
           (long long)(lockfree.ran + lockfree.spilled), (long long)made);
  return p - 1;
}
