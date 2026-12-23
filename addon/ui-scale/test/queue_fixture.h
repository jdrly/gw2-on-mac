/* The queue probe's tests (queue_probe=, #551), shared by test.c (native) and stress.c (Win64, under
 * Wine and FEX): a made-up image whose .text has the two functions as sigs.h's patterns describe
 * them, each calling a C body of mine, and the checks of the counts. The includer defines
 * QF_CHECK(condition, message...), QF_YIELD() and the threads. */
#pragma once

#define QF_SIZE   0x4000
#define QF_TEXT   0x1000
#define QF_APPEND 0x1100
#define QF_DRAIN  0x1200
#define QF_RET    0x1300  /* a ret: the lock's enter */
#define QF_GATE1  0x2000
#define QF_GATE2  0x2008
#define QF_LIST   0x2010  /* 1: the free list is empty, so the append skips the pattern's branch on */

static uint8_t *qf_image;
static LONG *qf_gate(int i) { return (LONG *)(qf_image + (i ? QF_GATE2 : QF_GATE1)); }
static void qf_rel(int at, int end, int to) { int32_t v = to - end; memcpy(qf_image + at, &v, 4); }

/* The image in m (QF_SIZE bytes, zeroed here), its two functions calling append_body and drain_body */
static void qf_build(uint8_t *m, uintptr_t (WINAPI *append_body)(void), uintptr_t (WINAPI *drain_body)(void))
{
  uint8_t b[256], mask[256];
  uint64_t to;
  qf_image = m;
  memset(m, 0, QF_SIZE);
  ((IMAGE_DOS_HEADER *)m)->e_lfanew = 0x40;
  IMAGE_NT_HEADERS64 *nt = (IMAGE_NT_HEADERS64 *)(m + 0x40);
  nt->FileHeader.NumberOfSections = 1;
#ifndef UI_SCALE_NATIVE_TEST
  nt->FileHeader.SizeOfOptionalHeader = sizeof nt->OptionalHeader;
#endif
  nt->OptionalHeader.SizeOfImage = QF_SIZE;
  IMAGE_SECTION_HEADER *sec = (IMAGE_SECTION_HEADER *)(uintptr_t)IMAGE_FIRST_SECTION(nt);
  memcpy(sec->Name, ".text", 6);
  sec->VirtualAddress = QF_TEXT;
  sec->Misc.VirtualSize = 0x1000;
  memset(m + QF_TEXT, 0xcc, 0x1000);
  m[QF_RET] = 0xc3;
  m[QF_LIST] = 1;

  int n = sig_parse(SIG_QUEUE_APPEND, b, mask, 256), f = QF_APPEND;
  memcpy(m + f, b, n);
  qf_rel(f + 9, f + 13, QF_LIST);                      /* lea rdx,[rip+x] */
  qf_rel(f + 19, f + 23, QF_RET);                      /* call the lock's enter */
  qf_rel(f + 26, f + 30, QF_LIST);                     /* mov rax,[rip+x] */
  m[f + 33] = (uint8_t)(n + 4 - 34);                   /* jne to the tail */
  qf_rel(f + 37, f + 41, QF_LIST);                     /* mov rbx,[rip+x] */
  qf_rel(f + n, f + n + 4, f + n + 4);                 /* jne, never reached */
  uint8_t *t = m + f + n + 4;
  memcpy(t, "\x48\xb8", 2);                            /* mov rax,append_body; call rax */
  to = (uintptr_t)append_body;
  memcpy(t + 2, &to, 8);
  memcpy(t + 10, "\xff\xd0\x48\x83\xc4\x40\x5b\xc3", 8);  /* add rsp,0x40; pop rbx; ret */

  n = sig_parse(SIG_QUEUE_DRAIN, b, mask, 256);
  f = QF_DRAIN;
  memcpy(m + f, b, n);
  int out = f + n + 4 + 12;
  qf_rel(f + QUEUE_GATE1_INSN + 2, f + QUEUE_GATE1_INSN + 7, QF_GATE1);
  qf_rel(f + 13, f + 17, out);                         /* ja to the end */
  qf_rel(f + QUEUE_GATE2_INSN + 2, f + QUEUE_GATE2_INSN + 7, QF_GATE2);
  qf_rel(f + 26, f + 30, out);                         /* jne to the end */
  qf_rel(f + 33, f + 37, QF_LIST);
  qf_rel(f + n, f + n + 4, QF_RET);
  t = m + f + n + 4;
  memcpy(t, "\x48\xb8", 2);
  to = (uintptr_t)drain_body;
  memcpy(t + 2, &to, 8);
  memcpy(t + 10, "\xff\xd0\x48\x83\xc4\x38\xc3", 7);   /* add rsp,0x38; ret */
}

/* The bodies: each counts its runs, and calls qf_in_append or qf_in_drain when set */
#define QF_NODE ((uintptr_t)0x123456789abcdef0ull)
static LONG64 qf_appended, qf_drained;
static void (*qf_in_append)(void), (*qf_in_drain)(void);
static uintptr_t WINAPI qf_append_body(void)
{
  __atomic_add_fetch(&qf_appended, 1, __ATOMIC_SEQ_CST);
  if (qf_in_append) qf_in_append();
  return QF_NODE;
}
static uintptr_t WINAPI qf_drain_body(void)
{
  __atomic_add_fetch(&qf_drained, 1, __ATOMIC_SEQ_CST);
  if (qf_in_drain) qf_in_drain();
  return 0;
}

/* What the checks call: the made-up functions once the detours are on them */
static queue_fn qf_append, qf_drain;
static void qf_reset(void)
{
  memset(&probe, 0, sizeof probe);
  qf_appended = qf_drained = 0;
  qf_in_append = qf_in_drain = NULL;
  *qf_gate(0) = *qf_gate(1) = 0;
}
static int qf_no_overlap(void)
{
  return !probe.entered_in_drain && !probe.returned_in_drain && !probe.with_append && !probe.gate_closed;
}
static void qf_hook_append(void) { qf_append(1, 2, 3, 4); }
static void qf_hook_drain(void) { qf_drain(1, 2, 3, 4); }
static void qf_hook_gate(void) { *qf_gate(1) = 1; }
static void qf_hook_other_drains(void) { PROBE_ADD(&probe.draining, 1); }  /* as on another thread */

/* The counts on one thread: the calls go through, the batches, the gate, each kind of overlap */
static void qf_check_counts(void)
{
  static const LONG batches[] = { 16, 17, 1, 0, 64, 65, 256, 257, 1024, 1025, 4096, 4097 };
  static const LONG64 hist[PROBE_BUCKETS] = { 2, 2, 2, 2, 2, 1 };
  LONG64 sum = 0;
  int n = (int)(sizeof batches / sizeof *batches);
  qf_reset();
  for (int i = 0; i < n; i++) {
    sum += batches[i];
    for (LONG k = 0; k < batches[i]; k++)
      if (qf_append(1, 2, 3, 4) != QF_NODE) { QF_CHECK(0, "the append's result changed"); return; }
    /* a gated call, through either variable, ends no batch */
    *qf_gate(i & 1) = 1;
    qf_drain(1, 2, 3, 4);
    QF_CHECK(qf_drained == i, "a gated drain ran");
    *qf_gate(i & 1) = 0;
    qf_drain(1, 2, 3, 4);
  }
  QF_CHECK(qf_appended == sum && qf_drained == n, "%lld appends and %lld drains reached the functions, want %lld and %d",
           (long long)qf_appended, (long long)qf_drained, (long long)sum, n);
  QF_CHECK(probe.drains == n && probe.filled == n - 1 && probe.gated == n && probe.drained == sum && !probe.batch,
           "drains %lld, with entries %lld, gated %lld, entries %lld, batch %ld", (long long)probe.drains,
           (long long)probe.filled, (long long)probe.gated, (long long)probe.drained, (long)probe.batch);
  QF_CHECK(probe.min == 1 && probe.max == 4097, "min %ld, max %ld, want 1 and 4097", (long)probe.min, (long)probe.max);
  QF_CHECK(!memcmp(probe.hist, hist, sizeof hist), "the histogram's bounds");
  QF_CHECK(qf_no_overlap() && !probe.in_flight && !probe.draining, "an overlap on one thread, or a call never left");

  qf_reset();
  qf_in_append = qf_hook_drain;
  qf_append(1, 2, 3, 4);
  QF_CHECK(probe.with_append == 1 && !probe.entered_in_drain && !probe.returned_in_drain && probe.batch == 1,
           "a drain inside an append not seen");
  qf_reset();
  qf_in_drain = qf_hook_append;
  qf_drain(1, 2, 3, 4);
  QF_CHECK(probe.entered_in_drain == 1 && probe.returned_in_drain == 1 && probe.batch == 1, "an append inside a drain not seen");
  qf_reset();
  qf_in_append = qf_hook_other_drains;
  qf_append(1, 2, 3, 4);
  QF_CHECK(!probe.entered_in_drain && probe.returned_in_drain == 1, "a drain that began during an append not seen at its return");
  qf_reset();
  qf_in_drain = qf_hook_gate;
  qf_drain(1, 2, 3, 4);
  QF_CHECK(probe.gate_closed == 1 && probe.drains == 1 && !probe.draining, "a gate closed during a drain not seen");
  qf_reset();
}

/* Phases as the game has them: the workers append while the gate is closed, one drain after each */
static int qf_workers, qf_phases;
static LONG qf_epoch, qf_done;
static LONG qf_count(int phase, int w) { return phase % 5 ? (phase * 7 + w) % 40 : 0; }

static void qf_worker(int w)
{
  for (int p = 1; p <= qf_phases; p++) {
    while (__atomic_load_n(&qf_epoch, __ATOMIC_SEQ_CST) < p) QF_YIELD();
    for (LONG k = qf_count(p, w); k > 0; k--) qf_append(1, 2, 3, 4);
    __atomic_add_fetch(&qf_done, 1, __ATOMIC_SEQ_CST);
  }
}

/* Before the threads start, then the drains with them, then the counts */
static void qf_phases_begin(int workers, int phases)
{
  qf_reset();
  qf_workers = workers;
  qf_phases = phases;
  qf_epoch = qf_done = 0;
}
static void qf_phases_drain(void)
{
  LONG64 sum = 0, filled = 0;
  LONG max = 0;
  for (int p = 1; p <= qf_phases; p++) {
    LONG n = 0;
    for (int w = 0; w < qf_workers; w++) n += qf_count(p, w);
    sum += n;
    filled += n > 0;
    if (n > max) max = n;
    __atomic_store_n(qf_gate(0), 1, __ATOMIC_SEQ_CST);
    __atomic_store_n(&qf_epoch, p, __ATOMIC_SEQ_CST);
    qf_drain(1, 2, 3, 4);  /* gated */
    while (__atomic_load_n(&qf_done, __ATOMIC_SEQ_CST) < p * qf_workers) QF_YIELD();
    __atomic_store_n(qf_gate(0), 0, __ATOMIC_SEQ_CST);
    qf_drain(1, 2, 3, 4);
  }
  QF_CHECK(qf_appended == sum && probe.drained == sum && !probe.batch, "%lld appends ran, %lld counted, want %lld",
           (long long)qf_appended, (long long)probe.drained, (long long)sum);
  QF_CHECK(probe.drains == qf_phases && probe.gated == qf_phases && probe.filled == filled && probe.max == max,
           "drains %lld, gated %lld, with entries %lld, max %ld", (long long)probe.drains, (long long)probe.gated,
           (long long)probe.filled, (long)probe.max);
  QF_CHECK(qf_no_overlap(), "an overlap counted though no append ran during a drain");
}
