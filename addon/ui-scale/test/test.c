/* Native test of ui_scale.c's checks and remap against a fake font context shaped like the one
 * measured on 2026-10-28: family 0 is the known table (sizes from ui_scale.c's `known`), with a
 * unique first name/range per entry so a copy can be traced; families 1, 5 and 6 are made up.
 * scripts/build-ui-scale.zsh runs it.
 *   cc -I addon/ui-scale/test/win -o t addon/ui-scale/test/test.c && ./t */
#include "../ui_scale.c"
#include <pthread.h>
#include <sched.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

static uint8_t fc[0x100];
static uintptr_t vtab[8];
static uint8_t fams[7][32], steps[7][3][32], ents[7][3][14][24];
static float g_w, g_h, g_px;
/* sub-font names (UTF-16, nul-terminated, an empty name is one 0) and ranges */
static const uint16_t names[] = { 'a', 'b', 0, 0, 'c', 'd', 'e', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
static const uint32_t ranges[13][2] = { { 0x20, 0x7f }, { 0x80, 0xff }, { 0x100, 0x17f } };
static const char *ini_scale, *ini_enabled, *ini_sans, *ini_keep, *ini_csspin, *ini_imports, *env_imports, *ini_barge_cs,
  *env_barge_cs, *ini_fast_qpc, *env_fast_qpc, *ini_launcher, *ini_queue_probe,
  *env_queue_probe, *ini_queue_lockfree, *env_queue_lockfree;
static int failures, screen_w, screen_h;

int test_bad_ptr(const void *p, size_t n) { (void)n; return p == NULL; }
int test_screen(int axis) { return axis ? screen_h : screen_w; }
const char *test_ini(const char *key)
{
  if (!strcmp(key, "scale")) return ini_scale;
  if (!strcmp(key, "enabled")) return ini_enabled;
  if (!strcmp(key, "sans")) return ini_sans;
  if (!strcmp(key, "keep")) return ini_keep;
  if (!strcmp(key, "csspin")) return ini_csspin;
  if (!strcmp(key, "imports")) return ini_imports;
  if (!strcmp(key, "barge_cs")) return ini_barge_cs;
  if (!strcmp(key, "fast_qpc")) return ini_fast_qpc;
  if (!strcmp(key, "launcher")) return ini_launcher;
  if (!strcmp(key, "queue_probe")) return ini_queue_probe;
  if (!strcmp(key, "queue_lockfree")) return ini_queue_lockfree;
  return NULL;
}
const char *test_env(const char *name)
{
  if (!strcmp(name, "GW2_UI_SCALE_IMPORTS")) return env_imports;
  if (!strcmp(name, "GW2_UI_SCALE_BARGE_CS")) return env_barge_cs;
  if (!strcmp(name, "GW2_UI_SCALE_FAST_QPC")) return env_fast_qpc;
  if (!strcmp(name, "GW2_UI_SCALE_QUEUE_PROBE")) return env_queue_probe;
  if (!strcmp(name, "GW2_UI_SCALE_QUEUE_LOCKFREE")) return env_queue_lockfree;
  return NULL;
}

/* The clock for the spin calibration: time runs in picoseconds, each turn of the loop (its pause)
 * costs ps_per_turn, and QueryPerformanceCounter call number jump_at adds jump_ps once (a
 * preemption). The counter ticks at 10 MHz, as Wine's does, so a short run measures badly. */
static int64_t clock_ps, ps_per_turn, jump_ps, qpf_freq;
static int qpc_calls, jump_at, qpf_ok, qpc_ok = 1, qpc_realtime, protect_ok, protects, protect_fail_at;
static uint32_t mock_max_basic = 0x16, mock_rdtsc_bit = 1, mock_serialize_bit = 1, mock_max_ext = 0x8000001fu,
  mock_inv_tsc_bit = 1, mock_rdtscp_bit = 0;
static uint32_t mock_c15_eax = 1, mock_c15_ebx = 64, mock_c15_ecx = 24000000u;
static uint64_t mock_tsc_hz = 1536000000ull, mock_tsc_hz_2, mock_tsc_switch_ps, mock_tsc_base = 1000000000ull;
static int mock_tsc_backwards, mock_tsc_step;
static DWORD cs_init_spin;

static uint64_t host_mono_ns(void)
{
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (uint64_t)ts.tv_sec * 1000000000ull + (uint64_t)ts.tv_nsec;
}

BOOL test_qpf(LARGE_INTEGER *f)
{
  int64_t freq = qpf_freq ? qpf_freq : 10000000;
  f->QuadPart = qpf_ok ? freq : 0;
  return qpf_ok;
}
BOOL test_qpc(LARGE_INTEGER *c)
{
  if (!qpc_ok) return 0;
  if (qpc_realtime) {
    qpc_calls++;
    c->QuadPart = (int64_t)(host_mono_ns() / 100ull);
    return 1;
  }
  if (++qpc_calls == jump_at) clock_ps += jump_ps;
  int64_t freq = qpf_freq ? qpf_freq : 10000000;
  if (clock_ps < 0)
    c->QuadPart = -(int64_t)(((unsigned __int128)(uint64_t)(-clock_ps) * (uint64_t)freq) / 1000000000000ull);
  else
    c->QuadPart = (int64_t)(((unsigned __int128)(uint64_t)clock_ps * (uint64_t)freq) / 1000000000000ull);
  return 1;
}
void test_cpuid(uint32_t leaf, uint32_t subleaf, uint32_t *eax, uint32_t *ebx, uint32_t *ecx, uint32_t *edx)
{
  *eax = *ebx = *ecx = *edx = 0;
  if (leaf == 0) *eax = mock_max_basic;
  else if (leaf == 1) *edx = mock_rdtsc_bit ? (1u << 4) : 0;
  else if (leaf == 7u && subleaf == 0) *edx = mock_serialize_bit ? (1u << 14) : 0;
  else if (leaf == 0x15u) { *eax = mock_c15_eax; *ebx = mock_c15_ebx; *ecx = mock_c15_ecx; }
  else if (leaf == 0x80000000u) *eax = mock_max_ext;
  else if (leaf == 0x80000001u) *edx = mock_rdtscp_bit ? (1u << 27) : 0;
  else if (leaf == 0x80000007u) *edx = mock_inv_tsc_bit ? (1u << 8) : 0;
}
uint64_t test_rdtsc(void)
{
  if (mock_tsc_backwards) {
    mock_tsc_step++;
    return mock_tsc_base - (uint64_t)mock_tsc_step * 1000ull;
  }
  if (qpc_realtime) {
    uint64_t ns = host_mono_ns();
    return mock_tsc_base + (uint64_t)(((unsigned __int128)ns * mock_tsc_hz) / 1000000000ull);
  }
  if (clock_ps < 0) {
    uint64_t abs_ps = (uint64_t)(-clock_ps);
    uint64_t off = (uint64_t)(((unsigned __int128)abs_ps * mock_tsc_hz) / 1000000000000ull);
    return mock_tsc_base > off ? mock_tsc_base - off : 0;
  }
  uint64_t ps = (uint64_t)clock_ps;
  if (mock_tsc_hz_2 && mock_tsc_switch_ps && ps > mock_tsc_switch_ps) {
    uint64_t part1 = (uint64_t)(((unsigned __int128)mock_tsc_switch_ps * mock_tsc_hz) / 1000000000000ull);
    uint64_t part2 = (uint64_t)(((unsigned __int128)(ps - mock_tsc_switch_ps) * mock_tsc_hz_2) / 1000000000000ull);
    return mock_tsc_base + part1 + part2;
  }
  return mock_tsc_base + (uint64_t)(((unsigned __int128)ps * mock_tsc_hz) / 1000000000000ull);
}
static void (*yield_hook)(void);
static void (*cas_hook)(volatile LONG *p, LONG v, LONG cmp);
static int (*prio_hook)(DWORD tid);
static volatile LONG prio_calls;
static char log_cap[4096];
static size_t log_cap_len;
static pthread_mutex_t log_cap_mu = PTHREAD_MUTEX_INITIALIZER;
void test_yield(void) { if (ps_per_turn) clock_ps += ps_per_turn; if (yield_hook) yield_hook(); }
/* a wait's later steps: with a hook, time is what the sleeps add up to */
static void (*switch_hook)(void), (*sleep_hook)(void);
static DWORD tick_ms;
void test_switch(void) { if (switch_hook) switch_hook(); else sched_yield(); }
void test_sleep(DWORD ms) { tick_ms += ms; if (sleep_hook) sleep_hook(); else usleep(ms * 1000); }
DWORD test_tick(void) { return tick_ms; }
void test_after_cas(volatile LONG *p, LONG v, LONG cmp) { if (cas_hook) cas_hook(p, v, cmp); }
int test_thread_priority(DWORD tid)
{
  InterlockedIncrement(&prio_calls);
  return prio_hook ? prio_hook(tid) : THREAD_PRIORITY_NORMAL;
}
void test_log_write(const char *buf, size_t n)
{
  pthread_mutex_lock(&log_cap_mu);
  if (n < sizeof log_cap - log_cap_len) {
    memcpy(log_cap + log_cap_len, buf, n);
    log_cap_len += n;
    log_cap[log_cap_len] = 0;
  }
  pthread_mutex_unlock(&log_cap_mu);
}
static void reset_log_cap(void)
{
  pthread_mutex_lock(&log_cap_mu);
  log_cap_len = 0;
  log_cap[0] = 0;
  pthread_mutex_unlock(&log_cap_mu);
}
BOOL test_protect(void *a, size_t n)
{
  (void)a; (void)n;
  protects++;
  if (protect_fail_at && protects == protect_fail_at) return 0;
  return protect_ok;
}
BOOL test_cs_init(void *cs, DWORD spin) { (void)cs; cs_init_spin = spin; return 1; }

#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static void put32(void *p, uint32_t v) { memcpy(p, &v, 4); }
static void putp(void *p, uintptr_t v) { memcpy(p, &v, sizeof v); }
static uint32_t f32(int f, int s, int e, int off) { uint32_t v; memcpy(&v, ents[f][s][e] + off, 4); return v; }
/* the name offset each entry starts with: unique, so a remapped entry shows its donor */
static uint32_t name_of(int s, int e) { return 1000 + 100 * s + e; }
/* 1 when Larger font x now carries the fields of font e at step s */
static int took(int x, int e, int s)
{
  return f32(0, 2, x, 0x10) == name_of(s, e) && f32(0, 2, x, 0x14) == 2000 + name_of(s, e) &&
         f32(0, 2, x, 4) == known[e].s4[s] && f32(0, 2, x, 8) == known[e].s8[s];
}
static int untouched(int x) { return f32(0, 2, x, 0x10) == name_of(2, x) && f32(0, 2, x, 8) == known[x].s8[2]; }

static void build(int size, float inv)
{
  memset(fc, 0, sizeof fc); memset(fams, 0, sizeof fams); memset(steps, 0, sizeof steps); memset(ents, 0, sizeof ents);
  for (int f = 0; f < 7; f++) {
    if (f >= 2 && f <= 4) continue;
    int n = f == 6 ? 10 : 14;
    putp(fams[f] + 8, (uintptr_t)steps[f]);
    put32(fams[f] + 0x14, 3);
    for (int s = 0; s < 3; s++) {
      putp(steps[f][s] + 8, (uintptr_t)ents[f][s]);
      put32(steps[f][s] + 0x14, n);
      for (int e = 0; e < n; e++) {
        uint32_t w = f == 0 ? known[e].s4[s] : 23 + e + 2 * s, h = f == 0 ? known[e].s8[s] : 23 + e + 2 * s;
        put32(ents[f][s][e] + 4, w);
        put32(ents[f][s][e] + 8, h);
        put32(ents[f][s][e] + 12, 13);
        put32(ents[f][s][e] + 16, f == 0 ? name_of(s, e) : 0);
        put32(ents[f][s][e] + 20, f == 0 ? 2000 + name_of(s, e) : 0);
      }
    }
  }
  memset(vtab, 0, sizeof vtab);
  get_scale = (uintptr_t)&vtab[7];
  vtab[0] = get_scale;
  putp(fc + FC_VTABLE, (uintptr_t)vtab);
  put32(fc + FC_LOADED, 1);
  put32(fc + FC_FAMILY, 0);
  put32(fc + FC_SIZE, (uint32_t)size);
  memcpy(fc + FC_INV_SCALE, &inv, 4);
  putp(fc + FC_FAMILIES, (uintptr_t)fams);
  put32(fc + FC_NFAMILIES, 7);
  putp(fc + FC_NAMES, (uintptr_t)names);
  put32(fc + FC_NNAMES, 0);  /* the fake name offsets point nowhere: log_fonts prints no names */
  putp(fc + FC_RANGES, (uintptr_t)ranges);
  put32(fc + FC_NRANGES, 13);
  ctx = (uintptr_t)fc;
  image = 0;
  image_end = UINTPTR_MAX;
  ui_w = (uintptr_t)&g_w; ui_h = (uintptr_t)&g_h; ui_px = (uintptr_t)&g_px;
  g_w = 3141; g_h = 1767; g_px = inv;  /* 3840x2160 at Larger */
  screen_w = 3840; screen_h = 2160;
  ini_scale = ini_enabled = ini_sans = ini_keep = ini_csspin = ini_imports = env_imports = ini_barge_cs = env_barge_cs =
    ini_fast_qpc = env_fast_qpc = NULL;
}

static int run(const char *name)
{
  printf("--- %s\n", name);
  read_config();
  return try_apply(1);
}

/* ---- the cinema text detour ---- */

static int32_t rel_at(const uint8_t *c, int off) { return sig_rel32(c + off); }
/* the rel32 at c[off] (an instruction ending at `end` bytes into c) targets `want` */
static int targets(const uint8_t *c, uintptr_t va, int off, int end, uintptr_t want)
{
  return va + end + rel_at(c, off) == want;
}

/* The real Gw2-64.exe's .text, read-only, when GW2_EXE names it (scripts/build-ui-scale.zsh
 * passes the bottle's copy): each pattern must match once in it, and what the match leads to must
 * be inside the image. *stamp is the exe's TimeDateStamp, which names the build. exe_lo and exe_hi
 * are the image's bounds. */
static uintptr_t exe_lo, exe_hi;
static uint8_t *load_text(const char *path, size_t *len, uintptr_t *va, uint32_t *stamp)
{
  FILE *f = path ? fopen(path, "rb") : NULL;
  if (!f) return NULL;
  uint8_t h[0x1000];
  size_t got = fread(h, 1, sizeof h, f);
  uint32_t pe = 0;
  memcpy(&pe, h + 0x3c, 4);
  if (got < sizeof h || pe > sizeof h - 0x200 || memcmp(h + pe, "PE\0\0", 4)) { fclose(f); return NULL; }
  uint16_t nsec, optsz;
  uint64_t base;
  uint32_t isize;
  memcpy(&nsec, h + pe + 6, 2);
  memcpy(&optsz, h + pe + 20, 2);
  memcpy(&base, h + pe + 24 + 24, 8);
  memcpy(&isize, h + pe + 24 + 56, 4);
  exe_lo = (uintptr_t)base;
  exe_hi = (uintptr_t)(base + isize);
  memcpy(stamp, h + pe + 8, 4);
  uint8_t *out = NULL;
  for (int i = 0; i < nsec && pe + 24 + optsz + 40 * (i + 1) <= sizeof h; i++) {
    const uint8_t *s = h + pe + 24 + optsz + 40 * i;
    if (memcmp(s, ".text", 6)) continue;
    uint32_t vsize, rva, rawsize, raw;
    memcpy(&vsize, s + 8, 4); memcpy(&rva, s + 12, 4); memcpy(&rawsize, s + 16, 4); memcpy(&raw, s + 20, 4);
    *len = rawsize < vsize ? rawsize : vsize;
    out = malloc(*len);
    if (out && (fseek(f, raw, SEEK_SET) || fread(out, 1, *len, f) != *len)) { free(out); out = NULL; }
    *va = (uintptr_t)(base + rva);
  }
  fclose(f);
  return out;
}

/* `va` in load_text's .text is a getter (lea rax,[rip+x]; ret) of something inside the image, past
 * .text */
static int exe_getter(const uint8_t *x, size_t len, uintptr_t xva, uintptr_t va)
{
  if (va < xva || va - xva + 8 > len) return 0;
  const uint8_t *g = x + (va - xva);
  uintptr_t to = va + 7 + sig_rel32(g + 3);
  return !memcmp(g, "\x48\x8d\x05", 3) && g[7] == 0xc3 && to >= xva + len && to < exe_hi;
}

static void test_cinema(void)
{
  printf("--- cinema text detour\n");
  const uint8_t lea[CINE_SITE_LEN] = { 0x4c, 0x8d, 0xb6, 0xfc, 0x02, 0x00, 0x00 };
  uint8_t c[CINE_SLOTS];
  memset(c, 0xcc, sizeof c);
  /* made-up addresses: an image at 0x10000000, a page just below it */
  uintptr_t va = 0x0fff0000, back = 0x10200047, inv = 0x12000000 + FC_INV_SCALE, s = va + CINE_SLOTS;
  int n = cine_tramp(c, va, back, inv, lea);
  CHECK(n == 84, "trampoline is %d bytes, want 84", n);
  CHECK(!memcmp(c, "\x48\x89\x1d", 3) && targets(c, va, 3, 7, s + offsetof(cine_slots_t, key)), "mov [key], rbx");
  CHECK(!memcmp(c + 7, "\x48\x89\x35", 3) && targets(c, va, 10, 14, s + offsetof(cine_slots_t, obj)), "mov [obj], rsi");
  CHECK(!memcmp(c + 14, "\xf3\x0f\x10\x86\xd8\x02\x00\x00", 8), "movss xmm0,[rsi+0x2d8]");
  CHECK(targets(c, va, 26, 30, s + offsetof(cine_slots_t, units)), "movss [units], xmm0");
  CHECK(!memcmp(c + 30, "\xf3\x0f\x10\x0d", 4) && targets(c, va, 34, 38, inv), "movss xmm1,[1/scale]");
  CHECK(!memcmp(c + 38, "\x0f\x57\xd2\x0f\x2f\xca\x76", 7) && 38 + 8 + c[45] == 72, "the guard must skip to the displaced lea");
  CHECK(!memcmp(c + 46, "\xf3\x0f\x5e\xc1\xf3\x0f\x11\x86\xd8\x02\x00\x00", 12), "divss; store +0x2d8");
  CHECK(targets(c, va, 62, 66, s + offsetof(cine_slots_t, px)) && !memcmp(c + 66, "\xff\x05", 2) &&
        targets(c, va, 68, 72, s + offsetof(cine_slots_t, count)), "px and count slots");
  CHECK(!memcmp(c + 72, lea, CINE_SITE_LEN) && c[79] == 0xe9 && targets(c, va, 80, 84, back), "lea r14,[rsi+0x2fc]; jmp back");
  CHECK(n <= CINE_SLOTS && c[n] == 0xcc, "wrote past its length");
  CHECK(CINE_SLOTS % 0x1000 == 0, "the slots share the read-execute code page (crashed 2026-11-04)");
  printf("trampoline:");
  for (int i = 0; i < n; i++) printf(" %02x", c[i]);
  printf("\n");
  CHECK(cine_tramp(c, 0x40000000000ull, back, inv, lea) == 0, "an unreachable page must be refused");

  /* the site's checks, on a made-up .text: the getter call, the pattern, the use after it */
  static uint8_t t[0x400];
  uint8_t pb[256], pm[256], ub[64], um[64];
  int pn = sig_parse(SIG_CINE_TEXT_FONT, pb, pm, 256), un = sig_parse(SIG_CINE_TEXT_USE, ub, um, 64);
  uintptr_t tva = 0x10001000, getter = tva + 0x300;
  memset(t, 0x90, sizeof t);
  memcpy(t + 0x40, pb, pn);
  put32(t + 0x41, (uint32_t)(getter - (tva + 0x45)));
  memcpy(t + 0x40 + CINE_SITE + 0x150, ub, un);
  char why[160];
  CHECK(cine_find(t, sizeof t, tva, getter, why, sizeof why) == tva + 0x40 + CINE_SITE, "made-up site not found");
  CHECK(!cine_find(t, sizeof t, tva, getter + 16, why, sizeof why), "a call to another function must be refused");
  t[0x40 + CINE_SITE + 0x150] = 0x90;
  CHECK(!cine_find(t, sizeof t, tva, getter, why, sizeof why), "a site without the height's use must be refused");

  /* the game's own .text, when there */
  size_t len = 0;
  uintptr_t xva = 0;
  uint32_t stamp = 0;
  uint8_t *x = load_text(getenv("GW2_EXE"), &len, &xva, &stamp);
  if (!x) { printf("(GW2_EXE not set or unreadable: the real .text is not checked)\n"); return; }
  int cnt;
  ptrdiff_t w = sig_scan(x, len, SIG_FONT_SET_SIZE, &cnt);
  CHECK(w >= 0, "FontSetSize matched %d times", cnt);
  if (w >= 0) {
    uintptr_t g = xva + w + 13 + sig_rel32(x + w + 9);
    uintptr_t site = cine_find(x, len, xva, g, why, sizeof why);
    printf("real .text (build %08x): getter %#lx, cinema site %#lx%s%s\n", stamp, (unsigned long)g,
           (unsigned long)site, site ? "" : ": ", site ? "" : why);
    CHECK(site, "cinema site not found in the real .text: %s", why);
    CHECK(exe_getter(x, len, xva, g), "FontSetSize's call is not to a getter of a variable in the image");
    CHECK(!site || (site >= xva && site + CINE_SITE_LEN <= xva + len), "the cinema site is outside .text");
    if (site) CHECK(!memcmp(x + (site - xva), lea, CINE_SITE_LEN), "the site is not lea r14,[rsi+0x2fc]");
  }
  free(x);
}

/* ---- the critical section spin (csspin=) ---- */

/* A made-up exe's import table: KERNEL32.dll imports EnterCriticalSection,
 * InitializeCriticalSection, ordinal 5 and InitializeCriticalSectionAndSpinCount (slots 0x1c0-
 * 0x1d8); an API set imports InitializeCriticalSection too (0x220); a third has no name table. */
static _Alignas(16) uint8_t img[0x400];
static uint64_t slot(int at) { uint64_t v; memcpy(&v, img + at, 8); return v; }
static void put64(int at, uint64_t v) { memcpy(img + at, &v, 8); }
static void build_image(void)
{
  memset(img, 0, sizeof img);
  ((IMAGE_DOS_HEADER *)img)->e_lfanew = 0x40;
  IMAGE_NT_HEADERS64 *nt = (IMAGE_NT_HEADERS64 *)(img + 0x40);
  nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT] = (IMAGE_DATA_DIRECTORY){ 0x100, 4 * sizeof(IMAGE_IMPORT_DESCRIPTOR) };
  IMAGE_IMPORT_DESCRIPTOR *d = (IMAGE_IMPORT_DESCRIPTOR *)(img + 0x100);
  d[0] = (IMAGE_IMPORT_DESCRIPTOR){ .OriginalFirstThunk = 0x180, .Name = 0x380, .FirstThunk = 0x1c0 };
  d[1] = (IMAGE_IMPORT_DESCRIPTOR){ .OriginalFirstThunk = 0x200, .Name = 0x3a0, .FirstThunk = 0x220 };
  d[2] = (IMAGE_IMPORT_DESCRIPTOR){ .OriginalFirstThunk = 0, .Name = 0x380, .FirstThunk = 0x240 };
  const char *fn[] = { "EnterCriticalSection", "InitializeCriticalSection", "InitializeCriticalSectionAndSpinCount" };
  for (int i = 0; i < 3; i++) memcpy(img + 0x300 + 0x20 * i + 2, fn[i], strlen(fn[i]) + 1);
  memcpy(img + 0x380, "KERNEL32.dll", 13);
  memcpy(img + 0x3a0, "api-ms-win-core-synch-l1-2-0.dll", 33);
  put64(0x180, 0x300); put64(0x188, 0x320); put64(0x190, IMAGE_ORDINAL_FLAG64 | 5); put64(0x198, 0x340);
  put64(0x1c0, 0x1111); put64(0x1c8, 0x2222); put64(0x1d0, 0x3333); put64(0x1d8, 0x4444);
  put64(0x200, 0x320); put64(0x220, 0x6666);
  put64(0x240, 0x5555);
}

/* Builds the image, sets the ini and the clock, runs cs_install; 1 when the image is unchanged */
static int cs_run(const char *name, const char *enabled, const char *csspin, int64_t ps)
{
  static uint8_t before[sizeof img];
  printf("--- %s\n", name);
  build_image();
  memcpy(before, img, sizeof img);
  ini_scale = ini_sans = ini_keep = ini_imports = env_imports = ini_barge_cs = env_barge_cs = ini_fast_qpc = env_fast_qpc = NULL;
  ini_enabled = enabled;
  ini_csspin = csspin;
  clock_ps = 0;
  ps_per_turn = ps;
  qpc_calls = protects = 0;
  read_config();
  cs_install((uintptr_t)img);
  qpf_ok = protect_ok = 1;
  jump_at = 0;
  return !memcmp(img, before, sizeof img);
}

static void test_csspin(void)
{
  const int64_t rosetta = 240;  /* 2,000 turns in 0.48 us (scratch-D/pause_bench.c, 2026-11-10) */
  qpf_ok = protect_ok = 1;
  /* off: the import table is untouched, nothing is timed or unprotected */
  const char *off[][3] = { { "csspin not set", NULL, NULL }, { "csspin=0", NULL, "0" },
                           { "enabled=0, csspin=5", "0", "5" }, { "csspin=abc", NULL, "abc" }, { "csspin=-5", NULL, "-5" } };
  for (int i = 0; i < 5; i++)
    CHECK(cs_run(off[i][0], off[i][1], off[i][2], rosetta) && !protects && !qpc_calls, "%s: the import table changed", off[i][0]);

  CHECK(!cs_run("csspin=5 at Rosetta's 0.24 ns a turn", NULL, "5", rosetta), "nothing redirected");
  CHECK(cs_count > 20833 * 0.99 && cs_count < 20833 * 1.01, "spin count %lu, want 20833 (5 us / 0.24 ns) within 1%%",
        (unsigned long)cs_count);
  CHECK(slot(0x1c8) == (uintptr_t)cs_init && slot(0x220) == (uintptr_t)cs_init, "both imports of InitializeCriticalSection redirected");
  CHECK(protects == 4, "%d VirtualProtect calls, want 2 per import", protects);
  uint64_t got = slot(0x1c8);
  put64(0x1c8, 0x2222);
  put64(0x220, 0x6666);
  uint8_t now[sizeof img];
  memcpy(now, img, sizeof img);
  build_image();
  CHECK(!memcmp(now, img, sizeof img), "something besides the two InitializeCriticalSection slots changed");
  cs_init_spin = 0;
  CRITICAL_SECTION cs;
  ((void (*)(CRITICAL_SECTION *))(uintptr_t)got)(&cs);
  CHECK(cs_init_spin == cs_count, "the redirect passed spin count %lu, not %lu", (unsigned long)cs_init_spin,
        (unsigned long)cs_count);

  jump_at = 10; jump_ps = 1000000000;  /* the last of 5 runs preempted for 1 ms */
  cs_run("csspin=5 at 1 us a turn, one run preempted", NULL, "5", 1000000);
  CHECK(cs_count == 5, "spin count %lu, want 5 (the fastest run decides)", (unsigned long)cs_count);

  cs_run("csspin=100000: the most a spin count holds", NULL, "100000", rosetta);
  CHECK(cs_count == 0xffffff, "spin count %lx, want 0xffffff", (unsigned long)cs_count);

  qpf_ok = 0;
  CHECK(cs_run("csspin=5, no clock", NULL, "5", rosetta), "redirected without a calibration");
  CHECK(cs_run("csspin=5, a clock that stands still", NULL, "5", 0) && qpc_calls == 30,
        "redirected, or timed past 2^24 turns (%d clock reads, want 30)", qpc_calls);
  protect_ok = 0;
  CHECK(cs_run("csspin=5, VirtualProtect fails", NULL, "5", rosetta), "wrote an import it could not unprotect");
}

/* ---- the eight imports in x86 code (imports=) ---- */

/* imports.S's tables, here made-up addresses */
const uintptr_t imp_bodies[IMP_BASE_N] = { 0xb000, 0xb001, 0xb002, 0xb003, 0xb004, 0xb005, 0xb006, 0xb007 };
const uintptr_t imp_counted[IMP_BASE_N] = { 0xc000, 0xc001, 0xc002, 0xc003, 0xc004, 0xc005, 0xc006, 0xc007 };
const uintptr_t imp_barge_cs[3] = { 0xd002, 0xd003, 0xd004 };
const uintptr_t imp_barge_cs_counted[3] = { 0xe002, 0xe003, 0xe004 };
const uintptr_t imp_fast_qpc[2] = { 0xf000, 0xf001 };
const uintptr_t imp_fast_qpc_counted[2] = { 0xf100, 0xf101 };
char imp_slist_pop_load[1], imp_slist_pop_retry[1];

/* Two made-up DLL images, kernel32 and ntdll, 0x1000 bytes each, and whether ntdll exports
 * RtlpUnWaitCriticalSection, RtlWaitOnAddress, RtlWakeAddressSingle and the vectored handler */
static _Alignas(16) uint8_t k32[0x1000], ntd[0x1000];
static int unwait_ok, wait_addr_ok, wake_single_ok, veh_ok, vehs;
static void *veh_seen;
HMODULE test_module(const char *name)
{
  if (!strcmp(name, "kernel32.dll")) return k32;
  if (!strcmp(name, "ntdll.dll")) return ntd;
  return NULL;
}
void *test_proc(HMODULE m, const char *name)
{
  if (m != ntd) return NULL;
  if (unwait_ok && !strcmp(name, "RtlpUnWaitCriticalSection")) return ntd + 0x800;
  if (wait_addr_ok && !strcmp(name, "RtlWaitOnAddress")) return ntd + 0x810;
  if (wake_single_ok && !strcmp(name, "RtlWakeAddressSingle")) return ntd + 0x820;
  return NULL;
}
void *test_add_veh(ULONG first, void *handler) { (void)first; vehs++; veh_seen = handler; return veh_ok ? handler : NULL; }
static void fake_dll(uint8_t *m)
{
  memset(m, 0, 0x1000);
  ((IMAGE_DOS_HEADER *)m)->e_lfanew = 0x40;
  ((IMAGE_NT_HEADERS64 *)(m + 0x40))->OptionalHeader.SizeOfImage = 0x1000;
}

/* The exe: KERNEL32.dll imports the eight (slots 0x300 + 8 * i) and one more name, CloseHandle
 * (0x340); an API set imports TlsGetValue again (0x380). Where each slot points: kernel32's
 * GetCurrentThreadId, TlsGetValue and QueryDepthSList stubs, ntdll's functions for the rest. */
static _Alignas(16) uint8_t xi[0x1000];
static uintptr_t xi_want[IMP_N];
static uint64_t xslot(int at) { uint64_t v; memcpy(&v, xi + at, 8); return v; }
static void xput(int at, uint64_t v) { memcpy(xi + at, &v, 8); }
static void build_exe(void)
{
  memset(xi, 0, sizeof xi);
  fake_dll(k32);
  fake_dll(ntd);
  ((IMAGE_DOS_HEADER *)xi)->e_lfanew = 0x40;
  IMAGE_NT_HEADERS64 *nt = (IMAGE_NT_HEADERS64 *)(xi + 0x40);
  nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT] = (IMAGE_DATA_DIRECTORY){ 0x100, 3 * sizeof(IMAGE_IMPORT_DESCRIPTOR) };
  IMAGE_IMPORT_DESCRIPTOR *d = (IMAGE_IMPORT_DESCRIPTOR *)(xi + 0x100);
  d[0] = (IMAGE_IMPORT_DESCRIPTOR){ .OriginalFirstThunk = 0x200, .Name = 0xf00, .FirstThunk = 0x300 };
  d[1] = (IMAGE_IMPORT_DESCRIPTOR){ .OriginalFirstThunk = 0x280, .Name = 0xf20, .FirstThunk = 0x380 };
  strcpy((char *)xi + 0xf00, "KERNEL32.dll");
  strcpy((char *)xi + 0xf20, "api-ms-win-core-processthreads-l1-1-0.dll");
  for (int i = 0; i <= IMP_N; i++) {
    const char *n = i < IMP_N ? imp_names[i] : "CloseHandle";
    memcpy(xi + 0x400 + 0x40 * i + 2, n, strlen(n) + 1);
    xput(0x200 + 8 * i, 0x400 + 0x40 * i);
    uintptr_t at = i == 0 || i == 1 || i == 7 || i == 8 ? (uintptr_t)k32 + 0x100 + 0x10 * i : (uintptr_t)ntd + 0x100 + 0x10 * i;
    if (i < IMP_N) xi_want[i] = at;
    xput(0x300 + 8 * i, i < IMP_N ? at : (uintptr_t)k32 + 0x500);
  }
  xput(0x280, 0x400 + 0x40);  /* the API set's TlsGetValue: elsewhere in kernel32 */
  xput(0x380, (uintptr_t)k32 + 0x900);
}

/* Builds the exe, sets the ini, the environment and the hooks, runs imp_install; 1 when the exe is
 * unchanged */
static int imp_load(const char *name, const char *enabled, const char *ini, const char *env,
                    const char *b_ini, const char *b_env, const char *q_ini, const char *q_env)
{
  static uint8_t before[sizeof xi];
  printf("--- %s\n", name);
  build_exe();
  memcpy(before, xi, sizeof xi);
  ini_scale = ini_sans = ini_keep = ini_csspin = ini_launcher = NULL;
  ini_enabled = enabled;
  ini_imports = ini;
  env_imports = env;
  ini_barge_cs = b_ini;
  env_barge_cs = b_env;
  ini_fast_qpc = q_ini;
  env_fast_qpc = q_env;
  memset(imp_old, 0, sizeof imp_old);
  imp_unwait = 0;
  qpc_base_tsc = 0; qpc_base_qpc = 0; qpc_mul = 0; qpc_shift = 0;
  protects = vehs = 0;
  read_config();
  imp_install((uintptr_t)xi);
  unwait_ok = wait_addr_ok = wake_single_ok = veh_ok = protect_ok = 1;
  protect_fail_at = 0;
  return !memcmp(xi, before, sizeof xi);
}

static int imp_run(const char *name, const char *enabled, const char *ini, const char *env)
{
  return imp_load(name, enabled, ini, env, NULL, NULL, NULL, NULL);
}

static int imp_barge_run(const char *name, const char *enabled, const char *ini, const char *env,
                         const char *b_ini, const char *b_env)
{
  return imp_load(name, enabled, ini, env, b_ini, b_env, NULL, NULL);
}

static int imp_qpc_run(const char *name, const char *enabled, const char *ini, const char *env,
                       const char *q_ini, const char *q_env, const char *b_ini)
{
  return imp_load(name, enabled, ini, env, b_ini, NULL, q_ini, q_env);
}

/* every slot i in `bits` points at to[i] (or barge_to[i-2] when barge_to != NULL and 2<=i<=4)
 * and kept its old pointer in imp_old; every other one as built; the API set's and CloseHandle's
 * slots as built */
static int imp_slots_all(const uintptr_t *to, const uintptr_t *barge_to, uintptr_t qpc_to, unsigned bits)
{
  for (int i = 0; i < IMP_N; i++) {
    uintptr_t want = i == IMP_QPC ? qpc_to
                   : (barge_to && i >= IMP_CS_FIRST && i <= IMP_LEAVE ? barge_to[i - IMP_CS_FIRST] : to[i]);
    if (bits >> i & 1) { if (xslot(0x300 + 8 * i) != want || imp_old[i] != xi_want[i]) return 0; }
    else if (xslot(0x300 + 8 * i) != xi_want[i]) return 0;
  }
  return xslot(0x380) == (uintptr_t)k32 + 0x900 && xslot(0x300 + 8 * IMP_N) == (uintptr_t)k32 + 0x500;
}

static int imp_slots_barge(const uintptr_t *to, const uintptr_t *barge_to, unsigned bits)
{
  return imp_slots_all(to, barge_to, imp_fast_qpc[QPC_MODE_SERIALIZE], bits);
}

static int imp_slots(const uintptr_t *to, unsigned bits)
{
  return imp_slots_all(to, NULL, to == imp_counted ? imp_fast_qpc_counted[QPC_MODE_SERIALIZE] : imp_fast_qpc[QPC_MODE_SERIALIZE], bits);
}

static void test_imports(void)
{
  unwait_ok = wait_addr_ok = wake_single_ok = veh_ok = protect_ok = 1;
  ps_per_turn = 1000000;  /* 1 us a turn: barge_cs=1 measures the TSC */
  const char *off[][4] = { { "imports not set", NULL, NULL, NULL }, { "imports=0", NULL, "0", NULL },
                           { "imports=yes", NULL, "yes", NULL },
                           { "GW2_UI_SCALE_IMPORTS=0 over imports=1", NULL, "1", "0" },
                           { "a GW2_UI_SCALE_IMPORTS too long to read, over imports=1", NULL, "1", "1111111111111111111" } };
  for (int i = 0; i < 5; i++)
    CHECK(imp_run(off[i][0], off[i][1], off[i][2], off[i][3]) && !protects && !vehs, "%s: the import table changed", off[i][0]);

  /* enabled=0, as the app writes it with the larger interface off (#415): the eight slots and
   * nothing else, so no spin count from csspin=5 and no font worker */
  printf("--- enabled=0, imports=1, csspin=5: the load\n");
  build_exe();
  ini_scale = ini_sans = ini_keep = env_imports = NULL;
  ini_enabled = "0"; ini_imports = "1"; ini_csspin = "5";
  memset(imp_old, 0, sizeof imp_old);
  imp_unwait = 0; protects = vehs = 0; cs_count = 0;
  CHECK(!ui_scale_load((uintptr_t)xi), "the font worker would start");
  CHECK(imp_slots(imp_bodies, 0xff) && vehs == 1 && cs_count == 0, "not the eight slots alone (spin count %lu)", (unsigned long)cs_count);
  printf("--- enabled=1, imports=0: the load\n");
  build_exe();
  ini_enabled = NULL; ini_imports = "0"; ini_csspin = NULL;
  memset(imp_old, 0, sizeof imp_old);
  protects = vehs = 0;
  CHECK(ui_scale_load((uintptr_t)xi) && imp_slots(imp_bodies, 0) && !protects, "the font worker wouldn't start, or a slot changed");

  CHECK(!imp_run("imports=1", NULL, "1", NULL), "nothing redirected");
  CHECK(imp_slots(imp_bodies, 0xff), "the eight slots not at their bodies, or another slot changed");
  CHECK(imp_unwait == (uintptr_t)ntd + 0x800, "RtlpUnWaitCriticalSection not kept for the leave's wake");
  CHECK(vehs == 1 && veh_seen == (void *)imp_guard && protects == 16, "%d handlers, %d VirtualProtect calls", vehs, protects);
  CHECK(cfg.imports == IMPORTS_ON && imp_main_tid == 0x640, "the loading thread's id not kept");

  CHECK(!imp_run("GW2_UI_SCALE_IMPORTS=count over imports=0", NULL, "0", "count") && imp_slots(imp_counted, 0xff),
        "the counting entries not in the slots");

  build_exe();
  xput(0x300 + 8 * 3, 0x1111);
  ini_imports = "1"; env_imports = NULL; ini_enabled = NULL;
  memset(imp_old, 0, sizeof imp_old);
  printf("--- imports=1, EnterCriticalSection's slot outside kernel32 and ntdll\n");
  read_config();
  imp_install((uintptr_t)xi);
  xi_want[3] = 0x1111;
  CHECK(imp_slots(imp_bodies, 0xf7) && !imp_old[3], "a slot outside kernel32 and ntdll changed, or the rest didn't");

  /* the first TlsGetValue slot (KERNEL32.dll's) points outside kernel32 and ntdll, the API set's
   * into kernel32: the first is the reference, so neither changes */
  build_exe();
  xput(0x308, 0x2222);
  xput(0x380, xi_want[1]);
  memset(imp_old, 0, sizeof imp_old);
  printf("--- imports=1, the first TlsGetValue slot outside kernel32, the second inside\n");
  read_config();
  imp_install((uintptr_t)xi);
  CHECK(xslot(0x308) == 0x2222 && xslot(0x380) == xi_want[1] && !imp_old[1] && xslot(0x300) == imp_bodies[0],
        "a later slot of a name changed though the first of it points outside kernel32 and ntdll");
  build_exe();
  xput(0x308, 0);
  xput(0x380, xi_want[1]);
  memset(imp_old, 0, sizeof imp_old);
  printf("--- imports=1, the first TlsGetValue slot null, the second inside kernel32\n");
  imp_install((uintptr_t)xi);
  CHECK(xslot(0x308) == 0 && xslot(0x380) == xi_want[1] && !imp_old[1], "a later slot changed though the first of its name is null");

  unwait_ok = 0;
  CHECK(!imp_run("imports=1, ntdll without RtlpUnWaitCriticalSection", NULL, "1", NULL) && imp_slots(imp_bodies, 0xef),
        "LeaveCriticalSection changed without the wake, or the rest didn't");
  veh_ok = 0;
  CHECK(!imp_run("imports=1, no vectored handler: no SList bodies", NULL, "1", NULL) && imp_slots(imp_bodies, 0x1f),
        "an SList body went in without the pop's fault guard");
  protect_ok = 0;
  CHECK(imp_run("imports=1, VirtualProtect fails", NULL, "1", NULL), "wrote an import it could not unprotect");

  /* the guard: an access violation at the pop's load goes back to the header, nothing else is its */
  EXCEPTION_RECORD r = { EXCEPTION_ACCESS_VIOLATION };
  CONTEXT c = { (uintptr_t)imp_slist_pop_load };
  EXCEPTION_POINTERS e = { &r, &c };
  imp_restarts = 0;
  CHECK(imp_guard(&e) == EXCEPTION_CONTINUE_EXECUTION && c.Rip == (uintptr_t)imp_slist_pop_retry && imp_restarts == 1,
        "the pop's fault not sent back to the header");
  c.Rip = (uintptr_t)imp_slist_pop_load + 1;
  CHECK(imp_guard(&e) == EXCEPTION_CONTINUE_SEARCH && c.Rip == (uintptr_t)imp_slist_pop_load + 1, "took a fault elsewhere");
  c.Rip = (uintptr_t)imp_slist_pop_load;
  r.ExceptionCode = 0x80000003u;
  CHECK(imp_guard(&e) == EXCEPTION_CONTINUE_SEARCH && c.Rip == (uintptr_t)imp_slist_pop_load, "took another exception");

  /* barge_cs= config and install */
  CHECK(imp_barge_run("imports=0, barge_cs=1: untouched", NULL, "0", NULL, "1", NULL) && !protects && !vehs,
        "barge_cs=1 changed imports while imports=0");
  CHECK(!imp_barge_run("imports=1, barge_cs=1", NULL, "1", NULL, "1", NULL) &&
        imp_slots_barge(imp_bodies, imp_barge_cs, 0xff),
        "barge_cs=1 did not install barging CS bodies");
  CHECK(!imp_barge_run("imports=1, GW2_UI_SCALE_BARGE_CS=1 over barge_cs=0", NULL, "1", NULL, "0", "1") &&
        imp_slots_barge(imp_bodies, imp_barge_cs, 0xff),
        "GW2_UI_SCALE_BARGE_CS=1 did not override barge_cs=0");
  CHECK(!imp_barge_run("imports=1, GW2_UI_SCALE_BARGE_CS=0 over barge_cs=1", NULL, "1", NULL, "1", "0") &&
        imp_slots(imp_bodies, 0xff),
        "GW2_UI_SCALE_BARGE_CS=0 did not disable barge_cs=1");
  CHECK(!imp_barge_run("imports=1, barge_cs=yes (invalid)", NULL, "1", NULL, "yes", NULL) &&
        imp_slots(imp_bodies, 0xff),
        "invalid barge_cs enabled barging");
  CHECK(!imp_barge_run("imports=1, GW2_UI_SCALE_BARGE_CS too long over barge_cs=1", NULL, "1", NULL, "1", "1111111111111111111") &&
        imp_slots(imp_bodies, 0xff),
        "overlong GW2_UI_SCALE_BARGE_CS enabled barging");
  CHECK(!imp_barge_run("imports=count, barge_cs=1", NULL, "count", NULL, "1", NULL) &&
        imp_slots_barge(imp_counted, imp_barge_cs_counted, 0xff),
        "imports=count with barge_cs=1 did not install counted barging CS bodies");
  /* enabled=0 with barge_cs=1 */
  printf("--- enabled=0, imports=1, barge_cs=1: the load\n");
  build_exe();
  ini_scale = ini_sans = ini_keep = ini_csspin = env_imports = env_barge_cs = ini_launcher = NULL;
  ini_enabled = "0"; ini_imports = "1"; ini_barge_cs = "1";
  memset(imp_old, 0, sizeof imp_old);
  imp_unwait = 0; protects = vehs = 0;
  CHECK(!ui_scale_load((uintptr_t)xi) && imp_slots_barge(imp_bodies, imp_barge_cs, 0xff),
        "enabled=0 with barge_cs=1 did not install barging bodies alone");
  /* missing RtlWaitOnAddress or RtlWakeAddressSingle -> refuse barge_cs, keep standard bodies */
  wait_addr_ok = 0;
  CHECK(!imp_barge_run("imports=1, barge_cs=1, no RtlWaitOnAddress", NULL, "1", NULL, "1", NULL) &&
        imp_slots(imp_bodies, 0xff),
        "barge_cs enabled without RtlWaitOnAddress");
  wake_single_ok = 0;
  CHECK(!imp_barge_run("imports=1, barge_cs=1, no RtlWakeAddressSingle", NULL, "1", NULL, "1", NULL) &&
        imp_slots(imp_bodies, 0xff),
        "barge_cs enabled without RtlWakeAddressSingle");
  /* missing RtlpUnWaitCriticalSection still allows barge_cs (uses RtlWakeAddressSingle) */
  unwait_ok = 0;
  CHECK(!imp_barge_run("imports=1, barge_cs=1, no RtlpUnWaitCriticalSection", NULL, "1", NULL, "1", NULL) &&
        imp_slots_barge(imp_bodies, imp_barge_cs, 0xff),
        "barge_cs needed RtlpUnWaitCriticalSection");
  /* CS slot outside kernel32/ntdll -> refuse barge_cs, keep standard bodies on remaining slots */
  build_exe();
  xput(0x300 + 8 * 3, 0x1111);
  ini_enabled = NULL; ini_imports = "1"; env_imports = NULL; ini_barge_cs = "1"; env_barge_cs = NULL;
  memset(imp_old, 0, sizeof imp_old);
  printf("--- imports=1, barge_cs=1, EnterCriticalSection outside kernel32/ntdll\n");
  read_config();
  imp_install((uintptr_t)xi);
  xi_want[3] = 0x1111;
  CHECK(imp_slots(imp_bodies, 0xf7) && !imp_old[3],
        "barge_cs installed partial CS bodies when EnterCriticalSection was hooked elsewhere");
  /* VirtualProtect fails on LeaveCriticalSection (3rd call inside install_barge_cs_slots: 1=TryEnter,
   * 2=Enter, 3=Leave): zero barging slots written, falls back cleanly to standard bodies */
  protect_fail_at = 3;
  CHECK(!imp_barge_run("imports=1, barge_cs=1, VirtualProtect fails on Leave", NULL, "1", NULL, "1", NULL) &&
        imp_slots(imp_bodies, 0xff),
        "partial VirtualProtect failure left mismatched barging CS slots");
  protect_ok = 0;
  CHECK(imp_barge_run("imports=1, barge_cs=1, all VirtualProtect fail", NULL, "1", NULL, "1", NULL),
        "wrote an import when VirtualProtect failed");
  ini_barge_cs = env_barge_cs = NULL;
}

/* ---- barging exact-sleeper critical section protocol and multi-threaded stress test (#451, #464) ---- */

typedef struct mock_waiter {
  const volatile void *addr;
  int woken;
  pthread_cond_t cond;
  struct mock_waiter *next;
} mock_waiter_t;

static pthread_mutex_t futex_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t futex_wait_cv = PTHREAD_COND_INITIALIZER;
static mock_waiter_t *futex_head, *futex_tail;
static LONG mock_waits, mock_wakes, mock_wake_calls;

static LONG WINAPI mock_wait_addr(const volatile void *addr, const void *cmp, SIZE_T size,
                                  const LARGE_INTEGER *timeout)
{
  (void)timeout;
  if (size != sizeof(LONG)) return -1;
  pthread_mutex_lock(&futex_mu);
  if (*(const volatile LONG *)addr != *(const LONG *)cmp) {
    pthread_mutex_unlock(&futex_mu);
    return 0;
  }
  mock_waiter_t w;
  w.addr = addr;
  w.woken = 0;
  w.next = NULL;
  pthread_cond_init(&w.cond, NULL);
  if (futex_tail) futex_tail->next = &w;
  else futex_head = &w;
  futex_tail = &w;
  mock_waits++;
  pthread_cond_broadcast(&futex_wait_cv);
  while (!w.woken) pthread_cond_wait(&w.cond, &futex_mu);
  pthread_mutex_unlock(&futex_mu);
  pthread_cond_destroy(&w.cond);
  return 0;
}

static void WINAPI mock_wake_single(const volatile void *addr)
{
  pthread_mutex_lock(&futex_mu);
  mock_wake_calls++;
  mock_waiter_t **pp = &futex_head, *prev = NULL;
  while (*pp) {
    mock_waiter_t *w = *pp;
    if (w->addr == addr) {
      *pp = w->next;
      if (futex_tail == w) futex_tail = prev;
      w->woken = 1;
      mock_wakes++;
      pthread_cond_signal(&w->cond);
      break;
    }
    prev = w;
    pp = &w->next;
  }
  pthread_mutex_unlock(&futex_mu);
}

static int fallback_try_calls, fallback_enter_calls, fallback_leave_calls;
static BOOL WINAPI mock_old_try_enter(CRITICAL_SECTION *cs) { (void)cs; fallback_try_calls++; return 1; }
static void WINAPI mock_old_enter(CRITICAL_SECTION *cs) { (void)cs; fallback_enter_calls++; }
static void WINAPI mock_old_leave(CRITICAL_SECTION *cs) { (void)cs; fallback_leave_calls++; }

/* C mirrors of imports.S's three barging fast paths calling ui_scale.c's real helpers */
static BOOL barge_try_enter(CRITICAL_SECTION *cs, DWORD tid)
{
  if ((*(volatile uintptr_t *)&cs->SpinCount & PROTO_MASK) != BARGE_TAG) return barge_cs_untagged_try_enter(cs, tid);
  if (barge_cs_try_lock(&cs->LockCount)) {
    cs->OwningThread = (HANDLE)(uintptr_t)tid;
    cs->RecursionCount = 1;
    return 1;
  }
  if (cs->OwningThread == (HANDLE)(uintptr_t)tid) {
    cs->RecursionCount++;
    return 1;
  }
  return 0;
}

static int barge_enter_contended(CRITICAL_SECTION *cs, DWORD tid)
{
  if ((*(volatile uintptr_t *)&cs->SpinCount & PROTO_MASK) != BARGE_TAG) { barge_cs_untagged_enter(cs, tid); return 0; }
  if (barge_cs_try_lock(&cs->LockCount)) {
    cs->OwningThread = (HANDLE)(uintptr_t)tid;
    cs->RecursionCount = 1;
    return 0;
  }
  if (cs->OwningThread == (HANDLE)(uintptr_t)tid) {
    cs->RecursionCount++;
    return 0;
  }
  barge_cs_enter_slow(cs, tid);
  return 1;
}

static void barge_enter(CRITICAL_SECTION *cs, DWORD tid)
{
  (void)barge_enter_contended(cs, tid);
}

static void barge_leave(CRITICAL_SECTION *cs)
{
  if ((*(volatile uintptr_t *)&cs->SpinCount & PROTO_MASK) != BARGE_TAG) { barge_cs_untagged_leave(cs); return; }
  LONG r = cs->RecursionCount;
  if (r < 1) { ((void (WINAPI *)(CRITICAL_SECTION *))imp_old[IMP_LEAVE])(cs); return; }
  if (r > 1) { cs->RecursionCount = r - 1; return; }
  cs->RecursionCount = 0;
  cs->OwningThread = NULL;
  if (InterlockedCompareExchange(&cs->LockCount, -1, 0) != 0) barge_cs_leave_slow(cs);
}

static void barge_init_cs(CRITICAL_SECTION *cs)
{
  memset(cs, 0, sizeof *cs);
  cs->LockCount = -1;
}

/* Deterministic yield/wait hooks for spin-resolve, post-wake spin, and unlock-before-wait checks */
static CRITICAL_SECTION *hook_cs;
static int hook_yields, hook_release_at, hook_bad_state;
static void spin_release_yield_hook(void)
{
  hook_yields++;
  if (hook_cs->LockCount != 0 || hook_cs->LockSemaphore != NULL) hook_bad_state = 1;
  if (hook_yields == hook_release_at) barge_leave(hook_cs);
}

static int pw_wait_calls, pw_bad_cmp;
static LONG WINAPI post_wake_wait_addr(const volatile void *addr, const void *cmp, SIZE_T size,
                                       const LARGE_INTEGER *timeout)
{
  (void)addr; (void)size; (void)timeout;
  pw_wait_calls++;
  if (*(const LONG *)cmp != 6 || hook_cs->LockCount != 6 || hook_cs->LockSemaphore != NULL) pw_bad_cmp = 1;
  /* Previous owner leaves (6 -> 3, 1 wake call, clears WAKE), then barger takes 3 -> 4 (WAKE=0)
   * before waiter resumes. */
  barge_leave(hook_cs);
  if (!barge_try_enter(hook_cs, 0x2012) || hook_cs->LockCount != 4) pw_bad_cmp = 1;
  hook_yields = 0;
  hook_release_at = 10;
  hook_bad_state = 0;
  yield_hook = spin_release_yield_hook;
  return 0;
}

static int race_wait_calls, race_bad_cmp;
static LONG WINAPI unlock_race_wait_addr(const volatile void *addr, const void *cmp, SIZE_T size,
                                         const LARGE_INTEGER *timeout)
{
  race_wait_calls++;
  if (*(const LONG *)cmp != 6 || hook_cs->LockCount != 6 || hook_cs->LockSemaphore != NULL) race_bad_cmp = 1;
  /* Owner releases between sleeper registration (0 -> 6) and RtlWaitOnAddress comparing *lock == 6 */
  barge_leave(hook_cs);
  return mock_wait_addr(addr, cmp, size, timeout);
}

static CRITICAL_SECTION ms_cs;
static void *multi_sleeper_thread(void *arg)
{
  DWORD tid = (DWORD)(uintptr_t)arg;
  barge_enter(&ms_cs, tid);
  barge_leave(&ms_cs);
  return NULL;
}

/* Deterministic test hooks for the pending-wake mismatch interleaving:
 * W1 parked (6), W2 registers (6 -> 10), owner A releases (10 -> 7) and pauses before calling
 * imp_wake_single, barger B takes (7 -> 8). W2 skips RtlWaitOnAddress and must unregister 8 -> 4
 * without re-arming WAKE, so barger B releases 4 -> 3 with 0 wake calls before owner A wakes W1. */
static CRITICAL_SECTION pw_race_cs;
static int pw_race_deferred, pw_race_barger_wakes, pw_race_bad;
static void *pw_race_sleeper_thread(void *arg)
{
  barge_enter(&pw_race_cs, (DWORD)(uintptr_t)arg);
  barge_leave(&pw_race_cs);
  return NULL;
}
static void WINAPI defer_wake_single(const volatile void *addr)
{
  (void)addr;
  pw_race_deferred++;
}
static void pw_race_yield_hook(void)
{
  hook_yields++;
  if (hook_yields == 1) {
    /* W2 just unregistered 8 -> 4 (WAKE must stay 0, NOT 6) */
    if (pw_race_cs.LockCount != 4 || pw_race_cs.LockSemaphore != NULL) pw_race_bad = 1;
    int before = mock_wake_calls;
    imp_wake_single = mock_wake_single;
    barge_leave(&pw_race_cs);  /* barger B releases 4 -> 3: WAKE==0, so 0 wake calls */
    pw_race_barger_wakes = mock_wake_calls - before;
    if (pw_race_cs.LockCount != 3 || pw_race_barger_wakes != 0) pw_race_bad = 1;
    yield_hook = NULL;
  }
}
static void pw_race_cas_hook(volatile LONG *p, LONG v, LONG cmp)
{
  if (p == &pw_race_cs.LockCount && cmp == 6 && v == 10) {
    cas_hook = NULL;
    /* Owner A releases 10 -> 7 and pauses before calling mock_wake_single */
    imp_wake_single = defer_wake_single;
    barge_leave(&pw_race_cs);
    if (pw_race_cs.LockCount != 7 || pw_race_deferred != 1) pw_race_bad = 1;
    /* Barger B takes 7 -> 8 (LOCKED=1, WAKE=0, 2 sleepers) */
    if (!barge_try_enter(&pw_race_cs, 0x2012) || pw_race_cs.LockCount != 8) pw_race_bad = 1;
    hook_yields = 0;
    yield_hook = pw_race_yield_hook;
  }
}

/* Variant 2: W2 passes the pre-wait check at 10, enters RtlWaitOnAddress, then owner A releases
 * 10 -> 7 (pausing before wake) and barger B takes 7 -> 8 before Wine's comparison. Wine returns
 * on mismatch (waited=1). W2 must still unregister 8 -> 4 (WAKE=0) and carry need_wake, so barger B
 * releases 4 -> 3 with 0 wake calls while owner A's wake wakes W1. */
static pthread_t pw_inwait_w1;
static int pw_inwait_calls;
static void pw_inwait_yield_hook(void)
{
  hook_yields++;
  if (hook_yields == 1) {
    if (pw_race_cs.LockCount != 4 || pw_race_cs.LockSemaphore != NULL) pw_race_bad = 1;
    int before = mock_wake_calls;
    imp_wake_single = mock_wake_single;
    barge_leave(&pw_race_cs);  /* barger B releases 4 -> 3: WAKE==0, so 0 wake calls */
    pw_race_barger_wakes = mock_wake_calls - before;
    if (pw_race_cs.LockCount != 3 || pw_race_barger_wakes != 0) pw_race_bad = 1;
    /* Owner A's pending wake wakes W1, which drains 3 -> 0 -> -1 before W2 acquires -1 -> 0 */
    mock_wake_single(&pw_race_cs.LockCount);
    pthread_join(pw_inwait_w1, NULL);
    if (pw_race_cs.LockCount != -1) pw_race_bad = 1;
    yield_hook = NULL;
  }
}
static LONG WINAPI pw_inwait_wait_addr(const volatile void *addr, const void *cmp, SIZE_T size,
                                       const LARGE_INTEGER *timeout)
{
  if (addr == &pw_race_cs.LockCount && *(const LONG *)cmp == 10 && pw_inwait_calls == 0) {
    pw_inwait_calls++;
    imp_wake_single = defer_wake_single;
    barge_leave(&pw_race_cs);  /* owner A releases 10 -> 7, pauses before wake */
    if (pw_race_cs.LockCount != 7 || pw_race_deferred != 1) pw_race_bad = 1;
    if (!barge_try_enter(&pw_race_cs, 0x2012) || pw_race_cs.LockCount != 8) pw_race_bad = 1;
    hook_yields = 0;
    yield_hook = pw_inwait_yield_hook;
    /* Wine compares *lock (8) != *cmp (10) and returns without parking */
    return mock_wait_addr(addr, cmp, size, timeout);
  }
  return mock_wait_addr(addr, cmp, size, timeout);
}

/* Helper thread for TryEnterCriticalSection held-by-another-thread check */
static CRITICAL_SECTION try_other_cs;
static pthread_mutex_t try_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t try_cv = PTHREAD_COND_INITIALIZER;
static int try_held, try_release;
static void *try_other_thread(void *arg)
{
  (void)arg;
  barge_enter(&try_other_cs, 0x2001);
  pthread_mutex_lock(&try_mu);
  try_held = 1;
  pthread_cond_signal(&try_cv);
  while (!try_release) pthread_cond_wait(&try_cv, &try_mu);
  pthread_mutex_unlock(&try_mu);
  barge_leave(&try_other_cs);
  return NULL;
}

#define BARGE_WORKERS 17
#define BARGE_THREADS (BARGE_WORKERS + 1)
#define BARGE_ROUNDS  5000
#define SPIN_TSC      23040  /* 15 us of the 1.536 GHz TSC the mocks have */

static CRITICAL_SECTION stress_cs;
static volatile DWORD stress_holder;
static volatile LONG stress_ready, stress_slept;
static LONG64 stress_shared, stress_counted[BARGE_THREADS], stress_contended[BARGE_THREADS];
static volatile LONG stress_errors;

static void barge_stress_run(int idx)
{
  DWORD tid = idx == 0 ? imp_main_tid : (DWORD)(0x3000 + idx);
  InterlockedIncrement(&stress_ready);
  while (__atomic_load_n(&stress_ready, __ATOMIC_ACQUIRE) < BARGE_THREADS) YieldProcessor();
  /* (the workers go on until the main thread has held the section with two of them asleep) */
  for (int r = 0; r < BARGE_ROUNDS || (idx && !__atomic_load_n(&stress_slept, __ATOMIC_ACQUIRE)); r++) {
    if (r & 1) {
      if (!barge_try_enter(&stress_cs, tid)) barge_enter(&stress_cs, tid);
    } else {
      barge_enter(&stress_cs, tid);
    }
    LONG lc = *(volatile LONG *)&stress_cs.LockCount;
    if (stress_cs.OwningThread != (HANDLE)(uintptr_t)tid || stress_cs.RecursionCount != 1 ||
        lc < 0 || (lc & 1) != 0 || lc == 2 || lc > 4 * BARGE_WORKERS + 2 || stress_cs.LockSemaphore != NULL)
      InterlockedIncrement(&stress_errors);
    if (__atomic_load_n(&stress_holder, __ATOMIC_RELAXED) != 0)
      InterlockedIncrement(&stress_errors);
    __atomic_store_n(&stress_holder, tid, __ATOMIC_RELAXED);
    if (lc >= 4) stress_contended[idx]++;
    stress_shared++;
    stress_counted[idx]++;
    if (!(r & 15)) {
      if (!barge_try_enter(&stress_cs, tid)) InterlockedIncrement(&stress_errors);
      barge_enter(&stress_cs, tid);
      barge_enter(&stress_cs, tid);
      LONG lc2 = *(volatile LONG *)&stress_cs.LockCount;
      if (stress_cs.RecursionCount != 4 || lc2 < 0 || (lc2 & 1) != 0 || lc2 == 2 || lc2 > 4 * BARGE_WORKERS + 2)
        InterlockedIncrement(&stress_errors);
      stress_shared += 3;
      stress_counted[idx] += 3;
      if (idx == 0 && r == 0) {
        pthread_mutex_lock(&futex_mu);
        while (mock_waits < 2) pthread_cond_wait(&futex_wait_cv, &futex_mu);
        pthread_mutex_unlock(&futex_mu);
        __atomic_store_n(&stress_slept, 1, __ATOMIC_RELEASE);
      }
      barge_leave(&stress_cs);
      barge_leave(&stress_cs);
      barge_leave(&stress_cs);
    }
    if (__atomic_load_n(&stress_holder, __ATOMIC_RELAXED) != tid)
      InterlockedIncrement(&stress_errors);
    __atomic_store_n(&stress_holder, 0, __ATOMIC_RELAXED);
    barge_leave(&stress_cs);
  }
}

static void *barge_worker_thread(void *arg)
{
  barge_stress_run((int)(intptr_t)arg);
  return NULL;
}

/* With the game thread's spin counted in turns (spin_tsc 0), or timed (its TSC ticks) */
static void test_barge_cs(uint64_t spin_tsc)
{
  printf("--- barging exact-sleeper critical section, the game thread's spin %s\n", spin_tsc ? "timed" : "counted");
  ps_per_turn = 0;
  yield_hook = NULL;
  prio_hook = NULL;
  prio_calls = 0;
  barge_tid_reset(0x640);
  barge_spin_tsc = spin_tsc;
  imp_wait_addr = mock_wait_addr;
  imp_wake_single = mock_wake_single;
  imp_old[IMP_CS_FIRST] = (uintptr_t)mock_old_try_enter;
  imp_old[IMP_ENTER] = (uintptr_t)mock_old_enter;
  imp_old[IMP_LEAVE] = (uintptr_t)mock_old_leave;
  mock_waits = mock_wakes = mock_wake_calls = 0;
  fallback_try_calls = fallback_enter_calls = fallback_leave_calls = 0;

  /* 1. Pre-initialized LockCount == -1, SpinCount preservation, and uncontended enter/leave */
  CRITICAL_SECTION cs;
  barge_init_cs(&cs);
  cs.SpinCount = 4000;
  CHECK(cs.LockCount == -1 && cs.RecursionCount == 0 && cs.OwningThread == NULL && cs.LockSemaphore == NULL,
        "pre-initialized state");
  barge_enter(&cs, imp_main_tid);
  CHECK(cs.LockCount == 0 && cs.RecursionCount == 1 && cs.OwningThread == (HANDLE)(uintptr_t)imp_main_tid &&
        cs.LockSemaphore == NULL && (cs.SpinCount & PROTO_MASK) == BARGE_TAG && (cs.SpinCount & 0xffffffffu) == 4000,
        "uncontended enter state or SpinCount tag");
  barge_leave(&cs);
  CHECK(cs.LockCount == -1 && cs.RecursionCount == 0 && cs.OwningThread == NULL && cs.LockSemaphore == NULL &&
        mock_wake_calls == 0, "uncontended leave state or spurious wake");

  /* 2. Nested recursion depth 1..8 (Enter and TryEnter) */
  for (int d = 1; d <= 8; d++) {
    if (d & 1) barge_enter(&cs, imp_main_tid);
    else CHECK(barge_try_enter(&cs, imp_main_tid), "recursive TryEnter failed at depth %d", d);
    CHECK(cs.RecursionCount == d && cs.LockCount == 0 && cs.OwningThread == (HANDLE)(uintptr_t)imp_main_tid &&
          cs.LockSemaphore == NULL, "depth %d: LockCount=%d RecursionCount=%d", d, cs.LockCount, cs.RecursionCount);
  }
  for (int d = 8; d >= 2; d--) {
    barge_leave(&cs);
    CHECK(cs.RecursionCount == d - 1 && cs.LockCount == 0 && cs.OwningThread == (HANDLE)(uintptr_t)imp_main_tid,
          "unwind %d: LockCount=%d RecursionCount=%d", d, cs.LockCount, cs.RecursionCount);
  }
  barge_leave(&cs);
  CHECK(cs.LockCount == -1 && cs.RecursionCount == 0 && cs.OwningThread == NULL && mock_wake_calls == 0,
        "final leave after depth 8");

  /* 3. TryEnterCriticalSection: free, recursive, held by another thread */
  CHECK(barge_try_enter(&cs, imp_main_tid) && cs.LockCount == 0 && cs.RecursionCount == 1, "TryEnter free");
  CHECK(barge_try_enter(&cs, imp_main_tid) && cs.LockCount == 0 && cs.RecursionCount == 2, "TryEnter recursive");
  barge_leave(&cs);
  barge_leave(&cs);
  CHECK(cs.LockCount == -1 && mock_wake_calls == 0, "free after TryEnter leave");

  barge_init_cs(&try_other_cs);
  try_held = try_release = 0;
  pthread_t th;
  CHECK(pthread_create(&th, NULL, try_other_thread, NULL) == 0, "create try_other_thread");
  pthread_mutex_lock(&try_mu);
  while (!try_held) pthread_cond_wait(&try_cv, &try_mu);
  pthread_mutex_unlock(&try_mu);
  CHECK(!barge_try_enter(&try_other_cs, imp_main_tid), "TryEnter succeeded on lock held by another thread");
  CHECK(try_other_cs.LockCount == 0 && try_other_cs.RecursionCount == 1 &&
        try_other_cs.OwningThread == (HANDLE)(uintptr_t)0x2001, "TryEnter modified held lock");
  pthread_mutex_lock(&try_mu);
  try_release = 1;
  pthread_cond_signal(&try_cv);
  pthread_mutex_unlock(&try_mu);
  pthread_join(th, NULL);
  CHECK(try_other_cs.LockCount == -1 && barge_try_enter(&try_other_cs, imp_main_tid), "TryEnter after other released");
  barge_leave(&try_other_cs);
  CHECK(mock_wake_calls == 0 && try_other_cs.LockSemaphore == NULL, "spurious wake on uncontended TryEnter");

  /* 4. Safety fallbacks: RecursionCount <= 0 and untagged Wine sections (1-waiter, 2-waiter, many) */
  barge_init_cs(&cs);
  barge_enter(&cs, imp_main_tid);
  barge_leave(&cs);
  barge_leave(&cs);  /* tagged CS, RecursionCount == 0 -> imp_old[Leave] */
  CHECK(fallback_leave_calls == 1 && cs.LockCount == -1, "RecursionCount <= 0 did not fall back to imp_old[Leave]");

  /* Untagged Wine section with 1 Wine waiter (LockCount == 1, LockSemaphore == 0): permanently
   * marked WINE_TAG on first hooked call; even after legacy owner releases to LockCount == -1,
   * a delayed or subsequent Enter/TryEnter stays on Wine and never switches to barging. */
  CRITICAL_SECTION w1;
  barge_init_cs(&w1);
  w1.LockCount = 1;
  w1.RecursionCount = 1;
  w1.OwningThread = (HANDLE)(uintptr_t)imp_main_tid;
  CHECK(barge_try_enter(&w1, imp_main_tid) && fallback_try_calls == 1 && (w1.SpinCount & PROTO_MASK) == WINE_TAG,
        "TryEnter on 1-waiter Wine section did not permanently mark WINE_TAG");
  barge_enter(&w1, imp_main_tid);
  CHECK(fallback_enter_calls == 1 && w1.LockCount == 1 && (w1.SpinCount & PROTO_MASK) == WINE_TAG,
        "Enter on 1-waiter Wine section did not stay on Wine");
  barge_leave(&w1);
  CHECK(fallback_leave_calls == 2 && mock_wake_calls == 0 && w1.LockCount == 1 && (w1.SpinCount & PROTO_MASK) == WINE_TAG,
        "Leave on 1-waiter Wine section woke LockCount instead of delegating to Wine");
  /* Simulate legacy owner releasing to -1 while a delayed Wine Enter is still in flight */
  w1.LockCount = -1;
  w1.RecursionCount = 0;
  w1.OwningThread = NULL;
  barge_enter(&w1, 0x7777);
  CHECK(fallback_enter_calls == 2 && (w1.SpinCount & PROTO_MASK) == WINE_TAG && w1.LockCount == -1,
        "WINE_TAG section switched to barging after draining to -1");

  /* CLAIM_TAG in flight: TryEnter returns FALSE immediately without blocking or mutating state */
  CRITICAL_SECTION cl;
  barge_init_cs(&cl);
  cl.SpinCount = CLAIM_TAG;
  cl.LockCount = 0;
  CHECK(!barge_try_enter(&cl, imp_main_tid) && cl.LockCount == 0 && (cl.SpinCount & PROTO_MASK) == CLAIM_TAG,
        "TryEnter did not return FALSE promptly during CLAIM_TAG");

  /* 100 distinct untagged Wine sections (first hooked call is Leave -> marks WINE_TAG permanently) */
  CRITICAL_SECTION many[100];
  for (int i = 0; i < 100; i++) {
    barge_init_cs(&many[i]);
    many[i].LockCount = 2;
    many[i].RecursionCount = 1;
    many[i].OwningThread = (HANDLE)(uintptr_t)imp_main_tid;
    barge_leave(&many[i]);
    CHECK((many[i].SpinCount & PROTO_MASK) == WINE_TAG, "Leave on undecided Wine section %d did not set WINE_TAG", i);
    many[i].LockCount = 1;
    many[i].LockSemaphore = NULL;
    barge_leave(&many[i]);
  }
  CHECK(fallback_leave_calls == 202 && mock_wake_calls == 0,
        "100 legacy Wine sections leaked into barging wakes (%d leaves, %d wake calls)",
        fallback_leave_calls, mock_wake_calls);

  /* 5. Zero spurious RtlWakeAddressSingle calls when contention is resolved by spinning (0 sleepers):
   * test both worker spin (release at turn 500 > old 128 bound) and main spin (release at turn 100). */
  CRITICAL_SECTION spin_cs;
  barge_init_cs(&spin_cs);
  mock_waits = mock_wakes = mock_wake_calls = 0;
  barge_enter(&spin_cs, 0x2010);
  hook_cs = &spin_cs;
  hook_yields = 0;
  hook_release_at = 500;
  hook_bad_state = 0;
  yield_hook = spin_release_yield_hook;
  barge_enter(&spin_cs, 0x2011);  /* worker spins 500 turns, acquires -1 -> 0 */
  yield_hook = NULL;
  CHECK(!hook_bad_state && hook_yields == 500 && spin_cs.LockCount == 0 && spin_cs.LockSemaphore == NULL &&
        spin_cs.OwningThread == (HANDLE)(uintptr_t)0x2011 && mock_waits == 0 && mock_wake_calls == 0,
        "worker spin acquire failed or triggered wake (yields=%d lc=%d waits=%d wake_calls=%d bad=%d)",
        hook_yields, spin_cs.LockCount, mock_waits, mock_wake_calls, hook_bad_state);
  barge_leave(&spin_cs);
  CHECK(spin_cs.LockCount == -1 && spin_cs.LockSemaphore == NULL && mock_wake_calls == 0,
        "leave after worker spin acquire triggered spurious wake (%d calls, lc=%d)", mock_wake_calls, spin_cs.LockCount);

  barge_enter(&spin_cs, 0x2010);
  hook_yields = 0;
  hook_release_at = 100;
  hook_bad_state = 0;
  yield_hook = spin_release_yield_hook;
  barge_enter(&spin_cs, imp_main_tid);  /* main thread spins 100 turns, acquires -1 -> 0 */
  yield_hook = NULL;
  CHECK(!hook_bad_state && hook_yields == 100 && spin_cs.LockCount == 0 && spin_cs.LockSemaphore == NULL &&
        mock_waits == 0 && mock_wake_calls == 0,
        "main spin acquire failed or triggered wake (yields=%d lc=%d waits=%d wake_calls=%d)",
        hook_yields, spin_cs.LockCount, mock_waits, mock_wake_calls);
  barge_leave(&spin_cs);
  CHECK(spin_cs.LockCount == -1 && spin_cs.LockSemaphore == NULL && mock_wake_calls == 0,
        "leave after main spin acquire triggered spurious wake (%d calls)", mock_wake_calls);

  /* 6. Post-wake barging spin: after RtlWaitOnAddress returns into a barged lock, the woken worker
   * unregisters (2 -> 0) and spins to catch the barger's release without a second sleep or extra wake. */
  CRITICAL_SECTION pw_cs;
  barge_init_cs(&pw_cs);
  mock_waits = mock_wakes = mock_wake_calls = 0;
  pw_wait_calls = pw_bad_cmp = 0;
  barge_enter(&pw_cs, 0x2010);
  hook_cs = &pw_cs;
  imp_wait_addr = post_wake_wait_addr;
  barge_enter(&pw_cs, 0x2011);
  yield_hook = NULL;
  imp_wait_addr = mock_wait_addr;
  CHECK(pw_wait_calls == 1 && !pw_bad_cmp && !hook_bad_state && hook_yields == 10 &&
        pw_cs.LockCount == 0 && pw_cs.LockSemaphore == NULL && pw_cs.OwningThread == (HANDLE)(uintptr_t)0x2011 &&
        mock_wake_calls == 1,
        "post-wake spin check failed (waits=%d bad_cmp=%d bad_state=%d yields=%d lc=%d wake_calls=%d)",
        pw_wait_calls, pw_bad_cmp, hook_bad_state, hook_yields, pw_cs.LockCount, mock_wake_calls);
  barge_leave(&pw_cs);
  CHECK(pw_cs.LockCount == -1 && pw_cs.LockSemaphore == NULL && mock_wake_calls == 1,
        "post-wake spin final leave had spurious wake (lc=%d wake_calls=%d)", pw_cs.LockCount, mock_wake_calls);

  /* 7. Unlock-between-register-and-wait race (zero lost wakeup) & TryEnter on unlocked-with-sleepers */
  CRITICAL_SECTION race_cs;
  barge_init_cs(&race_cs);
  mock_waits = mock_wakes = mock_wake_calls = 0;
  race_wait_calls = race_bad_cmp = 0;
  barge_enter(&race_cs, 0x2010);
  hook_cs = &race_cs;
  imp_wait_addr = unlock_race_wait_addr;
  barge_enter(&race_cs, 0x2011);
  imp_wait_addr = mock_wait_addr;
  CHECK(race_wait_calls == 1 && !race_bad_cmp && mock_waits == 0 && mock_wake_calls == 1 &&
        race_cs.LockCount == 0 && race_cs.LockSemaphore == NULL && race_cs.OwningThread == (HANDLE)(uintptr_t)0x2011,
        "unlock-before-wait race failed (calls=%d bad=%d waits=%d wake_calls=%d lc=%d)",
        race_wait_calls, race_bad_cmp, mock_waits, mock_wake_calls, race_cs.LockCount);
  barge_leave(&race_cs);
  CHECK(race_cs.LockCount == -1 && race_cs.LockSemaphore == NULL && mock_wake_calls == 1,
        "unlock-before-wait final leave bad (lc=%d wake_calls=%d)", race_cs.LockCount, mock_wake_calls);

  /* TryEnter on unlocked-with-sleepers (LockCount == 3 -> 4, wake=0, 1 sleeper) preserves sleeper
   * count and does NOT trigger a redundant wake call while wake=0. */
  race_cs.LockCount = 3;
  mock_wake_calls = 0;
  CHECK(barge_try_enter(&race_cs, imp_main_tid) && race_cs.LockCount == 4 && race_cs.RecursionCount == 1,
        "TryEnter on LockCount==3 did not transition 3 -> 4 (lc=%d)", race_cs.LockCount);
  barge_leave(&race_cs);
  CHECK(race_cs.LockCount == 3 && mock_wake_calls == 0,
        "Leave after TryEnter on LockCount==3 (wake=0) did not transition 4 -> 3 with 0 wakes (lc=%d wakes=%d)",
        race_cs.LockCount, mock_wake_calls);
  race_cs.LockCount = -1;

  /* 8. Two concurrent parked sleepers: LockCount climbs 0 -> 6 -> 10, exactly 2 wakes on release,
   * returns to LockCount == -1 with LockSemaphore == NULL. */
  barge_init_cs(&ms_cs);
  mock_waits = mock_wakes = mock_wake_calls = 0;
  barge_enter(&ms_cs, imp_main_tid);
  pthread_t s1, s2;
  CHECK(pthread_create(&s1, NULL, multi_sleeper_thread, (void *)(uintptr_t)0x2101) == 0, "create sleeper 1");
  pthread_mutex_lock(&futex_mu);
  while (mock_waits < 1) pthread_cond_wait(&futex_wait_cv, &futex_mu);
  pthread_mutex_unlock(&futex_mu);
  CHECK(ms_cs.LockCount == 6 && ms_cs.LockSemaphore == NULL && mock_wake_calls == 0,
        "1 sleeper state bad (lc=%d wake_calls=%d)", ms_cs.LockCount, mock_wake_calls);
  CHECK(pthread_create(&s2, NULL, multi_sleeper_thread, (void *)(uintptr_t)0x2102) == 0, "create sleeper 2");
  pthread_mutex_lock(&futex_mu);
  while (mock_waits < 2) pthread_cond_wait(&futex_wait_cv, &futex_mu);
  pthread_mutex_unlock(&futex_mu);
  CHECK(ms_cs.LockCount == 10 && ms_cs.LockSemaphore == NULL && mock_wake_calls == 0,
        "2 sleepers state bad (lc=%d wake_calls=%d)", ms_cs.LockCount, mock_wake_calls);
  barge_leave(&ms_cs);
  pthread_join(s1, NULL);
  pthread_join(s2, NULL);
  CHECK(ms_cs.LockCount == -1 && ms_cs.RecursionCount == 0 && ms_cs.OwningThread == NULL &&
        ms_cs.LockSemaphore == NULL && mock_waits == 2 && mock_wakes == 2 && mock_wake_calls == 2,
        "2 sleepers drain bad (lc=%d waits=%d wakes=%d wake_calls=%d)",
        ms_cs.LockCount, mock_waits, mock_wakes, mock_wake_calls);

  /* 8b. Pending-wake mismatch interleaving: W1 parked (6), W2 registers (6 -> 10), owner A
   * releases (10 -> 7) and pauses before calling RtlWakeAddressSingle, barger B takes (7 -> 8).
   * W2 skips RtlWaitOnAddress (waited=0) and unregisters 8 -> 4 without re-arming WAKE, so
   * barger B leaves 4 -> 3 with 0 wake calls; then owner A's pending wake wakes W1 (1 wake total). */
  barge_init_cs(&pw_race_cs);
  mock_waits = mock_wakes = mock_wake_calls = 0;
  pw_race_deferred = pw_race_barger_wakes = pw_race_bad = 0;
  barge_enter(&pw_race_cs, imp_main_tid);
  pthread_t pwr_w1;
  CHECK(pthread_create(&pwr_w1, NULL, pw_race_sleeper_thread, (void *)(uintptr_t)0x2201) == 0,
        "create pending-wake sleeper");
  pthread_mutex_lock(&futex_mu);
  while (mock_waits < 1) pthread_cond_wait(&futex_wait_cv, &futex_mu);
  pthread_mutex_unlock(&futex_mu);
  CHECK(pw_race_cs.LockCount == 6 && mock_wake_calls == 0, "pending-wake W1 not parked at 6");
  cas_hook = pw_race_cas_hook;
  barge_enter(&pw_race_cs, 0x2202);  /* W2 hits mismatch (8 != 10), skips wait, unregisters 8 -> 4 */
  cas_hook = NULL;
  yield_hook = NULL;
  imp_wake_single = mock_wake_single;
  CHECK(pw_race_cs.LockCount == 4 && mock_wake_calls == 0,
        "W2 acquire after barger leave bad (lc=%d wake_calls=%d)", pw_race_cs.LockCount, mock_wake_calls);
  barge_leave(&pw_race_cs);  /* W2 leaves 4 -> 3: WAKE still 0 -> 0 wake calls */
  CHECK(pw_race_cs.LockCount == 3 && mock_wake_calls == 0,
        "W2 leave before owner wake bad (lc=%d wake_calls=%d)", pw_race_cs.LockCount, mock_wake_calls);
  /* Now owner A's pending RtlWakeAddressSingle runs and wakes W1 (the 1 and only wake call) */
  mock_wake_single(&pw_race_cs.LockCount);
  pthread_join(pwr_w1, NULL);
  CHECK(!pw_race_bad && pw_race_deferred == 1 && pw_race_barger_wakes == 0 &&
        mock_waits == 1 && mock_wakes == 1 && mock_wake_calls == 1 &&
        pw_race_cs.LockCount == -1 && pw_race_cs.RecursionCount == 0 &&
        pw_race_cs.OwningThread == NULL && pw_race_cs.LockSemaphore == NULL,
        "pending-wake interleaving failed (bad=%d def=%d bwakes=%d waits=%d wakes=%d wake_calls=%d lc=%d)",
        pw_race_bad, pw_race_deferred, pw_race_barger_wakes, mock_waits, mock_wakes, mock_wake_calls,
        pw_race_cs.LockCount);

  /* 8c. Same interleaving inside Wine's RtlWaitOnAddress comparison (waited=1 mismatch): W2 still
   * unregisters 8 -> 4 without re-arming WAKE, barger B leaves 4 -> 3 with 0 wake calls, owner A's
   * wake drains W1 (1 wake total), and W2 acquires -1 -> 0 and leaves 0 -> -1 with 0 extra wakes. */
  barge_init_cs(&pw_race_cs);
  mock_waits = mock_wakes = mock_wake_calls = 0;
  pw_race_deferred = pw_race_barger_wakes = pw_race_bad = pw_inwait_calls = 0;
  barge_enter(&pw_race_cs, imp_main_tid);
  CHECK(pthread_create(&pw_inwait_w1, NULL, pw_race_sleeper_thread, (void *)(uintptr_t)0x2203) == 0,
        "create in-wait pending-wake sleeper");
  pthread_mutex_lock(&futex_mu);
  while (mock_waits < 1) pthread_cond_wait(&futex_wait_cv, &futex_mu);
  pthread_mutex_unlock(&futex_mu);
  CHECK(pw_race_cs.LockCount == 6 && mock_wake_calls == 0, "in-wait W1 not parked at 6");
  imp_wait_addr = pw_inwait_wait_addr;
  barge_enter(&pw_race_cs, 0x2204);
  imp_wait_addr = mock_wait_addr;
  imp_wake_single = mock_wake_single;
  yield_hook = NULL;
  CHECK(pw_race_cs.LockCount == 0 && mock_wake_calls == 1,
        "in-wait W2 acquire bad (lc=%d wake_calls=%d)", pw_race_cs.LockCount, mock_wake_calls);
  barge_leave(&pw_race_cs);
  CHECK(!pw_race_bad && pw_inwait_calls == 1 && pw_race_deferred == 1 && pw_race_barger_wakes == 0 &&
        mock_waits == 1 && mock_wakes == 1 && mock_wake_calls == 1 &&
        pw_race_cs.LockCount == -1 && pw_race_cs.RecursionCount == 0 &&
        pw_race_cs.OwningThread == NULL && pw_race_cs.LockSemaphore == NULL,
        "in-wait pending-wake interleaving failed (bad=%d calls=%d def=%d bwakes=%d waits=%d wakes=%d wake_calls=%d lc=%d)",
        pw_race_bad, pw_inwait_calls, pw_race_deferred, pw_race_barger_wakes, mock_waits, mock_wakes, mock_wake_calls,
        pw_race_cs.LockCount);

  /* 9. Multi-threaded stress test: 17 workers + 1 main thread hammering one freshly initialized
   * untagged shared CS from LockCount == -1 (exercises concurrent claim + barging spin + futex). */
  barge_init_cs(&stress_cs);
  stress_holder = 0;
  stress_ready = stress_slept = 0;
  stress_shared = 0;
  stress_errors = 0;
  memset(stress_counted, 0, sizeof stress_counted);
  memset(stress_contended, 0, sizeof stress_contended);
  mock_waits = mock_wakes = mock_wake_calls = 0;
  qpc_realtime = spin_tsc != 0;  /* the host's clock */

  pthread_t workers[BARGE_WORKERS];
  for (int i = 0; i < BARGE_WORKERS; i++)
    CHECK(pthread_create(&workers[i], NULL, barge_worker_thread, (void *)(intptr_t)(i + 1)) == 0,
          "create barge worker %d", i);
  barge_stress_run(0);
  for (int i = 0; i < BARGE_WORKERS; i++) pthread_join(workers[i], NULL);
  qpc_realtime = 0;

  LONG64 want = 0, contended = 0;
  for (int i = 0; i < BARGE_THREADS; i++) { want += stress_counted[i]; contended += stress_contended[i]; }
  printf("barge stress: %d threads, %lld ops, %lld sleeper-observed entries, %d waits, %d wakes (%d wake calls)\n",
         BARGE_THREADS, (long long)stress_shared, (long long)contended, mock_waits, mock_wakes, mock_wake_calls);
  CHECK(stress_errors == 0, "barge stress had %d owner/recursion/mutex errors", stress_errors);
  CHECK(stress_shared == want, "barge stress counter %lld != expected %lld", (long long)stress_shared, (long long)want);
  CHECK(stress_cs.LockCount == -1 && stress_cs.RecursionCount == 0 && stress_cs.OwningThread == NULL &&
        stress_cs.LockSemaphore == NULL,
        "barge stress CS not free at end: LockCount=%d RecursionCount=%d Owner=%p Sem=%p",
        stress_cs.LockCount, stress_cs.RecursionCount, stress_cs.OwningThread, stress_cs.LockSemaphore);
  CHECK(contended > 0 && mock_wakes > 0, "barge stress saw no contention or wakes (%lld contended, %d wakes)",
        (long long)contended, mock_wakes);
}

/* ---- GW2-shaped game-thread identification for barge_cs (#469) ---- */
static CRITICAL_SECTION sm_cs;
static int sm_phase, sm_init_spins, sm_wake_spins, sm_bad;
static void sm_yield_hook(void) { hook_yields++; }
static LONG WINAPI sm_wait_addr(const volatile void *addr, const void *cmp, SIZE_T size,
                                const LARGE_INTEGER *timeout)
{
  (void)addr; (void)cmp; (void)size; (void)timeout;
  if (sm_phase == 0) {
    sm_init_spins = hook_yields;
    sm_phase = 1;
    barge_leave(&sm_cs);
    if (!barge_try_enter(&sm_cs, 0x9998)) sm_bad = 1;
    hook_yields = 0;
    return 0;
  }
  sm_wake_spins = hook_yields;
  sm_phase = 2;
  barge_leave(&sm_cs);
  return 0;
}

static void measure_barge_spins(DWORD tid, int *init_out, int *wake_out)
{
  barge_init_cs(&sm_cs);
  barge_enter(&sm_cs, 0x9999);
  sm_phase = 0;
  sm_init_spins = sm_wake_spins = -1;
  sm_bad = 0;
  hook_yields = 0;
  yield_hook = sm_yield_hook;
  imp_wait_addr = sm_wait_addr;
  barge_enter(&sm_cs, tid);
  yield_hook = NULL;
  imp_wait_addr = mock_wait_addr;
  barge_leave(&sm_cs);
  CHECK(!sm_bad && sm_phase == 2 && sm_cs.LockCount == -1,
        "measure_barge_spins(0x%x) failed (bad=%d phase=%d lc=%d)", (unsigned)tid, sm_bad, sm_phase, sm_cs.LockCount);
  *init_out = sm_init_spins;
  *wake_out = sm_wake_spins;
}

/* Drives n deterministic contended slow-path enters for tid with minimal spin (releases on turn 1). */
static void drive_contended_enters(DWORD tid, int n)
{
  CRITICAL_SECTION cs;
  barge_init_cs(&cs);
  hook_cs = &cs;
  hook_release_at = 1;
  for (int i = 0; i < n; i++) {
    barge_enter(&cs, 0x9997);
    hook_yields = 0;
    hook_bad_state = 0;
    yield_hook = spin_release_yield_hook;
    barge_enter(&cs, tid);
    yield_hook = NULL;
    barge_leave(&cs);
  }
  hook_cs = NULL;
}

static int count_substr(const char *hay, const char *needle)
{
  size_t nlen = strlen(needle);
  if (!nlen) return 0;
  int count = 0;
  const char *p = hay;
  while ((p = strstr(p, needle)) != NULL) {
    count++;
    p += nlen;
  }
  return count;
}

static DWORD gw2_dyn_tid;
static int gw2_dyn_prio;
static int gw2_prio_hook(DWORD tid)
{
  if (tid == gw2_dyn_tid) return gw2_dyn_prio;
  if (tid == 0x644 || tid == 0x0a74 || tid == 0x0a7c) return THREAD_PRIORITY_HIGHEST;
  if (tid >= 0x5e8 && tid <= 0x628 && ((tid - 0x5e8) & 3) == 0) return THREAD_PRIORITY_ABOVE_NORMAL;
  if (tid == 0x700) return THREAD_PRIORITY_BELOW_NORMAL;
  if (tid == 0x704) return THREAD_PRIORITY_ERROR_RETURN;
  return THREAD_PRIORITY_NORMAL;
}

#define GW2_MT_THREADS     (BARGE_WORKERS + 3)  /* 17 ABOVE_NORMAL workers + 1 NORMAL helper + 1 light HIGHEST helper + 1 HIGHEST game */
#define GW2_MT_MIN_ROUNDS  1500
#define GW2_MT_MAX_ROUNDS  200000
#define GW2_MT_MIN_SLOW    ((int)BARGE_SETTLE_HITS)
static CRITICAL_SECTION gw2_mt_cs;
static volatile LONG gw2_mt_ready, gw2_mt_stop, gw2_mt_game_slow, gw2_mt_high_helper_slow;
static void *gw2_mt_thread(void *arg)
{
  DWORD tid = (DWORD)(uintptr_t)arg;
  int is_game = (tid == 0x644);
  int is_high_helper = (tid == 0x0a74);
  InterlockedIncrement(&gw2_mt_ready);
  while (__atomic_load_n(&gw2_mt_ready, __ATOMIC_ACQUIRE) < GW2_MT_THREADS) sched_yield();
  if (is_game) {
    int slow = 0;
    for (int r = 0; r < GW2_MT_MAX_ROUNDS; r++) {
      slow += barge_enter_contended(&gw2_mt_cs, tid);
      for (int j = 0; j < 16; j++) YieldProcessor();
      barge_leave(&gw2_mt_cs);
      if (r + 1 >= GW2_MT_MIN_ROUNDS && slow >= GW2_MT_MIN_SLOW &&
          __atomic_load_n(&gw2_mt_high_helper_slow, __ATOMIC_ACQUIRE) >= 1)
        break;
      if ((r & 15) == 0) sched_yield();
    }
    __atomic_store_n(&gw2_mt_game_slow, slow, __ATOMIC_RELEASE);
    __atomic_store_n(&gw2_mt_stop, 1, __ATOMIC_RELEASE);
  } else if (is_high_helper) {
    int slow = 0;
    for (int r = 0; r < GW2_MT_MAX_ROUNDS && !__atomic_load_n(&gw2_mt_stop, __ATOMIC_ACQUIRE); r++) {
      slow += barge_enter_contended(&gw2_mt_cs, tid);
      for (int j = 0; j < 8; j++) YieldProcessor();
      barge_leave(&gw2_mt_cs);
      if (slow >= 4) break;
      sched_yield();
    }
    __atomic_store_n(&gw2_mt_high_helper_slow, slow, __ATOMIC_RELEASE);
  } else {
    for (int r = 0; !__atomic_load_n(&gw2_mt_stop, __ATOMIC_ACQUIRE); r++) {
      barge_enter(&gw2_mt_cs, tid);
      for (int j = 0; j < 32; j++) YieldProcessor();
      if ((r & 3) == 0) sched_yield();
      barge_leave(&gw2_mt_cs);
      if ((r & 7) == 0) sched_yield();
    }
  }
  return NULL;
}

static void test_barge_cs_game_tid(void)
{
  printf("--- barging CS GW2-shaped THREAD_PRIORITY_HIGHEST game-thread matching (#469, #473, #485)\n");
  ps_per_turn = 0;
  barge_spin_tsc = 0;
  yield_hook = NULL;
  imp_wait_addr = mock_wait_addr;
  imp_wake_single = mock_wake_single;
  gw2_dyn_tid = 0;
  gw2_dyn_prio = THREAD_PRIORITY_NORMAL;
  prio_hook = gw2_prio_hook;

  int sp_init = 0, sp_wake = 0;

  /* 1. Single-thread / DllMain fallback: DllMain thread gets BARGE_SPIN_MAIN until a HIGHEST thread is seen. */
  barge_tid_reset(0x53c);
  prio_calls = 0;
  measure_barge_spins(0x53c, &sp_init, &sp_wake);
  CHECK(imp_main_tid == 0x53c && sp_init == BARGE_SPIN_MAIN && sp_wake == BARGE_SPIN_WAKE_MAIN,
        "DllMain thread did not start with main spin (tid=%x init=%d wake=%d)", (unsigned)imp_main_tid, sp_init, sp_wake);

  /* 2. GW2-shaped layout (dev7-0020): idle DllMain startup thread 0x53c (NORMAL), 17 ABOVE_NORMAL (+1)
   * workers (0x5e8..0x628), contending NORMAL (0) helpers (0x680 CrBrowserMain, 0x0a78), and spawned
   * THREAD_PRIORITY_HIGHEST (+2) game thread 0x644. */
  barge_tid_reset(0x53c);
  reset_log_cap();
  prio_calls = 0;
  drive_contended_enters(0x53c, 10);  /* startup hits on start 0 */
  CHECK(imp_main_tid == 0x53c, "startup thread lost main before game thread");

  /* All 17 ABOVE_NORMAL workers contend 60 times each: NONE may be promoted, and GetThreadPriority
   * must be called 6 times per worker, at its contended enters 1, 2, 4, 8, 16 and 32. */
  LONG prio_before_workers = prio_calls;
  for (int w = 0; w < BARGE_WORKERS; w++) {
    DWORD wtid = (DWORD)(0x5e8 + w * 4);
    drive_contended_enters(wtid, 60);
  }
  LONG worker_prio_calls = prio_calls - prio_before_workers;
  CHECK(imp_main_tid == 0x53c, "ABOVE_NORMAL worker wrongly promoted to main (tid=%x)", (unsigned)imp_main_tid);
  CHECK(worker_prio_calls == 6 * BARGE_WORKERS,
        "expected exactly %d priority checks for %d workers, got %ld",
        6 * BARGE_WORKERS, BARGE_WORKERS, (long)worker_prio_calls);
  measure_barge_spins(0x5e8, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "ABOVE_NORMAL worker did not get worker spin (init=%d wake=%d)", sp_init, sp_wake);
  CHECK(prio_calls - prio_before_workers == 6 * BARGE_WORKERS,
        "cached worker triggered extra GetThreadPriority call (%ld)", (long)(prio_calls - prio_before_workers));

  /* BELOW_NORMAL (0x700) and THREAD_PRIORITY_ERROR_RETURN (0x704) are never treated as HIGHEST. */
  drive_contended_enters(0x700, 100);
  drive_contended_enters(0x704, 100);
  CHECK(imp_main_tid == 0x53c, "BELOW_NORMAL or ERROR_RETURN thread wrongly promoted (tid=%x)", (unsigned)imp_main_tid);
  measure_barge_spins(0x700, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "BELOW_NORMAL thread did not get worker spin (init=%d wake=%d)", sp_init, sp_wake);
  measure_barge_spins(0x704, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "ERROR_RETURN thread did not get worker spin (init=%d wake=%d)", sp_init, sp_wake);

  /* Contending NORMAL helpers 0x680 (CrBrowserMain) and 0x0a78 stay on worker spin and never take imp_main_tid. */
  drive_contended_enters(0x680, 100);
  drive_contended_enters(0x0a78, 300);
  CHECK(imp_main_tid == 0x53c, "NORMAL helper wrongly took imp_main_tid (got %x)", (unsigned)imp_main_tid);
  measure_barge_spins(0x680, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "NORMAL CrBrowserMain 0x680 did not get worker spin (init=%d wake=%d)", sp_init, sp_wake);
  measure_barge_spins(0x0a78, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "NORMAL helper 0x0a78 did not get worker spin (init=%d wake=%d)", sp_init, sp_wake);

  /* Spawned THREAD_PRIORITY_HIGHEST (+2) game thread 0x644 logs its HIGHEST spin immediately on
   * its first contended entry, takes provisional imp_main_tid, and settles with one "game thread"
   * line once it reaches BARGE_SETTLE_HITS; idle DllMain 0x53c drops to worker spin. */
  LONG prio_before_game = prio_calls;
  drive_contended_enters(0x644, 1);
  CHECK(imp_main_tid == 0x644 && (DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE) == 0x644,
        "HIGHEST game thread 0x644 was not identified (main=%x leader=%x)",
        (unsigned)imp_main_tid, (unsigned)(DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE));
  CHECK(strstr(log_cap, "barge_cs: thread 0644 at HIGHEST, spin 2048/256") != NULL,
        "ui_log did not record HIGHEST thread 0644: %s", log_cap);
  CHECK(count_substr(log_cap, "barge_cs: game thread ") == 0,
        "game thread logged before settling: %s", log_cap);
  drive_contended_enters(0x644, (int)BARGE_SETTLE_HITS - 1);
  CHECK(prio_calls - prio_before_game == 7,
        "expected 7 priority checks for 0x644 across %u enters, got %ld",
        (unsigned)BARGE_SETTLE_HITS, (long)(prio_calls - prio_before_game));
  CHECK(count_substr(log_cap, "barge_cs: game thread ") == 1 &&
        strstr(log_cap, "barge_cs: game thread 0644") != NULL,
        "ui_log did not record settled game thread 0644 once: %s", log_cap);

  measure_barge_spins(0x644, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_MAIN && sp_wake == BARGE_SPIN_WAKE_MAIN,
        "HIGHEST game thread 0x644 did not get main spin (init=%d wake=%d)", sp_init, sp_wake);
  CHECK(count_substr(log_cap, "barge_cs: game thread ") == 1,
        "extra game thread line after settling: %s", log_cap);
  measure_barge_spins(0x53c, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "idle DllMain thread 0x53c still got main spin after 0x644 identified (init=%d wake=%d)", sp_init, sp_wake);
  measure_barge_spins(0x5e8, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "ABOVE_NORMAL worker 0x5e8 did not keep worker spin after 0x644 identified (init=%d wake=%d)", sp_init, sp_wake);
  measure_barge_spins(0x0a78, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "NORMAL helper 0x0a78 did not keep worker spin after 0x644 identified (init=%d wake=%d)", sp_init, sp_wake);

  /* 2b. Multiple HIGHEST threads (#485): busy game thread 0x644 plus quieter HIGHEST helpers
   * 0x0a74 and 0x0a7c. Each logs "thread <tid> at HIGHEST, spin 2048/256" and gets 2048/256 spin,
   * and only the busier thread gets one "barge_cs: game thread <tid>" line, regardless of which
   * arrives first. */
  barge_tid_reset(0x53c);
  reset_log_cap();
  drive_contended_enters(0x644, 100);
  drive_contended_enters(0x0a74, 20);
  drive_contended_enters(0x0a7c, 5);
  CHECK((DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE) == 0x644 && imp_main_tid == 0x644,
        "busy HIGHEST 0x644 did not keep leader over 0x0a74/0x0a7c (leader=%x main=%x)",
        (unsigned)(DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE), (unsigned)imp_main_tid);
  CHECK(strstr(log_cap, "barge_cs: thread 0644 at HIGHEST, spin 2048/256") != NULL &&
        strstr(log_cap, "barge_cs: thread 0a74 at HIGHEST, spin 2048/256") != NULL &&
        strstr(log_cap, "barge_cs: thread 0a7c at HIGHEST, spin 2048/256") != NULL,
        "missing HIGHEST thread lines: %s", log_cap);
  CHECK(count_substr(log_cap, "barge_cs: game thread ") == 1 &&
        strstr(log_cap, "barge_cs: game thread 0644") != NULL,
        "expected exactly one game thread line (for 0644), got %d: %s",
        count_substr(log_cap, "barge_cs: game thread "), log_cap);
  measure_barge_spins(0x0a74, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_MAIN && sp_wake == BARGE_SPIN_WAKE_MAIN,
        "HIGHEST helper 0x0a74 did not keep long spin (init=%d wake=%d)", sp_init, sp_wake);

  /* Quieter HIGHEST helper 0x0a74 contends first (below settle threshold), then busier 0x644. */
  barge_tid_reset(0x53c);
  reset_log_cap();
  drive_contended_enters(0x0a74, 20);
  drive_contended_enters(0x644, 100);
  CHECK((DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE) == 0x644 && imp_main_tid == 0x644,
        "busier HIGHEST 0x644 did not overtake quieter 0x0a74 (leader=%x main=%x)",
        (unsigned)(DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE), (unsigned)imp_main_tid);
  CHECK(strstr(log_cap, "barge_cs: thread 0a74 at HIGHEST, spin 2048/256") != NULL &&
        strstr(log_cap, "barge_cs: thread 0644 at HIGHEST, spin 2048/256") != NULL,
        "missing HIGHEST thread lines when 0a74 started first: %s", log_cap);
  CHECK(count_substr(log_cap, "barge_cs: game thread ") == 1 &&
        strstr(log_cap, "barge_cs: game thread 0644") != NULL,
        "expected exactly one game thread line (for 0644) when 0a74 started first, got %d: %s",
        count_substr(log_cap, "barge_cs: game thread "), log_cap);

  /* Post-settle overtake margin: after 0x0a74 settles at 128 enters (published hits=128,
   * overtake threshold 128 + 32 + 64 = 224), 0x644 at 150 enters must not overtake it, and
   * reaching 250 enters must overtake it and log "barge_cs: game thread 0644". */
  barge_tid_reset(0x53c);
  reset_log_cap();
  drive_contended_enters(0x0a74, 128);
  CHECK((DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE) == 0x0a74 && barge_settled_tid == 0x0a74,
        "0x0a74 did not settle after 128 enters");
  drive_contended_enters(0x644, 150);
  CHECK((DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE) == 0x0a74 &&
        imp_main_tid == 0x0a74 && barge_settled_tid == 0x0a74,
        "0x644 overtook settled 0x0a74 below the 25%%+64 margin (leader=%x main=%x settled=%x)",
        (unsigned)(DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE),
        (unsigned)imp_main_tid, (unsigned)barge_settled_tid);
  CHECK(count_substr(log_cap, "barge_cs: game thread ") == 1 &&
        strstr(log_cap, "barge_cs: game thread 0644") == NULL,
        "0x644 logged game thread before clearing post-settle margin: %s", log_cap);
  drive_contended_enters(0x644, 100);
  CHECK((DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE) == 0x644 &&
        imp_main_tid == 0x644 && barge_settled_tid == 0x644,
        "decisively busier 0x644 did not overtake settled 0x0a74 (leader=%x main=%x settled=%x)",
        (unsigned)(DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE),
        (unsigned)imp_main_tid, (unsigned)barge_settled_tid);
  CHECK(count_substr(log_cap, "barge_cs: game thread ") == 2 &&
        strstr(log_cap, "barge_cs: game thread 0644") != NULL,
        "overtaking HIGHEST 0x644 did not log game thread once: %s", log_cap);

  /* 3. Late SetThreadPriority(THREAD_PRIORITY_HIGHEST): thread contends while still NORMAL, then
   * raises priority to HIGHEST -> picked up at its 8th contended enter. Prior NORMAL enters must not
   * count toward BARGE_SETTLE_HITS. */
  barge_tid_reset(0x53c);
  reset_log_cap();
  gw2_dyn_tid = 0x710;
  gw2_dyn_prio = THREAD_PRIORITY_NORMAL;
  drive_contended_enters(0x710, 5);
  CHECK(imp_main_tid == 0x53c, "NORMAL 0x710 wrongly promoted before raising priority (got %x)", (unsigned)imp_main_tid);
  measure_barge_spins(0x710, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "NORMAL 0x710 did not get worker spin before raising priority (init=%d wake=%d)", sp_init, sp_wake);
  gw2_dyn_prio = THREAD_PRIORITY_HIGHEST;
  drive_contended_enters(0x710, 2);
  CHECK(imp_main_tid == 0x710, "late HIGHEST thread 0x710 was not promoted on recheck (got %x)", (unsigned)imp_main_tid);
  CHECK(strstr(log_cap, "barge_cs: thread 0710 at HIGHEST, spin 2048/256") != NULL,
        "ui_log did not record late HIGHEST 0710: %s", log_cap);
  CHECK(count_substr(log_cap, "barge_cs: game thread ") == 0,
        "prior NORMAL enters leaked into HIGHEST settle count: %s", log_cap);
  drive_contended_enters(0x710, (int)BARGE_SETTLE_HITS);
  CHECK(count_substr(log_cap, "barge_cs: game thread ") == 1 &&
        strstr(log_cap, "barge_cs: game thread 0710") != NULL,
        "late HIGHEST 0710 did not log settled game thread once: %s", log_cap);
  measure_barge_spins(0x710, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_MAIN && sp_wake == BARGE_SPIN_WAKE_MAIN,
        "late HIGHEST thread 0x710 did not get main spin (init=%d wake=%d)", sp_init, sp_wake);

  /* 4. Demotion: HIGHEST thread lowers priority to ABOVE_NORMAL -> demoted at its 128th contended enter,
   * returns to worker spin (does not fall back to DllMain), and another HIGHEST thread takes imp_main_tid. */
  barge_tid_reset(0x720);
  reset_log_cap();
  gw2_dyn_tid = 0x720;
  gw2_dyn_prio = THREAD_PRIORITY_HIGHEST;
  drive_contended_enters(0x720, (int)BARGE_SETTLE_HITS);
  CHECK(imp_main_tid == 0x720 && barge_settled_tid == 0x720, "HIGHEST 0x720 not settled main");
  gw2_dyn_prio = THREAD_PRIORITY_ABOVE_NORMAL;
  drive_contended_enters(0x720, 64);
  CHECK(imp_main_tid == 0 && (DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE) == 0 &&
        barge_settled_tid == 0,
        "demoted 0x720 was not cleared (main=%x leader=%x settled=%x)",
        (unsigned)imp_main_tid, (unsigned)(DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE),
        (unsigned)barge_settled_tid);
  CHECK(strstr(log_cap, "barge_cs: thread 0720 left highest priority (prio 1)") != NULL,
        "ui_log did not record demotion of 0720: %s", log_cap);
  measure_barge_spins(0x720, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "demoted 0x720 did not return to worker spin (init=%d wake=%d)", sp_init, sp_wake);
  drive_contended_enters(0x644, 1);
  CHECK(imp_main_tid == 0x644, "HIGHEST 0x644 did not claim imp_main_tid after demotion (got %x)",
        (unsigned)imp_main_tid);
  drive_contended_enters(0x644, (int)BARGE_SETTLE_HITS - 1);
  CHECK(barge_settled_tid == 0x644 && strstr(log_cap, "barge_cs: game thread 0644") != NULL,
        "HIGHEST 0x644 did not settle after demotion: %s", log_cap);
  measure_barge_spins(0x644, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_MAIN && sp_wake == BARGE_SPIN_WAKE_MAIN,
        "0x644 did not get main spin after claiming post-demotion leadership (init=%d wake=%d)", sp_init, sp_wake);

  /* 5. Concurrent multi-threaded GW2-shaped test: DllMain 0x53c stays idle while 17 ABOVE_NORMAL
   * worker pthreads (0x5e8..0x628), 1 NORMAL helper pthread (0x0a78), 1 light HIGHEST helper
   * pthread (0x0a74), and 1 busy HIGHEST game pthread (0x644) contend on one shared CS. */
  gw2_dyn_tid = 0;
  gw2_dyn_prio = THREAD_PRIORITY_NORMAL;
  barge_tid_reset(0x53c);
  reset_log_cap();
  barge_init_cs(&gw2_mt_cs);
  gw2_mt_ready = 0;
  gw2_mt_stop = 0;
  gw2_mt_game_slow = 0;
  gw2_mt_high_helper_slow = 0;
  pthread_t mt_w[BARGE_WORKERS], mt_h, mt_hh, mt_g;
  for (int i = 0; i < BARGE_WORKERS; i++)
    CHECK(pthread_create(&mt_w[i], NULL, gw2_mt_thread, (void *)(uintptr_t)(0x5e8 + i * 4)) == 0,
          "create GW2 worker %d", i);
  CHECK(pthread_create(&mt_h, NULL, gw2_mt_thread, (void *)(uintptr_t)0x0a78) == 0, "create GW2 NORMAL helper");
  CHECK(pthread_create(&mt_hh, NULL, gw2_mt_thread, (void *)(uintptr_t)0x0a74) == 0, "create GW2 HIGHEST helper");
  CHECK(pthread_create(&mt_g, NULL, gw2_mt_thread, (void *)(uintptr_t)0x644) == 0, "create GW2 HIGHEST game thread");
  for (int i = 0; i < BARGE_WORKERS; i++) pthread_join(mt_w[i], NULL);
  pthread_join(mt_h, NULL);
  pthread_join(mt_hh, NULL);
  pthread_join(mt_g, NULL);
  CHECK(gw2_mt_cs.LockCount == -1 && gw2_mt_cs.RecursionCount == 0 && gw2_mt_cs.OwningThread == NULL,
        "GW2 mt CS not free at end (lc=%d)", gw2_mt_cs.LockCount);
  CHECK(gw2_mt_game_slow >= (int)BARGE_SETTLE_HITS,
        "concurrent GW2-shaped test saw too few contended enters on 0x644 (%ld < %u)",
        (long)gw2_mt_game_slow, (unsigned)BARGE_SETTLE_HITS);
  CHECK(gw2_mt_high_helper_slow >= 1 && gw2_mt_high_helper_slow <= 4,
        "concurrent GW2-shaped test HIGHEST helper 0x0a74 slow count out of range (%ld)",
        (long)gw2_mt_high_helper_slow);
  CHECK((DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE) == 0x644 &&
        imp_main_tid == 0x644 && barge_settled_tid == 0x644,
        "concurrent GW2-shaped test did not settle on 0x644 (leader=%x main=%x settled=%x)",
        (unsigned)(DWORD)__atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE),
        (unsigned)imp_main_tid, (unsigned)barge_settled_tid);
  CHECK(strstr(log_cap, "barge_cs: thread 0644 at HIGHEST, spin 2048/256") != NULL &&
        strstr(log_cap, "barge_cs: thread 0a74 at HIGHEST, spin 2048/256") != NULL,
        "concurrent GW2-shaped test did not log both HIGHEST threads: %s", log_cap);
  CHECK(count_substr(log_cap, "barge_cs: game thread ") == 1 &&
        strstr(log_cap, "barge_cs: game thread 0644") != NULL,
        "concurrent GW2-shaped test expected exactly one game thread line (for 0644), got %d: %s",
        count_substr(log_cap, "barge_cs: game thread "), log_cap);
  measure_barge_spins(0x644, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_MAIN && sp_wake == BARGE_SPIN_WAKE_MAIN,
        "concurrent GW2 game thread 0x644 spin mismatch (init=%d wake=%d)", sp_init, sp_wake);
  measure_barge_spins(0x5e8, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "concurrent GW2 worker 0x5e8 spin mismatch (init=%d wake=%d)", sp_init, sp_wake);
  measure_barge_spins(0x0a78, &sp_init, &sp_wake);
  CHECK(sp_init == BARGE_SPIN_WORKER && sp_wake == BARGE_SPIN_WAKE_WORKER,
        "concurrent GW2 NORMAL helper 0x0a78 spin mismatch (init=%d wake=%d)", sp_init, sp_wake);

  prio_hook = NULL;
  barge_tid_reset(0x640);
}

/* ---- how often a thread's priority is read (#735) ---- */

/* 1 when 0x710 gets the game thread's spin, 0 for a worker's (one more contended enter of it) */
static int dyn_is_main(void)
{
  int init = 0, wake = 0;
  measure_barge_spins(0x710, &init, &wake);
  CHECK((init == BARGE_SPIN_MAIN && wake == BARGE_SPIN_WAKE_MAIN) ||
        (init == BARGE_SPIN_WORKER && wake == BARGE_SPIN_WAKE_WORKER), "a spin of neither kind (init=%d wake=%d)", init, wake);
  return init == BARGE_SPIN_MAIN;
}

static void test_barge_cs_prio_reads(void)
{
  printf("--- barging CS: a thread's priority is read 17 times, then never again\n");
  ps_per_turn = 0;
  barge_spin_tsc = 0;
  prio_hook = gw2_prio_hook;
  gw2_dyn_tid = 0x710;
  static const int prio[2] = { THREAD_PRIORITY_ABOVE_NORMAL, THREAD_PRIORITY_HIGHEST };

  for (int p = 0; p < 2; p++) {
    barge_tid_reset(0x53c);
    gw2_dyn_prio = prio[p];
    prio_calls = 0;
    drive_contended_enters(0x710, 65536);
    LONG start = prio_calls;
    drive_contended_enters(0x710, 200000);
    CHECK(start == 17 && prio_calls == 17, "prio %d: %d reads in 65,536 contended enters, %d after 200,000 more",
          prio[p], start, prio_calls - start);
    CHECK(dyn_is_main() == p, "prio %d has the other class after 265,536 contended enters", prio[p]);
  }

  /* raised or lowered after n contended enters: the new class is there after at most n more */
  static const int after[] = { 1, 2, 3, 5, 100, 1000, 40000 };
  for (int p = 0; p < 2; p++)
    for (size_t i = 0; i < sizeof after / sizeof *after; i++) {
      barge_tid_reset(0x53c);
      gw2_dyn_prio = prio[!p];
      drive_contended_enters(0x710, after[i]);
      gw2_dyn_prio = prio[p];
      drive_contended_enters(0x710, after[i]);
      CHECK(dyn_is_main() == p, "changed to prio %d after %d contended enters, and not seen by %d", prio[p], after[i],
            2 * after[i]);
      drive_contended_enters(0x710, 65536);
      prio_calls = 0;
      drive_contended_enters(0x710, 20000);
      CHECK(dyn_is_main() == p && !prio_calls, "prio %d: the other class later, or %d more reads", prio[p], prio_calls);
    }

  /* back and forth for its first 1,000 contended enters, then at rest */
  for (int p = 0; p < 2; p++) {
    barge_tid_reset(0x53c);
    for (int i = 0; i < 1000; i++) {
      gw2_dyn_prio = prio[i & 1];
      drive_contended_enters(0x710, 1);
    }
    gw2_dyn_prio = prio[p];
    drive_contended_enters(0x710, 24);
    CHECK(dyn_is_main() == p, "at rest at prio %d, with the other class", prio[p]);
  }

  gw2_dyn_tid = 0;
  prio_hook = NULL;
  barge_tid_reset(0x640);
}

/* ---- fast user-space QueryPerformanceCounter (#452, docs/adr/0038) ---- */

static void reset_qpc_mocks(void)
{
  qpf_ok = 1;
  qpc_ok = 1;
  qpf_freq = 10000000;
  qpc_realtime = 0;
  clock_ps = 1000000000000ll;  /* 1 s uptime */
  ps_per_turn = 1000000ll;     /* 1 us per yield (64 us per poll) */
  jump_at = 0;
  qpc_calls = 0;
  mock_max_basic = 0x16;
  mock_rdtsc_bit = 1;
  mock_serialize_bit = 1;
  mock_max_ext = 0x8000001fu;
  mock_inv_tsc_bit = 1;
  mock_rdtscp_bit = 0;
  mock_c15_eax = 1;
  mock_c15_ebx = 64;
  mock_c15_ecx = 24000000u;
  mock_tsc_hz = 1536000000ull;
  mock_tsc_hz_2 = 0;
  mock_tsc_switch_ps = 0;
  mock_tsc_base = 1000000000ull;
  mock_tsc_backwards = 0;
  mock_tsc_step = 0;
  unwait_ok = wait_addr_ok = wake_single_ok = veh_ok = protect_ok = 1;
  protect_fail_at = 0;
}

static int64_t fast_qpc_now(void)
{
  return qpc_from_tsc(qpc_rdtsc_ordered(QPC_MODE_SERIALIZE), qpc_base_tsc, qpc_base_qpc, qpc_mul, qpc_shift);
}

#define QPC_MT_THREADS 8
#define QPC_MT_ITERS   100000
static volatile LONG qpc_mt_errors;
static void *qpc_mt_worker(void *arg)
{
  (void)arg;
  int64_t prev = fast_qpc_now(), cur;
  for (int i = 0; i < QPC_MT_ITERS; i++) {
    if ((cur = fast_qpc_now()) < prev) InterlockedIncrement(&qpc_mt_errors);
    prev = cur;
  }
  return NULL;
}

static void test_fast_qpc(void)
{
  printf("--- fast_qpc config, calibration, overflow safety and monotonicity\n");

  /* 1. Config parsing & off-by-default guarantees */
  reset_qpc_mocks();
  CHECK(imp_qpc_run("imports=0, fast_qpc=1: untouched", NULL, "0", NULL, "1", NULL, NULL) && !protects && !qpc_calls,
        "fast_qpc=1 touched imports or calibrated while imports=0");
  reset_qpc_mocks();
  CHECK(!imp_qpc_run("imports=1, fast_qpc unset: QPC untouched", NULL, "1", NULL, NULL, NULL, NULL) &&
        imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC] && !qpc_calls,
        "QPC slot touched when fast_qpc unset");
  reset_qpc_mocks();
  CHECK(!imp_qpc_run("imports=1, fast_qpc=0: QPC untouched", NULL, "1", NULL, "0", NULL, NULL) &&
        imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC] && !qpc_calls,
        "QPC slot touched when fast_qpc=0");
  reset_qpc_mocks();
  CHECK(!imp_qpc_run("imports=1, fast_qpc=yes (invalid)", NULL, "1", NULL, "yes", NULL, NULL) &&
        imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC] && !qpc_calls,
        "invalid fast_qpc enabled fast QPC");
  reset_qpc_mocks();
  CHECK(!imp_qpc_run("imports=1, GW2_UI_SCALE_FAST_QPC=0 over fast_qpc=1", NULL, "1", NULL, "1", "0", NULL) &&
        imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC] && !qpc_calls,
        "GW2_UI_SCALE_FAST_QPC=0 did not override fast_qpc=1");
  reset_qpc_mocks();
  CHECK(!imp_qpc_run("imports=1, overlong GW2_UI_SCALE_FAST_QPC over fast_qpc=1", NULL, "1", NULL, "1", "1111111111111111111", NULL) &&
        imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC] && !qpc_calls,
        "overlong GW2_UI_SCALE_FAST_QPC enabled fast QPC");

  /* 2. CPUID 0x15 Apple Silicon exact calibration (24 MHz << 6 = 1.536 GHz, serialize+rdtsc) */
  reset_qpc_mocks();
  CHECK(!imp_qpc_run("imports=1, fast_qpc=1 (CPUID 0x15 1.536 GHz, serialize+rdtsc)", NULL, "1", NULL, "1", NULL, NULL) &&
        imp_slots_all(imp_bodies, NULL, imp_fast_qpc[QPC_MODE_SERIALIZE], 0x1ff) && imp_fast_qpc_active,
        "fast_qpc=1 did not install serialize+rdtsc QPC body");
  CHECK(qpc_mul == 60047995031606613ull && qpc_shift == 63,
        "expected exact 1.536 GHz scale (mul=60047995031606613, shift=63), got mul=%llu shift=%u",
        (unsigned long long)qpc_mul, qpc_shift);

  /* RDTSCP mode preferred when CPUID 0x80000001 EDX bit 27 is set */
  reset_qpc_mocks();
  mock_rdtscp_bit = 1;
  mock_serialize_bit = 0;
  CHECK(!imp_qpc_run("imports=1, fast_qpc=1 (rdtscp mode)", NULL, "1", NULL, "1", NULL, NULL) &&
        imp_slots_all(imp_bodies, NULL, imp_fast_qpc[QPC_MODE_RDTSCP], 0x1ff) && imp_fast_qpc_active,
        "fast_qpc=1 did not select rdtscp body");
  reset_qpc_mocks();
  mock_rdtscp_bit = 1;
  CHECK(!imp_qpc_run("imports=count, fast_qpc=1 (rdtscp counted)", NULL, "count", NULL, "1", NULL, NULL) &&
        imp_slots_all(imp_counted, NULL, imp_fast_qpc_counted[QPC_MODE_RDTSCP], 0x1ff) && imp_fast_qpc_active,
        "imports=count with rdtscp did not install counted rdtscp QPC body");

  reset_qpc_mocks();
  CHECK(!imp_qpc_run("imports=1, GW2_UI_SCALE_FAST_QPC=1 over fast_qpc=0", NULL, "1", NULL, "0", "1", NULL) &&
        imp_slots(imp_bodies, 0x1ff),
        "GW2_UI_SCALE_FAST_QPC=1 did not override fast_qpc=0");
  reset_qpc_mocks();
  CHECK(!imp_qpc_run("imports=count, fast_qpc=1", NULL, "count", NULL, "1", NULL, NULL) &&
        imp_slots(imp_counted, 0x1ff),
        "imports=count with fast_qpc=1 did not install counted QPC body");
  reset_qpc_mocks();
  CHECK(!imp_qpc_run("imports=1, barge_cs=1, fast_qpc=1", NULL, "1", NULL, "1", NULL, "1") &&
        imp_slots_barge(imp_bodies, imp_barge_cs, 0x1ff),
        "barge_cs=1 + fast_qpc=1 did not install all 9 slots");

  /* enabled=0 with fast_qpc=1 */
  reset_qpc_mocks();
  printf("--- enabled=0, imports=1, fast_qpc=1: the load\n");
  build_exe();
  ini_scale = ini_sans = ini_keep = ini_csspin = env_imports = ini_barge_cs = env_barge_cs = env_fast_qpc = ini_launcher = NULL;
  ini_enabled = "0"; ini_imports = "1"; ini_fast_qpc = "1";
  memset(imp_old, 0, sizeof imp_old);
  CHECK(!ui_scale_load((uintptr_t)xi) && imp_slots(imp_bodies, 0x1ff),
        "enabled=0 with fast_qpc=1 did not install all 9 slots without starting worker");

  /* 3. CPUID 0x15 absent / zero -> bounded two-half fallback calibration + 10 ms verification */
  reset_qpc_mocks();
  mock_max_basic = 0x0du;
  mock_tsc_hz = 3600000000ull;  /* 3.6 GHz x86 */
  CHECK(!imp_qpc_run("imports=1, fast_qpc=1, fallback calibration (max_basic=0x0d, 3.6 GHz)", NULL, "1", NULL, "1", NULL, NULL) &&
        imp_slots(imp_bodies, 0x1ff) && qpc_shift == 63,
        "fallback calibration failed for max_basic=0x0d");
  uint64_t want_mul_36 = 0; uint32_t want_shift_36 = 0;
  CHECK(qpc_compute_scale(10000000ull, 3600000000ull, &want_mul_36, &want_shift_36), "compute scale 3.6 GHz");
  CHECK(qpc_within_permille(qpc_mul, want_mul_36, 4), "fallback mul %llu too far from %llu",
        (unsigned long long)qpc_mul, (unsigned long long)want_mul_36);

  reset_qpc_mocks();
  mock_c15_ecx = 0;  /* leaf 0x15 present but crystal freq 0 (Intel Skylake/Kaby Lake) */
  mock_tsc_hz = 2400000000ull;
  CHECK(!imp_qpc_run("imports=1, fast_qpc=1, fallback calibration (leaf 0x15 ecx=0)", NULL, "1", NULL, "1", NULL, NULL) &&
        imp_slots(imp_bodies, 0x1ff),
        "fallback calibration failed when leaf 0x15 ecx=0");

  /* 4. Refusal / guard cases: QPC slot MUST stay untouched while the other 8 still install */
  reset_qpc_mocks(); mock_max_basic = 0;
  CHECK(!imp_qpc_run("fast_qpc refused: max_basic=0", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled with max_basic=0");
  reset_qpc_mocks(); mock_rdtsc_bit = 0;
  CHECK(!imp_qpc_run("fast_qpc refused: no RDTSC", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled without RDTSC");
  reset_qpc_mocks(); mock_max_ext = 0x80000000u;
  CHECK(!imp_qpc_run("fast_qpc refused: no leaf 0x80000007", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled without leaf 0x80000007");
  reset_qpc_mocks(); mock_inv_tsc_bit = 0;
  CHECK(!imp_qpc_run("fast_qpc refused: no invariant TSC", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled without invariant TSC");
  reset_qpc_mocks(); mock_serialize_bit = 0; mock_rdtscp_bit = 0;
  CHECK(!imp_qpc_run("fast_qpc refused: neither RDTSCP nor SERIALIZE", NULL, "1", NULL, "1", NULL, NULL) &&
        imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled without RDTSCP or SERIALIZE");
  reset_qpc_mocks(); qpf_ok = 0;
  CHECK(!imp_qpc_run("fast_qpc refused: QPF fails", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled when QPF failed");
  reset_qpc_mocks(); qpf_freq = 50000;
  CHECK(!imp_qpc_run("fast_qpc refused: QPF too low (50 kHz)", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled with QPF 50 kHz");
  reset_qpc_mocks(); qpf_freq = 20000000000ll;
  CHECK(!imp_qpc_run("fast_qpc refused: QPF too high (20 GHz)", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled with QPF 20 GHz");
  reset_qpc_mocks(); mock_c15_ecx = 500000u; mock_c15_ebx = 1; mock_tsc_hz = 500000ull;
  CHECK(!imp_qpc_run("fast_qpc refused: CPUID 0x15 TSC < 1 MHz", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled with CPUID 0x15 TSC < 1 MHz");
  /* Regression: CPUID 0x15 off by 2.5% (must be rejected under 0.4% drift limit) */
  reset_qpc_mocks(); mock_tsc_hz = 1574400000ull;  /* +2.5% above 1.536 GHz */
  CHECK(!imp_qpc_run("fast_qpc refused: CPUID 0x15 off by 2.5%", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled when CPUID 0x15 had 2.5%% error");
  /* Regression: fallback calibration rate shifts by 0.89% between halves (must be rejected) */
  reset_qpc_mocks(); mock_max_basic = 0x0du; mock_tsc_hz = 2000000000ull; mock_tsc_hz_2 = 2017800000ull;  /* +0.89% */
  mock_tsc_switch_ps = clock_ps + 10000000000ll;
  CHECK(!imp_qpc_run("fast_qpc refused: fallback 0.89% rate shift", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled with 0.89%% fallback rate shift");
  /* Regression: fallback calibration shifts by 0.89% during verification interval */
  reset_qpc_mocks(); mock_max_basic = 0x0du; mock_tsc_hz = 2000000000ull; mock_tsc_hz_2 = 2017800000ull;
  mock_tsc_switch_ps = clock_ps + 20000000000ll;
  CHECK(!imp_qpc_run("fast_qpc refused: fallback 0.89% drift in verification", NULL, "1", NULL, "1", NULL, NULL) &&
        imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled when fallback verification drifted 0.89%%");
  reset_qpc_mocks(); ps_per_turn = 0;  /* stalled QPC clock */
  CHECK(!imp_qpc_run("fast_qpc refused: stalled QPC clock", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled with stalled QPC clock");
  reset_qpc_mocks(); mock_tsc_hz = 0;  /* stalled TSC */
  CHECK(!imp_qpc_run("fast_qpc refused: stalled TSC", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled with stalled TSC");
  reset_qpc_mocks(); mock_tsc_backwards = 1;
  CHECK(!imp_qpc_run("fast_qpc refused: backwards TSC", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled with backwards TSC");
  reset_qpc_mocks(); clock_ps = -100000000000ll; mock_tsc_base = 1000000000000ull;  /* -100 ms advancing to -90 ms */
  CHECK(!imp_qpc_run("fast_qpc refused: negative base QPC", NULL, "1", NULL, "1", NULL, NULL) && imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC],
        "enabled with negative base QPC");
  /* QPC IAT slot outside kernel32/ntdll */
  reset_qpc_mocks();
  build_exe();
  xput(0x300 + 8 * IMP_QPC, 0x1111);
  ini_enabled = NULL; ini_imports = "1"; env_imports = NULL; ini_barge_cs = env_barge_cs = NULL;
  ini_fast_qpc = "1"; env_fast_qpc = NULL;
  memset(imp_old, 0, sizeof imp_old);
  printf("--- imports=1, fast_qpc=1, QPC slot outside kernel32/ntdll\n");
  read_config();
  imp_install((uintptr_t)xi);
  xi_want[IMP_QPC] = 0x1111;
  CHECK(imp_slots(imp_bodies, 0xff) && !imp_old[IMP_QPC] && !imp_fast_qpc_active, "patched QPC slot outside kernel32/ntdll");
  /* VirtualProtect fails ONLY on QPC slot (17th protect call after 8 base slots = 16 calls):
   * imp_old[IMP_QPC] and imp_fast_qpc_active must both stay 0 so imp_count_log skips QPC. */
  reset_qpc_mocks(); protect_fail_at = 17;
  CHECK(!imp_qpc_run("imports=count, fast_qpc=1, VirtualProtect fails on QPC slot only", NULL, "count", NULL, "1", NULL, NULL) &&
        imp_slots(imp_counted, 0xff) && !imp_old[IMP_QPC] && !imp_fast_qpc_active,
        "failed QPC VirtualProtect left imp_old[IMP_QPC] or imp_fast_qpc_active set");
  /* VirtualProtect fails on all slots */
  reset_qpc_mocks(); protect_ok = 0;
  CHECK(imp_qpc_run("imports=1, fast_qpc=1, VirtualProtect fails", NULL, "1", NULL, "1", NULL, NULL),
        "wrote imports when VirtualProtect failed");

  /* 5. 128-bit scaling overflow safety for large deltas (days / years / UINT64_MAX) & negative clamp */
  const struct { uint64_t qpf, tsc_hz; uint32_t want_shift; } cases[] = {
    { 10000000ull, 1536000000ull, 63 },  /* Apple Silicon FEX TSCScale=6 */
    { 10000000ull,   24000000ull, 63 },  /* Apple Silicon unscaled 24 MHz */
    { 10000000ull, 3600000000ull, 63 },  /* x86 3.6 GHz */
    { 10000000ull, 5000000000ull, 63 },  /* x86 5.0 GHz */
    { 10000000ull,   10000000ull, 63 },  /* ratio == 1.0 */
    { 10000000ull,    1000000ull, 60 },  /* ratio == 10.0 (> 1) */
  };
  const uint64_t durations_sec[] = { 0, 1, 86400ull, 365ull * 86400ull, 3650ull * 86400ull, 36500ull * 86400ull };
  for (size_t c = 0; c < sizeof cases / sizeof *cases; c++) {
    uint64_t mul = 0; uint32_t shift = 0;
    CHECK(qpc_compute_scale(cases[c].qpf, cases[c].tsc_hz, &mul, &shift) && shift == cases[c].want_shift,
          "qpc_compute_scale(%llu, %llu) failed or shift %u != %u",
          (unsigned long long)cases[c].qpf, (unsigned long long)cases[c].tsc_hz, shift, cases[c].want_shift);
    uint64_t base_tsc = 0x123456789abcdef0ull;
    int64_t base_qpc = 987654321000ll;
    /* Negative delta clamp (tsc < base_tsc) */
    CHECK(qpc_from_tsc(base_tsc - 1, base_tsc, base_qpc, mul, shift) == base_qpc &&
          qpc_from_tsc(0, base_tsc, base_qpc, mul, shift) == base_qpc,
          "negative delta did not clamp to base_qpc");
    for (size_t d = 0; d < sizeof durations_sec / sizeof *durations_sec; d++) {
      uint64_t dtsc = durations_sec[d] * cases[c].tsc_hz;
      int64_t want_dqpc = (int64_t)(durations_sec[d] * cases[c].qpf);
      int64_t got = qpc_from_tsc(base_tsc + dtsc, base_tsc, base_qpc, mul, shift);
      int64_t err = got - (base_qpc + want_dqpc);
      if (err < 0) err = -err;
      CHECK(err <= 1, "freq=%llu dur=%llus: err=%lld ticks (got=%lld want=%lld)",
            (unsigned long long)cases[c].tsc_hz, (unsigned long long)durations_sec[d],
            (long long)err, (long long)got, (long long)(base_qpc + want_dqpc));
    }
    /* Extreme delta: UINT64_MAX when qpf * 2 <= tsc_hz (fits signed 64-bit QPC), or INT64_MAX
     * when qpf == tsc_hz: must not overflow 128-bit mul or lose precision. */
    if (cases[c].qpf <= cases[c].tsc_hz) {
      uint64_t max_dtsc = cases[c].qpf * 2 <= cases[c].tsc_hz ? UINT64_MAX : (uint64_t)INT64_MAX;
      int64_t got_max = qpc_from_tsc(max_dtsc, 0, 0, mul, shift);
      unsigned __int128 exact_max = ((unsigned __int128)max_dtsc * cases[c].qpf) / cases[c].tsc_hz;
      int64_t diff = got_max - (int64_t)exact_max;
      if (diff < 0) diff = -diff;
      CHECK(got_max > 0 && diff <= 2, "extreme delta overflow or drift: got=%lld exact=%lld",
            (long long)got_max, (long long)exact_max);
    }
  }

  /* 6. Real host monotonic clock: calibration accuracy over usleep(50 ms) + multi-threaded monotonicity */
  for (int mode = 0; mode < 2; mode++) {
    reset_qpc_mocks();
    qpc_realtime = 1;
    mock_tsc_hz = 1536000000ull;
    if (mode == 1) mock_max_basic = 0x0du;  /* exercise fallback calibration against real host clock */
    char why[160];
    const char *src = NULL;
    int qpc_mode = -1;
    uint64_t tsc_hz = 0, qpf = 0;
    CHECK(qpc_calibrate(why, sizeof why, &src, &qpc_mode, &tsc_hz, &qpf),
          "realtime calibrate mode %d failed: %s", mode, why);
    LARGE_INTEGER r0, r1;
    CHECK(test_qpc(&r0), "initial realtime read");
    int64_t f0 = fast_qpc_now();
    usleep(50000);  /* 50 ms */
    CHECK(test_qpc(&r1), "final realtime read");
    int64_t f1 = fast_qpc_now(), rdelta = r1.QuadPart - r0.QuadPart;
    int64_t fdelta = f1 - f0;
    int64_t drift = fdelta >= rdelta ? fdelta - rdelta : rdelta - fdelta;
    printf("realtime fast_qpc (%s): real_delta=%lld fast_delta=%lld drift=%lld ticks\n",
           src ? src : "?", (long long)rdelta, (long long)fdelta, (long long)drift);
    CHECK(rdelta > 400000 && fdelta > 400000 && drift * 1000 <= rdelta * 5,
          "realtime drift too large (%lld ticks over %lld)", (long long)drift, (long long)rdelta);
  }

  /* Tight loop + 8-thread strict monotonicity */
  int64_t start_ts = fast_qpc_now(), prev = start_ts;
  for (int i = 0; i < 200000; i++) {
    int64_t cur = fast_qpc_now();
    CHECK(cur >= prev, "tight loop went backwards");
    prev = cur;
  }
  CHECK(prev > start_ts, "tight loop QPC did not advance");

  qpc_mt_errors = 0;
  pthread_t ths[QPC_MT_THREADS];
  for (int i = 0; i < QPC_MT_THREADS; i++)
    CHECK(pthread_create(&ths[i], NULL, qpc_mt_worker, NULL) == 0, "create qpc_mt_worker %d", i);
  for (int i = 0; i < QPC_MT_THREADS; i++) pthread_join(ths[i], NULL);
  CHECK(qpc_mt_errors == 0, "multi-threaded fast_qpc had %d monotonicity errors", qpc_mt_errors);

  reset_qpc_mocks();
  ini_fast_qpc = env_fast_qpc = NULL;
}

/* ---- the game thread's timed spin (#735) ---- */

/* A wait that gives the lock up, so that a spin which ends too early fails a check instead of hanging */
static LONG WINAPI giveup_wait_addr(const volatile void *addr, const void *cmp, SIZE_T size,
                                    const LARGE_INTEGER *timeout)
{
  (void)addr; (void)cmp; (void)size; (void)timeout;
  mock_waits++;
  barge_leave(hook_cs);
  return 0;
}

static int64_t spin_jump_ps;
static void jump_yield_hook(void)
{
  if (++hook_yields == 100) clock_ps += spin_jump_ps;
}

/* imp_install with barge_cs=1 and fast_qpc= as given, then the wait and wake of the tests */
static void spin_load(const char *name, const char *fast_qpc)
{
  reset_log_cap();
  CHECK(!imp_qpc_run(name, NULL, "1", NULL, fast_qpc, NULL, "1"), "%s: nothing installed", name);
  imp_wait_addr = mock_wait_addr;
  imp_wake_single = mock_wake_single;
}

static void test_barge_cs_timed_spin(void)
{
  int init = 0, wake = 0;
  prio_hook = NULL;

  /* the TSC's rate: measured once for both features, and with barge_cs=1 alone QueryPerformanceCounter
   * stays as it was */
  reset_qpc_mocks();
  spin_load("imports=1, barge_cs=1: the spin's TSC", NULL);
  int calls = qpc_calls;
  CHECK(barge_spin_tsc == SPIN_TSC && imp_slots_barge(imp_bodies, imp_barge_cs, 0xff) && !imp_old[IMP_QPC] &&
        !imp_fast_qpc_active, "15 us is %llu ticks of 1.536 GHz, or QueryPerformanceCounter changed",
        (unsigned long long)barge_spin_tsc);
  reset_qpc_mocks();
  spin_load("imports=1, barge_cs=1, fast_qpc=1: one calibration", "1");
  CHECK(barge_spin_tsc == SPIN_TSC && imp_slots_barge(imp_bodies, imp_barge_cs, 0x1ff) && imp_fast_qpc_active &&
        calls && qpc_calls == calls, "%d reads of QueryPerformanceCounter, %d without fast_qpc", qpc_calls, calls);
  reset_qpc_mocks();
  mock_max_basic = 0x0du;
  mock_tsc_hz = 3600000000ull;
  spin_load("imports=1, barge_cs=1: a TSC of 3.6 GHz without CPUID 0x15", NULL);
  CHECK(barge_spin_tsc > 53784 && barge_spin_tsc < 54216, "15 us is %llu ticks of 3.6 GHz", (unsigned long long)barge_spin_tsc);

  /* held for longer: the spin ends at 15 us, whatever a turn costs, and the thread sleeps. After the
   * wake it spins 256 turns, as before */
  reset_qpc_mocks();
  spin_load("the timed spin", NULL);
  static const int64_t turn_ps[] = { 460, 40000 };  /* under FEX on an M5 Max, and a pause of 40 ns */
  for (size_t i = 0; i < sizeof turn_ps / sizeof *turn_ps; i++) {
    ps_per_turn = turn_ps[i];
    measure_barge_spins(imp_main_tid, &init, &wake);
    int64_t ps = init * ps_per_turn;
    CHECK(ps >= 15000000 && ps <= 15000000 + 2 * ps_per_turn && wake == BARGE_SPIN_WAKE_MAIN,
          "at %lld ps a turn the spin took %d turns, %lld ps, and %d after the wake", (long long)ps_per_turn, init,
          (long long)ps, wake);
  }

  /* a worker's spin is counted in turns, and a thread at HIGHEST is logged with the timed one */
  ps_per_turn = 1000;
  measure_barge_spins(0x5e8, &init, &wake);
  CHECK(init == BARGE_SPIN_WORKER && wake == BARGE_SPIN_WAKE_WORKER, "a worker spins %d turns, %d after a wake", init, wake);
  prio_hook = gw2_prio_hook;
  measure_barge_spins(0x644, &init, &wake);
  prio_hook = NULL;
  CHECK(init >= 15000 && init <= 15002 && strstr(log_cap, "barge_cs: thread 0644 at HIGHEST, spin 15 us/256"),
        "HIGHEST 0644 spins %d turns of 1 ns: %s", init, log_cap);

  /* released in the spin: taken at that turn, with no sleep and no wake */
  imp_wait_addr = giveup_wait_addr;
  barge_tid_reset(0x640);
  static const int release_us[] = { 3, 5, 10 };
  for (size_t i = 0; i < sizeof release_us / sizeof *release_us; i++) {
    CRITICAL_SECTION cs;
    barge_init_cs(&cs);
    barge_enter(&cs, 0x2010);
    mock_waits = mock_wake_calls = 0;
    hook_cs = &cs;
    hook_yields = hook_bad_state = 0;
    hook_release_at = release_us[i] * 1000;
    yield_hook = spin_release_yield_hook;
    barge_enter(&cs, 0x640);
    yield_hook = NULL;
    CHECK(!hook_bad_state && hook_yields == hook_release_at && !mock_waits && cs.LockCount == 0 &&
          cs.OwningThread == (HANDLE)(uintptr_t)0x640, "released after %d us: taken after %d turns of 1 ns, %d waits, LockCount %d",
          release_us[i], hook_yields, mock_waits, cs.LockCount);
    barge_leave(&cs);
    CHECK(cs.LockCount == -1 && !mock_wake_calls, "released after %d us: %d wakes", release_us[i], mock_wake_calls);
  }
  imp_wait_addr = mock_wait_addr;

  /* a TSC that stands still, goes back, or jumps ahead (the thread was suspended) */
  ps_per_turn = 0;
  measure_barge_spins(0x640, &init, &wake);
  CHECK(init == BARGE_SPIN_MAIN_MAX && wake == BARGE_SPIN_WAKE_MAIN, "a stalled TSC: %d turns", init);
  ps_per_turn = 1000;
  mock_tsc_backwards = 1;
  measure_barge_spins(0x640, &init, &wake);
  CHECK(init == 1, "a TSC that goes back: %d turns", init);
  mock_tsc_backwards = 0;
  CRITICAL_SECTION cs;
  barge_init_cs(&cs);
  barge_enter(&cs, 0x2010);
  hook_cs = &cs;
  hook_yields = 0;
  spin_jump_ps = 1000000000000ll;
  yield_hook = jump_yield_hook;
  imp_wait_addr = giveup_wait_addr;
  mock_waits = 0;
  barge_enter(&cs, 0x640);
  yield_hook = NULL;
  imp_wait_addr = mock_wait_addr;
  CHECK(hook_yields == 100 && mock_waits == 1, "suspended for 1 s at turn 100: %d turns, %d waits", hook_yields, mock_waits);
  barge_leave(&cs);

  /* without a calibrated TSC the section still barges, with the turns as before */
  static const struct { const char *name; int *mock, value; const char *why; } none[] = {
    { "imports=1, barge_cs=1, no QueryPerformanceFrequency", &qpf_ok, 0, "QueryPerformanceFrequency unavailable" },
    { "imports=1, barge_cs=1, a TSC that goes back", &mock_tsc_backwards, 1, "failed to read initial QPC/TSC bracket" },
    { "imports=1, barge_cs=1, no invariant TSC", (int *)&mock_inv_tsc_bit, 0, "no invariant TSC" },
  };
  for (size_t i = 0; i < sizeof none / sizeof *none; i++) {
    reset_qpc_mocks();
    *none[i].mock = none[i].value;
    spin_load(none[i].name, NULL);
    CHECK(!barge_spin_tsc && imp_slots_barge(imp_bodies, imp_barge_cs, 0xff) && strstr(log_cap, none[i].why) &&
          strstr(log_cap, "the game thread spins 2048 turns"), "%s: %llu ticks: %s", none[i].name,
          (unsigned long long)barge_spin_tsc, log_cap);
    measure_barge_spins(imp_main_tid, &init, &wake);
    CHECK(init == BARGE_SPIN_MAIN && wake == BARGE_SPIN_WAKE_MAIN, "%s: %d turns, %d after a wake", none[i].name, init, wake);
  }

  reset_qpc_mocks();
  barge_spin_tsc = 0;
  ini_barge_cs = ini_fast_qpc = NULL;
  barge_tid_reset(0x640);
}

/* ---- the launcher's size (launcher=) ---- */

static long wa_w, wa_h;  /* the work area; 0 for none */
BOOL test_workarea(RECT *r)
{
  if (!wa_w) return 0;
  *r = (RECT){ 0, 25, wa_w, 25 + wa_h };
  return 1;
}
/* launcher_scale's first call at a work area of w x h, asking for `asked` */
static float scale_at(double asked, long w, long h)
{
  launcher_asked = asked;
  launcher_s = 0;
  launcher_logged = 0;
  wa_w = w;
  wa_h = h;
  return launcher_scale(NULL);
}

/* A made-up exe: .text (0x400-0x800) has the launcher's DPI function at 0x440, the getter its call
 * goes to at 0x700, and USER32.dll's imports GetDC (slot 0x2c0) and MonitorFromWindow (0x2c8) */
static _Alignas(16) uint8_t li[0x1000];
#define LI_FN 0x440
#define LI_GETTER 0x700
static void put_rel(int at, int end, int to) { put32(li + at, (uint32_t)(to - end)); }
static void build_launcher_exe(void)
{
  memset(li, 0, sizeof li);
  ((IMAGE_DOS_HEADER *)li)->e_lfanew = 0x40;
  IMAGE_NT_HEADERS64 *nt = (IMAGE_NT_HEADERS64 *)(li + 0x40);
  nt->FileHeader.NumberOfSections = 1;
  nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT] = (IMAGE_DATA_DIRECTORY){ 0x200, 2 * sizeof(IMAGE_IMPORT_DESCRIPTOR) };
  IMAGE_SECTION_HEADER *sec = (IMAGE_SECTION_HEADER *)(nt + 1);
  memcpy(sec->Name, ".text", 6);
  sec->VirtualAddress = 0x400;
  sec->Misc.VirtualSize = 0x400;
  *(IMAGE_IMPORT_DESCRIPTOR *)(li + 0x200) = (IMAGE_IMPORT_DESCRIPTOR){ .OriginalFirstThunk = 0x280, .Name = 0x2f0, .FirstThunk = 0x2c0 };
  uint64_t n0 = 0x300, n1 = 0x320;
  memcpy(li + 0x280, &n0, 8);
  memcpy(li + 0x288, &n1, 8);
  memcpy(li + 0x2f0, "USER32.dll", 11);
  memcpy(li + 0x302, "GetDC", 6);
  memcpy(li + 0x322, "MonitorFromWindow", 18);
  memset(li + 0x400, 0xcc, 0x400);
  uint8_t b[256], m[256];
  int n = sig_parse(SIG_LAUNCHER_DPI, b, m, 256);
  memcpy(li + LI_FN, b, n);
  put_rel(LI_FN + LAUNCHER_GETTER_CALL + 1, LI_FN + LAUNCHER_GETTER_CALL + 5, LI_GETTER);
  memcpy(li + LI_GETTER, "\x48\x8d\x05\x00\x01\x00\x00\xc3", 8);
  memcpy(li + LI_FN + LAUNCHER_MONITOR_CALL, "\xff\x15", 2);
  put_rel(LI_FN + LAUNCHER_MONITOR_CALL + 2, LI_FN + LAUNCHER_MONITOR_CALL + 6, 0x2c8);
}

/* Builds the exe, sets the ini, runs the load (ui_scale_load); 1 when the exe is unchanged */
static int launcher_run(const char *name, const char *enabled, const char *launcher)
{
  static uint8_t before[sizeof li];
  printf("--- %s\n", name);
  build_launcher_exe();
  memcpy(before, li, sizeof li);
  ini_scale = ini_sans = ini_keep = ini_csspin = ini_imports = env_imports = ini_barge_cs = env_barge_cs =
    ini_fast_qpc = env_fast_qpc = NULL;
  ini_enabled = enabled;
  ini_launcher = launcher;
  protects = 0;
  launcher_asked = 0;
  ui_scale_load((uintptr_t)li);
  protect_ok = 1;
  return !memcmp(li, before, sizeof li);
}

/* The real exe's import slot of `name`, as a VA, read from the file (0 when not found) */
static uintptr_t exe_import(const char *path, const char *name)
{
  FILE *f = path ? fopen(path, "rb") : NULL;
  if (!f) return 0;
  fseek(f, 0, SEEK_END);
  long size = ftell(f);
  uint8_t *d = malloc(size);
  int ok = d && !fseek(f, 0, SEEK_SET) && fread(d, 1, size, f) == (size_t)size;
  fclose(f);
  uintptr_t slot = 0;
  if (ok) {
    uint32_t pe, imp;
    uint16_t nsec, optsz;
    uint64_t base;
    memcpy(&pe, d + 0x3c, 4);
    memcpy(&nsec, d + pe + 6, 2);
    memcpy(&optsz, d + pe + 20, 2);
    memcpy(&base, d + pe + 24 + 24, 8);
    memcpy(&imp, d + pe + 24 + 120, 4);
    /* RVA to file offset */
#define OFF(rva) ({ uint32_t r_ = (rva), o_ = 0; for (int i_ = 0; i_ < nsec; i_++) { uint32_t va_, vs_, raw_; \
      memcpy(&vs_, d + pe + 24 + optsz + 40 * i_ + 8, 4); memcpy(&va_, d + pe + 24 + optsz + 40 * i_ + 12, 4); \
      memcpy(&raw_, d + pe + 24 + optsz + 40 * i_ + 20, 4); if (r_ >= va_ && r_ < va_ + vs_) o_ = raw_ + r_ - va_; } o_; })
    for (uint32_t o = OFF(imp); o && !slot; o += 20) {
      uint32_t oft, nm, ft;
      memcpy(&oft, d + o, 4); memcpy(&nm, d + o + 12, 4); memcpy(&ft, d + o + 16, 4);
      if (!nm) break;
      for (uint32_t i = 0; oft; i++) {
        uint64_t t;
        memcpy(&t, d + OFF(oft) + 8 * i, 8);
        if (!t) break;
        if (!(t >> 63) && !strcmp((const char *)d + OFF((uint32_t)t) + 2, name)) { slot = base + ft + 8 * i; break; }
      }
    }
#undef OFF
  }
  free(d);
  return slot;
}

static void test_launcher(void)
{
  printf("--- launcher_scale\n");
  /* 4K at Retina: 3840x2160 Wine pixels, the menu bar and the Dock off; the cap is 2.04 */
  CHECK(scale_at(1.5, 3840, 2110) == 1.5f && scale_at(1.75, 3840, 2110) == 1.75f && scale_at(2, 3840, 2110) == 2.0f,
        "the three values on a 4K work area: %g %g %g", scale_at(1.5, 3840, 2110), scale_at(1.75, 3840, 2110), scale_at(2, 3840, 2110));
  /* a 13" MacBook Air at Retina (1470x956 points, 1838 high without the menu bar): 2 is capped */
  float s = scale_at(2, 2940, 1838);
  CHECK(fabsf(s - 0.95f * 1838 / 976) < 1e-5f, "2 on a 13\" work area: %g, want %g", s, 0.95 * 1838 / 976);
  CHECK(scale_at(1.5, 2940, 1838) == 1.5f, "1.5 fits a 13\" work area");
  s = scale_at(2, 2240, 2110);
  CHECK(fabsf(s - 0.95f * 2240 / 1120) < 1e-5f, "a narrow work area caps by its width: %g", s);
  CHECK(scale_at(2, 1280, 720) == 1.0f, "never below 1");
  CHECK(scale_at(2, 0, 0) == 1.0f, "no work area: 1");
  scale_at(2, 3840, 2110);
  wa_w = 1280; wa_h = 720;
  CHECK(launcher_scale(NULL) == 2.0f && launcher_logged == 1, "the scale is the first call's, logged once");
  launcher_s = 0;

  /* the 12 bytes */
  uint8_t j[LAUNCHER_JUMP_LEN];
  launcher_jump(j, 0x123456789abcdef0ull);
  CHECK(!memcmp(j, "\x48\xb8\xf0\xde\xbc\x9a\x78\x56\x34\x12\xff\xe0", LAUNCHER_JUMP_LEN), "not mov rax,imm64; jmp rax");

  /* the function's checks, on the made-up exe */
  char why[160];
  size_t tlen;
  build_launcher_exe();
  const uint8_t *text = text_of((uintptr_t)li, &tlen);
  uintptr_t tva = (uintptr_t)text, slot = import_slot((uintptr_t)li, "MonitorFromWindow");
  CHECK(text == li + 0x400 && tlen == 0x400 && slot == (uintptr_t)li + 0x2c8, "the made-up exe's .text or slot not found");
  CHECK(import_slot((uintptr_t)li, "GetDC") == (uintptr_t)li + 0x2c0 && !import_slot((uintptr_t)li, "GetDpiForWindow"), "import_slot");
  CHECK(launcher_find(text, tlen, tva, slot, why, sizeof why) == (uintptr_t)li + LI_FN, "the made-up function not found: %s", why);
  memcpy(li + 0x600, li + LI_FN, 0x60);
  CHECK(!launcher_find(text, tlen, tva, slot, why, sizeof why) && strstr(why, "matched 2 times"), "two matches must be refused: %s", why);
  build_launcher_exe();
  li[LI_GETTER + 7] = 0x90;
  CHECK(!launcher_find(text, tlen, tva, slot, why, sizeof why) && strstr(why, "getter"), "a wrong getter must be refused: %s", why);
  build_launcher_exe();
  li[LI_FN + LAUNCHER_MONITOR_CALL + 1] = 0x25;  /* jmp [rip+x], not call */
  CHECK(!launcher_find(text, tlen, tva, slot, why, sizeof why) && strstr(why, "MonitorFromWindow"), "a missing call must be refused: %s", why);
  build_launcher_exe();
  CHECK(!launcher_find(text, tlen, tva, slot - 8, why, sizeof why) && !launcher_find(text, tlen, tva, 0, why, sizeof why),
        "a call through another slot, or no MonitorFromWindow import, must be refused");

  /* the load: off writes nothing; launcher=2 the 12 bytes at the function and nothing else, at
   * enabled=0 too */
  const char *off[][3] = { { "launcher not set", NULL, NULL }, { "launcher=0", NULL, "0" }, { "launcher=abc", NULL, "abc" },
                           { "launcher=3: above 2", NULL, "3" }, { "launcher=0.5: below 1", "0", "0.5" } };
  for (int i = 0; i < 5; i++)
    CHECK(launcher_run(off[i][0], off[i][1], off[i][2]) && !protects && !launcher_asked, "%s: the exe changed", off[i][0]);
  uint8_t want[LAUNCHER_JUMP_LEN];
  launcher_jump(want, (uintptr_t)launcher_scale);
  for (int e = 0; e < 2; e++) {
    CHECK(!launcher_run(e ? "launcher=2" : "launcher=2 at enabled=0", e ? NULL : "0", "2"), "nothing written");
    CHECK(!memcmp(li + LI_FN, want, LAUNCHER_JUMP_LEN) && protects == 2 && launcher_asked == 2 && launcher_rva == LI_FN,
          "not the jump to launcher_scale at the function");
    uint8_t now[sizeof li];
    memcpy(now, li, sizeof li);
    build_launcher_exe();
    memcpy(now + LI_FN, li + LI_FN, LAUNCHER_JUMP_LEN);
    CHECK(!memcmp(now, li, sizeof li), "something besides the function's first 12 bytes changed");
  }
  build_launcher_exe();
  printf("--- launcher=1.75, a second match\n");
  uint8_t before[sizeof li];
  memcpy(li + 0x600, li + LI_FN, 0x60);
  memcpy(before, li, sizeof li);
  ini_launcher = "1.75";
  read_config();
  launcher_install((uintptr_t)li);
  CHECK(!memcmp(before, li, sizeof li), "wrote with two matches");
  protect_ok = 0;
  CHECK(launcher_run("launcher=2, VirtualProtect fails", NULL, "2"), "wrote the function it could not unprotect");

  /* the game's own exe, when there: the function once, its getter's variable and its import slot */
  size_t len = 0;
  uintptr_t xva = 0;
  uint32_t stamp = 0;
  uint8_t *x = load_text(getenv("GW2_EXE"), &len, &xva, &stamp);
  uintptr_t xslot = exe_import(getenv("GW2_EXE"), "MonitorFromWindow");
  if (!x) { printf("(GW2_EXE not set or unreadable: the real launcher function is not checked)\n"); ini_launcher = NULL; return; }
  uintptr_t site = launcher_find(x, len, xva, xslot, why, sizeof why);
  printf("real .text (build %08x): MonitorFromWindow's slot %#lx, the launcher's DPI function %#lx%s%s\n", stamp,
         (unsigned long)xslot, (unsigned long)site, site ? "" : ": ", site ? "" : why);
  CHECK(site, "the launcher's DPI function not found in the real .text: %s", why);
  if (site) {  /* (launcher_find takes one match only, and its call through xslot) */
    CHECK(site >= xva && site + LAUNCHER_MONITOR_CALL + 6 <= xva + len, "the launcher's DPI function is outside .text");
    CHECK(exe_getter(x, len, xva, site + LAUNCHER_GETTER_CALL + 5 + sig_rel32(x + (site - xva) + LAUNCHER_GETTER_CALL + 1)),
          "its first call is not to a getter of a variable in the image");
    CHECK(xslot >= exe_lo && xslot + 8 <= exe_hi && (xslot < xva || xslot >= xva + len), "the import slot is not data of the image");
  }
  free(x);
  ini_launcher = NULL;
}

/* ---- the queue's counting probe (queue_probe=, #551) ---- */

static uint8_t *alloc_page, *alloc_pool;  /* what VirtualAlloc gives next, once: near the game, and anywhere */
static int allocs, frees;
void *test_alloc(void *at, size_t n)
{
  (void)n;
  uint8_t **next = at ? &alloc_page : &alloc_pool;
  void *p = *next;
  *next = NULL;
  if (p) allocs++;
  return p;
}
void test_free(void *at) { (void)at; frees++; }

#define QF_CHECK CHECK
#define QF_YIELD() sched_yield()
#include "queue_fixture.h"

static void *qf_thread(void *arg) { qf_worker((int)(intptr_t)arg); return NULL; }

/* The functions without x86 code, for a Mac's arm64 cc: the same gate, then the same bodies */
static uintptr_t WINAPI qf_c_append(uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d)
{
  CHECK(a == 1 && b == 2 && c == 3 && d == 4, "the append's arguments changed");
  return qf_append_body();
}
static uintptr_t WINAPI qf_c_drain(uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d)
{
  CHECK(a == 1 && b == 2 && c == 3 && d == 4, "the drain's arguments changed");
  return *qf_gate(0) || *qf_gate(1) ? 0 : qf_drain_body();
}

static void qf_run_counts(void)
{
  qf_check_counts();
  pthread_t th[4];
  qf_phases_begin(4, 2000);
  for (int i = 0; i < 4; i++) pthread_create(&th[i], NULL, qf_thread, (void *)(intptr_t)i);
  qf_phases_drain();
  for (int i = 0; i < 4; i++) pthread_join(th[i], NULL);
}

/* The load (ui_scale_load) over the made-up image, the detours' page in the same mapping and the pool
 * as given; 1 when the image is unchanged */
static int queue_load(const char *name, const char *enabled, const char *p_ini, const char *p_env,
                      const char *l_ini, const char *l_env, int page, uint8_t *pool, int fail_at)
{
  static uint8_t before[QF_SIZE];
  printf("--- %s\n", name);
  memcpy(before, qf_image, QF_SIZE);
  ini_scale = ini_sans = ini_keep = ini_csspin = ini_imports = env_imports = ini_barge_cs = env_barge_cs =
    ini_fast_qpc = env_fast_qpc = ini_launcher = NULL;
  ini_enabled = enabled;
  ini_queue_probe = p_ini;
  env_queue_probe = p_env;
  ini_queue_lockfree = l_ini;
  env_queue_lockfree = l_env;
  lockfree_on = probe_on = protects = allocs = frees = 0;
  protect_ok = 1;
  protect_fail_at = fail_at;
  alloc_page = page ? qf_image + QF_SIZE : NULL;
  alloc_pool = pool;
  reset_log_cap();
  ui_scale_load((uintptr_t)qf_image);
  protect_fail_at = 0;
  alloc_page = alloc_pool = NULL;
  ini_queue_probe = env_queue_probe = ini_queue_lockfree = env_queue_lockfree = NULL;
  return !memcmp(before, qf_image, QF_SIZE);
}
static int queue_run(const char *name, const char *enabled, const char *ini, const char *env, int page, int fail_at)
{
  return queue_load(name, enabled, ini, env, NULL, NULL, page, NULL, fail_at) && !probe_on;
}

static void test_queue_probe(void)
{
  int cnt, exec = 0;
  uint8_t *m = MAP_FAILED;
#ifdef __x86_64__
  m = mmap(NULL, QF_SIZE + 0x1000, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON, -1, 0);
  exec = m != MAP_FAILED;
#endif
  if (!exec) m = mmap(NULL, QF_SIZE + 0x1000, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
  CHECK(m != MAP_FAILED, "mmap");
  if (m == MAP_FAILED) return;

  /* the scanner: none, one, two; one byte off; at the end and cut short; a masked byte is any byte */
  static uint8_t t[64];
  const char *sig = "11 22 ?? 44";
  memset(t, 0, sizeof t);
  CHECK(sig_scan(t, sizeof t, sig, &cnt) == -1 && cnt == 0, "no match must be refused, count %d", cnt);
  memcpy(t + 60, "\x11\x22\x99\x44", 4);
  CHECK(sig_scan(t, sizeof t, sig, &cnt) == 60 && cnt == 1, "one match, at the end");
  CHECK(sig_scan(t, 63, sig, &cnt) == -1 && cnt == 0, "a match past the end");
  memcpy(t + 8, "\x11\x22\x00\x44", 4);
  CHECK(sig_scan(t, sizeof t, sig, &cnt) == -1 && cnt == 2, "two matches must be refused, count %d", cnt);
  t[11] = 0x45;
  CHECK(sig_scan(t, sizeof t, sig, &cnt) == 60 && cnt == 1, "one byte off is no match");

  /* off, and every refusal: neither function changes */
  qf_build(m, qf_append_body, qf_drain_body);
  CHECK(queue_run("queue_probe not set", NULL, NULL, NULL, 1, 0) && strstr(log_cap, "queue probe: off"), "wrote");
  CHECK(queue_run("queue_probe=0", NULL, "0", NULL, 1, 0) && !protects, "wrote");
  CHECK(queue_run("queue_probe=yes", NULL, "yes", NULL, 1, 0) && strstr(log_cap, "is not 0 or 1"), "wrote");
  CHECK(queue_run("queue_probe=1 in the ini, 0 in the environment", NULL, "1", "0", 1, 0), "wrote");
  CHECK(queue_run("no memory near the game", NULL, "1", NULL, 0, 0) && strstr(log_cap, "no memory near"), "wrote");
  static const char *const why[] = { "cannot make the detours executable", "cannot unprotect the append", "cannot unprotect the drain" };
  for (int i = 0; i < 3; i++)
    CHECK(queue_run(why[i], NULL, "1", NULL, 1, i + 1) && strstr(log_cap, why[i]) && protects == (i < 2 ? i + 1 : 4) &&
          allocs == 1 && frees == 1, "wrote, kept the page or left the append writable (%d protects)", protects);
  static const struct { const char *name; int at, copy; const char *want; } bad[] = {
    { "no append", QF_APPEND, 0, "append's pattern matched 0 times and the drain's 1" },
    { "no drain", QF_DRAIN, 0, "append's pattern matched 1 times and the drain's 0" },
    { "two appends", QF_APPEND, 1, "append's pattern matched 2 times and the drain's 1" },
    { "two drains", QF_DRAIN, 1, "append's pattern matched 1 times and the drain's 2" },
  };
  for (int i = 0; i < 4; i++) {
    qf_build(m, qf_append_body, qf_drain_body);
    if (bad[i].copy) memcpy(m + 0x1800, m + bad[i].at, 0x80);
    else m[bad[i].at] ^= 0xff;
    CHECK(queue_run(bad[i].name, NULL, "1", NULL, 1, 0) && strstr(log_cap, bad[i].want) && !allocs, "wrote, or not why");
  }
  qf_build(m, qf_append_body, qf_drain_body);
  qf_rel(QF_DRAIN + QUEUE_GATE2_INSN + 2, QF_DRAIN + QUEUE_GATE2_INSN + 7, QF_SIZE);
  CHECK(queue_run("a gate variable outside the image", NULL, "1", NULL, 1, 0) && strstr(log_cap, "gate variable 2"), "wrote");

  /* on, at enabled=0 too: the two jumps, and nothing else */
  for (int e = 0; e < 2; e++) {
    static uint8_t want[QF_SIZE];
    qf_build(m, qf_append_body, qf_drain_body);
    CHECK(!queue_run(e ? "GW2_UI_SCALE_QUEUE_PROBE=1" : "queue_probe=1 at enabled=0", e ? NULL : "0", e ? "0" : "1",
                     e ? "1" : NULL, 1, 0) && probe_on, "not installed");
    CHECK(protects == 5 && !frees && strstr(log_cap, "queue probe: on"), "%d protects", protects);
    memcpy(want, m, QF_SIZE);
    qf_build(m, qf_append_body, qf_drain_body);
    memcpy(m + QF_APPEND, want + QF_APPEND, QUEUE_APPEND_LEN);
    memcpy(m + QF_DRAIN, want + QF_DRAIN, QUEUE_DRAIN_LEN);
    CHECK(!memcmp(m, want, QF_SIZE), "something besides the two jumps changed");
    CHECK(m[QF_APPEND] == 0xe9 && m[QF_DRAIN] == 0xe9 && m + QF_APPEND + 5 + sig_rel32(m + QF_APPEND + 1) == m + QF_SIZE &&
          m + QF_DRAIN + 5 + sig_rel32(m + QF_DRAIN + 1) == m + QF_SIZE + QUEUE_JUMP, "the jumps' targets");
  }

  /* the counts, through the detours alone, then through the written code where it can run */
  queue_fn tramp[2] = { probe_append_orig, probe_drain_orig };
  printf("--- the queue probe's counts\n");
  probe_append_orig = qf_c_append;
  probe_drain_orig = qf_c_drain;
  qf_append = probe_append;
  qf_drain = probe_drain;
  qf_run_counts();
  probe_append_orig = tramp[0];
  probe_drain_orig = tramp[1];
  if (exec) {
    printf("--- the same through the jumps and the trampolines\n");
    qf_append = (queue_fn)(uintptr_t)(m + QF_APPEND);
    qf_drain = (queue_fn)(uintptr_t)(m + QF_DRAIN);
    qf_run_counts();
  } else printf("(not x86-64: the written code isn't run here, stress.c's probe mode runs it)\n");
  reset_log_cap();
  ui_scale_stop();
  CHECK(strstr(log_cap, "queue probe, at exit: ") && strstr(log_cap, " 2000 drains, 1600 with entries, 2000 more calls gated"),
        "the summary: %s", log_cap);
  probe_on = 0;
  reset_log_cap();
  ui_scale_stop();
  CHECK(!log_cap_len, "a summary though the probe is off");
  munmap(m, QF_SIZE + 0x1000);

  /* the game's own .text, when there */
  size_t len = 0;
  uintptr_t xva = 0;
  uint32_t stamp = 0;
  uint8_t *x = load_text(getenv("GW2_EXE"), &len, &xva, &stamp);
  if (!x) { printf("(GW2_EXE not set or unreadable: the queue's patterns are not checked)\n"); return; }
  queue_sites_t s;
  char no[160] = "";
  int ok = queue_find(x, len, (uintptr_t)x + len, (uintptr_t)x + 0x4000000, &s, no, sizeof no);
  CHECK(ok, "the queue's functions not found in the real .text: %s", no);
  if (ok) {
    /* (each right after the padding between two functions) */
    CHECK(((const uint8_t *)s.append)[-1] == 0xcc && ((const uint8_t *)s.drain)[-1] == 0xcc && s.gate[0] != s.gate[1],
          "a pattern matched inside a function");
    printf("real .text (build %08x): the append's and the drain's patterns matched once each\n", stamp);
  }
  free(x);
}

/* ---- the queue's lock-free pool (queue_lockfree=, #555) ---- */

static pthread_mutex_t lff_mu;
#define LFF_LOCK()   pthread_mutex_lock(&lff_mu)
#define LFF_UNLOCK() pthread_mutex_unlock(&lff_mu)
#include "lockfree_fixture.h"

static _Alignas(128) uint8_t lf_pool[LOCKFREE_CAP * sizeof(queue_slot_t)];
static int lf_exec;

/* The functions without x86 code, for a Mac's arm64 cc: the image's lock, then the same bodies */
static uintptr_t WINAPI lff_c_append(uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d)
{
  (void)a; (void)b; (void)c; (void)d;
  void *guard;
  lff_enter(&guard, qf_image + LFF_CS);
  return lff_append_body();
}
static uintptr_t WINAPI lff_c_drain(uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d)
{
  (void)a; (void)b; (void)c; (void)d;
  if (lff_closed()) return 0;
  void *guard;
  lff_enter(&guard, qf_image + LFF_CS);
  return lff_drain_body();
}

static int lf_probe;  /* queue_probe= in the ini beside it */
static int lf_run(const char *name, const char *enabled, const char *ini, const char *env, int page, int pool, int fail_at)
{
  return queue_load(name, enabled, lf_probe ? "1" : NULL, NULL, ini, env, page, pool ? lf_pool : NULL, fail_at) && !lockfree_on;
}
static int lf_refused(const char *name, const char *why)
{
  int ok = lf_run(name, NULL, "1", NULL, 1, 1, 0) && strstr(log_cap, why) && strstr(log_cap, "neither function changed") && !allocs;
  if (!ok) printf("  want \"%s\"\n", why);
  return ok;
}

/* The held-back stores: what a caller still has to do while the drain waits */
static uintptr_t held;
static uint32_t held_op;  /* (its number too, or 3 for op 0) */
static int held_at, sleeps;
static void lf_finish_held(void)
{
  if (++sleeps == held_at) lff_finish(held, held_op, held_op ? held_op : 3);
  if (sleeps > 100000) { printf("FAIL the drain waits for a slot nobody fills\n"); exit(1); }
}

static uintptr_t lf_next;
static void lf_append_inside(void) { if (lff_ran == 3) lff_put(1, lf_next); }
static void lf_nested(void) { LONG64 n = lff_ran; lff_drain(); CHECK(lff_ran == n, "a nested drain ran entries"); }
static LONG64 lf_close_after;
static void lf_close(void) { if (lff_ran == lf_close_after) *qf_gate(1) = 1; }
static void lf_close_first(void) { lff_before = NULL; *qf_gate(0) = 1; }
static uintptr_t WINAPI lf_no_list(uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d)
{
  static lff_node_t n;
  (void)a; (void)b; (void)c; (void)d;
  return (uintptr_t)&n;
}

static void *lff_thread(void *arg) { lff_worker((int)(intptr_t)arg); return NULL; }
static int lf_phases_max;
static int lf_more(int p) { return p <= lf_phases_max; }
static void lf_threads(int mode, int phases)
{
  pthread_t th[4];
  lff_phases_begin(mode, 4);
  lf_phases_max = phases;
  for (int i = 0; i < 4; i++) pthread_create(&th[i], NULL, lff_thread, (void *)(intptr_t)(i + 1));
  int n = lff_phases_drain(lf_more);
  for (int i = 0; i < 4; i++) pthread_join(th[i], NULL);
  printf("  %d phases, %lld entries, %lld spilled, %lld waits, %lld aborted\n", n, (long long)lff_ran, (long long)lff_spilled,
         (long long)lockfree.waits, (long long)lockfree.aborted);
}

/* What the pool does, through qf_append and qf_drain */
static void lf_behaviour(void)
{
  const uint32_t cap = lockfree.cap;

  /* batches in append order, the pool first and the rest from the list, exactly the entries of each */
  const uint32_t batch[] = { 0, 1, cap - 1, cap, cap + 1, 2 * cap };
  uintptr_t s = 0;
  LONG64 spilled = 0;
  lff_reset();
  for (int i = 0; i < 6; i++) {
    *qf_gate(i & 1) = 1;
    for (uint32_t k = 0; k < batch[i]; k++) lff_put(1, ++s);
    if (batch[i] > cap) spilled += batch[i] - cap;
    lff_drain();
    CHECK(lockfree.drains == i && lockfree_left() == (batch[i] < cap ? batch[i] : cap), "a gated drain ran");
    *qf_gate(i & 1) = 0;
    lff_drain();
    CHECK(lff_clean((LONG64)s) && lff_spilled == spilled && lockfree.drains == i + 1, "a batch of %u", batch[i]);
  }
  CHECK(lockfree.largest == 2 * (LONG64)cap && !lockfree.waits && !lockfree.aborted, "largest %lld", (long long)lockfree.largest);

  /* a gate closed after 10 entries, and right after the pool's last one: the rest waits, in order */
  for (int last = 0; last < 2; last++) {
    lff_reset();
    for (s = 1; s <= cap + 5; s++) lff_put(1, s);
    lf_close_after = last ? cap : 10;
    lff_after = lf_close;
    lff_drain();
    CHECK(lff_ran == lf_close_after && lockfree.head == lf_close_after && lockfree.tail >= cap && lockfree.aborted == 1 &&
          lockfree_listed() && !lockfree.draining && !lff_depth, "not stopped where the gate closed");
    for (int k = 0; k < 3; k++) lff_put(1, s++);  /* behind the rest */
    *qf_gate(1) = 0;
    lff_drain();
    CHECK(lff_clean(cap + 8) && lockfree.aborted == 1, "the rest after the gate");
  }

  /* closed between the drain's look and the entry's own: the entry appends itself again, at the end */
  lff_reset();
  for (s = 1; s <= 4; s++) lff_put(1, s);
  lff_any_order = 1;
  lff_before = lf_close_first;
  lff_drain();
  CHECK(!lff_ran && lockfree.head == 1 && lockfree.tail == 5, "the entry in flight");
  *qf_gate(0) = 0;
  lff_drain();
  CHECK(lff_clean(4) && lff_seen[0] == 2 && lff_seen[2] == 4 && lff_seen[3] == 1, "the entry in flight goes last");

  /* a drain and an append from inside an entry */
  lff_reset();
  for (s = 1; s <= 5; s++) lff_put(1, s);
  lff_after = lf_nested;
  lff_drain();
  CHECK(lff_clean(5) && lockfree.drains == 1, "nested drains");
  for (int full = 0; full < 2; full++) {
    lff_reset();
    for (s = 1; s <= (full ? cap : 5); s++) lff_put(1, s);
    lf_next = s;
    lff_after = lf_append_inside;
    lff_drain();
    CHECK(lff_clean((LONG64)s) && lff_spilled == full, "an append from inside an entry");
  }

  /* the last store held back, for each op, by a few pauses, a switch or some sleep */
  for (uint32_t op = 0; op < 3; op++)
    for (int turns = 1; turns < 400; turns = turns * 3 + 1) {
      lff_reset();
      lff_any_order = 1;
      held_op = op;
      held_at = turns;
      sleeps = 0;
      held = qf_append(0, 0, 0, 0);
      lff_fill(held, op, 1, op ? op : 3);
      yield_hook = switch_hook = sleep_hook = lf_finish_held;
      lff_drain();
      yield_hook = switch_hook = sleep_hook = NULL;
      CHECK(sleeps == turns && lff_clean(1) && lockfree.waits == 1, "op %u finished after %d turns: %d turns, %lld waits", op,
            turns, sleeps, (long long)lockfree.waits);
    }
  /* a real value like the marker: taken after a second, and said once */
  lff_reset();
  reset_log_cap();
  for (int i = 0; i < 2; i++) {
    uintptr_t e = qf_append(0, 0, 0, 0);
    lff_fill(e, 0, 1, 3);
  }
  lff_any_order = 1;
  printf("(two bad entries are meant to be next)\n");
  sleeps = held_at = 0;
  sleep_hook = lf_finish_held;
  lff_drain();
  sleep_hook = NULL;
  CHECK(lff_ran == 2 && lockfree.waits == 2 && lockfree.stuck_logged && strstr(log_cap, "a real value can equal the marker") &&
        !strstr(strstr(log_cap, "not filled") + 1, "not filled"), "a value like the marker");
  /* an op 1 later than that is still waited for */
  lff_reset();
  held = qf_append(0, 0, 0, 0);
  held_op = 1;
  held_at = 3000;
  sleeps = 0;
  lff_fill(held, 1, 1, 1);
  sleep_hook = lf_finish_held;
  lff_drain();
  sleep_hook = NULL;
  CHECK(lff_clean(1) && lockfree.waits == 1 && strstr(log_cap, "still waiting"), "an op 1 after 3 s");

  /* a drain empties a full pool while an append waits for the lock: the entry belongs in the pool */
  lff_reset();
  for (s = 1; s <= cap; s++) lff_put(1, s);
  lff_in_enter = lff_drain;
  uintptr_t e = lff_put(1, s);
  CHECK(e == (uintptr_t)lockfree.pool && !lff_spilled && lff_ran == cap && lockfree.tail == 1, "a late append into a reset pool");
  sleeps = held_at = 0;
  sleep_hook = lf_finish_held;
  lff_put(1, s + 1);
  lff_drain();
  sleep_hook = NULL;
  CHECK(lff_clean(cap + 2) && !lockfree.waits, "after the late append");

  /* a gate that stays closed: tail stays at cap and can't wrap */
  lff_reset();
  queue_fn listed = lockfree.append_orig;
  lockfree.append_orig = lf_no_list;
  *qf_gate(0) = 1;
  uint32_t most = 0;
  for (int i = 0; i < 1 << 20; i++) {
    qf_append(0, 0, 0, 0);
    if (lockfree.tail > most) most = lockfree.tail;
  }
  CHECK(most <= cap + 1 && lockfree.spilled == (1 << 20) - (LONG64)cap, "tail %u, spilled %lld", most, (long long)lockfree.spilled);
  lockfree.append_orig = listed;

  /* threads: as the game has them, with overflow and closing gates, and with drains during fills */
  lf_threads(LFF_JOINED, 400);
  lf_threads(LFF_LATE, 400);
  lockfree.cap = 512;
  lf_threads(LFF_OVERFLOW, 400);
  lockfree.cap = cap;
}

static void test_queue_lockfree(void)
{
  uint8_t *m = MAP_FAILED;
#ifdef __x86_64__
  m = mmap(NULL, QF_SIZE + 0x1000, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON, -1, 0);
  lf_exec = m != MAP_FAILED;
#endif
  if (!lf_exec) m = mmap(NULL, QF_SIZE + 0x1000, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
  CHECK(m != MAP_FAILED, "mmap");
  if (m == MAP_FAILED) return;
  pthread_mutexattr_t rec;
  pthread_mutexattr_init(&rec);
  pthread_mutexattr_settype(&rec, PTHREAD_MUTEX_RECURSIVE);
  pthread_mutex_init(&lff_mu, &rec);

  /* off */
  lff_build(m);
  CHECK(lf_run("queue_lockfree not set", NULL, NULL, NULL, 1, 1, 0) && strstr(log_cap, "queue lockfree: off") && !allocs, "wrote");
  CHECK(lf_run("queue_lockfree=yes", NULL, "yes", NULL, 1, 1, 0) && strstr(log_cap, "queue_lockfree=yes is not 0 or 1"), "wrote");
  CHECK(lf_run("queue_lockfree=1 in the ini, 0 in the environment", NULL, "1", "0", 1, 1, 0), "wrote");

  /* every refusal: the image is as it was, and the log says why */
  CHECK(lf_run("no memory near the game", NULL, "1", NULL, 0, 1, 0) && strstr(log_cap, "queue lockfree: no memory near") &&
        allocs == frees, "wrote, or kept the pool");
  CHECK(lf_run("no memory for the pool", NULL, "1", NULL, 1, 0, 0) && strstr(log_cap, "queue lockfree: no memory for the pool") &&
        !allocs, "wrote");
  static const char *const why[] = { "cannot make the detours executable", "cannot unprotect the append", "cannot unprotect the drain" };
  for (int i = 0; i < 3; i++)
    CHECK(lf_run(why[i], NULL, "1", NULL, 1, 1, i + 1) && strstr(log_cap, why[i]) && protects == (i < 2 ? i + 1 : 4) &&
          allocs == 2 && frees == 2, "wrote, kept memory or left the append writable (%d protects)", protects);
  static const struct { int at, copy; const char *want; } sig[] = {
    { QF_APPEND, 0, "append's pattern matched 0 times and the drain's 1" }, { QF_DRAIN, 0, "append's pattern matched 1 times and the drain's 0" },
    { QF_APPEND, 1, "append's pattern matched 2 times and the drain's 1" }, { QF_DRAIN, 1, "append's pattern matched 1 times and the drain's 2" },
  };
  for (int i = 0; i < 4; i++) {
    lff_build(m);
    if (sig[i].copy) memcpy(m + 0x1800, m + sig[i].at, 0x80);
    else m[sig[i].at] ^= 0xff;
    CHECK(lf_refused("a pattern's count", sig[i].want), "wrote, or not why");
  }
  /* each body's last byte */
  static const char *const body[QB_N] = { "the drain is not", "the append is not", "op 0's function is not", "the end of op 0's function is not", "ops 1 and 2's function is not" };
  for (int b = 0; b < QB_N; b++) {
    lff_build(m);
    m[lff_body(b) + queue_bodies[b].len - 1] ^= 1;
    CHECK(lf_refused("a changed byte in a body", body[b]), "wrote, or not why");
  }
  /* each displacement alone leads somewhere else: another place disagrees, or the code there is unknown */
  for (int r = 0; r < QUEUE_NREFS; r++) {
    const queue_ref_t *f = &queue_refs[r];
    int at = lff_body(f->body) + f->disp;
    lff_build(m);
    put32(m + at, (uint32_t)sig_rel32(m + at) + 8);
    CHECK(lf_refused("a displacement off", f->what == QT_OP0 || f->what == QT_OP12 ? "is not the code I know" : "than the code before it"),
          "reference %d: wrote, or not why", r);
  }
  /* all of a target's displacements agree, but on a place it can't be */
  for (int t = 0; t < QT_APPEND; t++)
    for (int far = 0; far < 2; far++) {
      lff_build(m);
      int to = far ? QF_SIZE + 0x100000 : t >= QT_CODE ? QF_GATE1 : lff_target[t] + 1;  /* (a variable, or unaligned) */
      for (int r = 0; r < QUEUE_NREFS; r++) {
        int at = lff_body(queue_refs[r].body) + queue_refs[r].disp;
        if (queue_refs[r].what == t) qf_rel(at, at + 4 + queue_refs[r].imm, to + queue_refs[r].add);
      }
      CHECK(lf_refused("a target in the wrong place", "is not in the game's"), "target %d: wrote, or not why", t);
    }
  /* a third caller, by a call and by a jump */
  for (int i = 0; i < 2; i++) {
    lff_build(m);
    m[0x1900] = 0xe8 + i;
    qf_rel(0x1901, 0x1905, QF_APPEND);
    CHECK(lf_refused("a third caller of the append", "2 of the append's two callers found, and 1 others"), "wrote, or not why");
  }
  /* already in use */
  for (int i = 0; i < 3; i++) {
    lff_build(m);
    if (i < 2) *qf_gate(i) = 1;
    else *lff_first(LFF_LIST) = 0x1000;
    CHECK(lf_refused(i < 2 ? "a closed gate at the start" : "an entry at the start", "already in use"), "wrote, or not why");
  }

  /* with the probe: it goes in when the pool can't, and stays out beside it */
  lf_probe = 1;
  lff_build(m);
  m[LFF_OP12 + 0x60] ^= 1;
  CHECK(!lf_run("refused, with queue_probe=1", NULL, "1", NULL, 1, 1, 0) && !lockfree_on && probe_on &&
        strstr(log_cap, "ops 1 and 2's function is not") && strstr(log_cap, "queue probe: on"), "the probe didn't take over");
  lff_build(m);
  CHECK(!lf_run("both on", NULL, "1", NULL, 1, 1, 0) && lockfree_on && !probe_on &&
        strstr(log_cap, "queue probe: off, the lock-free pool has"), "the probe is in too");
  lf_probe = 0;

  /* on, at enabled=0 too: the two jumps, and nothing else */
  for (int e = 0; e < 2; e++) {
    static uint8_t want[QF_SIZE];
    lff_build(m);
    CHECK(!lf_run(e ? "GW2_UI_SCALE_QUEUE_LOCKFREE=1" : "queue_lockfree=1 at enabled=0", e ? NULL : "0", e ? "0" : "1",
                  e ? "1" : NULL, 1, 1, 0) && lockfree_on, "not installed");
    CHECK(protects == 5 && allocs == 2 && !frees && strstr(log_cap, "queue lockfree: on, 16384 slots of 128 bytes"), "%d protects", protects);
    memcpy(want, m, QF_SIZE);
    lff_build(m);
    memcpy(m + QF_APPEND, want + QF_APPEND, QUEUE_APPEND_LEN);
    memcpy(m + QF_DRAIN, want + QF_DRAIN, QUEUE_DRAIN_LEN);
    CHECK(!memcmp(m, want, QF_SIZE), "something besides the two jumps changed");
    CHECK(m[QF_APPEND] == 0xe9 && m[QF_DRAIN] == 0xe9, "no jumps");
  }
  CHECK(!((uintptr_t)&lockfree.tail & 127) && !((uintptr_t)&lockfree.head & 127) && !((uintptr_t)&lockfree.pool & 127) &&
        !((uintptr_t)lockfree.pool & 127) && sizeof *lockfree.pool == 128, "cache lines");

  /* what it does: my functions alone, then through the written code where it can run */
  queue_fn tramp[2] = { lockfree.append_orig, lockfree.drain_orig };
  void *(WINAPI *enter)(void **, void *) = lockfree.enter;
  printf("--- the pool\n");
  qf_append = (queue_fn)(uintptr_t)lockfree_append;
  qf_drain = (queue_fn)(uintptr_t)lockfree_drain;
  lockfree.append_orig = lff_c_append;
  lockfree.drain_orig = lff_c_drain;
  lockfree.enter = lff_enter;
  lockfree.leave = lff_leave;
  void (WINAPI *op0)(uintptr_t, uintptr_t, uintptr_t, const void *, const void *) = lockfree.op0;
  void (WINAPI *op12)(uintptr_t, uintptr_t, uint32_t) = lockfree.op12;
  lockfree.op0 = lff_op0;
  lockfree.op12 = lff_op12;
  lf_behaviour();
  if (lf_exec) {
    printf("--- the same through the jumps, the trampolines and the image's functions\n");
    qf_append = (queue_fn)(uintptr_t)(m + QF_APPEND);
    qf_drain = (queue_fn)(uintptr_t)(m + QF_DRAIN);
    lockfree.append_orig = tramp[0];
    lockfree.drain_orig = tramp[1];
    lockfree.enter = enter;
    lockfree.leave = (void (WINAPI *)(void *))(uintptr_t)(m + LFF_LEAVE);
    lockfree.op0 = op0;
    lockfree.op12 = op12;
    lf_behaviour();
  } else printf("(not x86-64: the written code isn't run here, stress.c's queue mode runs it)\n");

  /* the summary, with entries left in the pool and in the list */
  lff_reset();
  for (uintptr_t s = 1; s <= LOCKFREE_CAP + 2; s++) lff_put(1, s);
  lff_drain();
  *qf_gate(0) = 1;
  for (uintptr_t s = 1; s <= LOCKFREE_CAP + 1; s++) lff_put(1, s);
  reset_log_cap();
  ui_scale_stop();
  CHECK(strstr(log_cap, "queue lockfree, at exit: appends 32771, drains 1, largest batch 16386, spilled 3, waits 0, aborted 0, "
                        "left 16384 and more in the game's list"), "the summary: %s", log_cap);
  lockfree_on = 0;
  lockfree_bodies = queue_bodies;
  munmap(m, QF_SIZE + 0x1000);

  /* the game's own .text, when there: the patterns, the four functions' hashes and every reference */
  size_t len = 0;
  uintptr_t xva = 0;
  uint32_t stamp = 0;
  uint8_t *x = load_text(getenv("GW2_EXE"), &len, &xva, &stamp);
  if (!x) { printf("(GW2_EXE not set or unreadable: the queue's functions are not checked)\n"); return; }
  queue_sites_t sites;
  uintptr_t at[QT_N];
  char no[160] = "";
  int ok = lockfree_find(x, len, (uintptr_t)x, (uintptr_t)x + 0x4000000, queue_bodies, &sites, at, no, sizeof no);
  CHECK(ok, "the real .text: %s", no);
  if (ok) printf("real .text (build %08x): the four functions are the ones I know, with two callers of the append\n", stamp);
  free(x);
}

int main(void)
{
  const float larger = 18.0f / 22.0f;

  build(2, larger);
  CHECK(run("default: scale 1.75, sans=cronos") == APPLY_OK, "not applied");
  CHECK(fabs(new_scale - 30.0 / 18) < 1e-9, "new scale %f, want 30/18", new_scale);
  CHECK(took(0, 2, 0), "font 0 should take font 2 step 0 (33/30, the strike nearest 31.5, ties down)");
  CHECK(took(1, 11, 1) && took(3, 11, 1), "UI sans cap 13 -> Cronos cap 18 (font 11 step 1)");
  CHECK(took(6, 11, 0), "UI sans cap 12 -> Cronos cap 16 (font 11 step 0)");
  CHECK(took(4, 12, 1), "UI sans italic cap 13 -> Cronos italic cap 18 (font 12 step 1)");
  CHECK(took(5, 11, 1), "Cronos cap 13 -> cap 18");
  CHECK(took(2, 7, 2) && took(9, 7, 2), "Cronos cap 24 -> the largest, cap 29 (font 7 step 2)");
  CHECK(untouched(7) && untouched(8), "cap 29 has no larger strike: kept");
  CHECK(took(11, 7, 1) && took(12, 8, 1) && took(10, 8, 2) && took(13, 8, 2), "cap 20/20/24/23 donors");
  CHECK(npatches == 12 * (int)NFIELDS, "%d patches", npatches);
  for (int s = 0; s < 2; s++)
    for (int e = 0; e < 14; e++) CHECK(f32(0, s, e, 0x10) == name_of(s, e), "step %d font %d changed", s, e);
  CHECK(f32(1, 2, 0, 8) == 23 + 4, "another family changed");
  CHECK(still_applied(), "not seen as applied");
  put32(ents[0][2][3] + 8, 18);  /* the game reloads one value in place */
  CHECK(!still_applied(), "a reverted value went unnoticed");

  build(2, larger); ini_sans = "keep";
  CHECK(run("sans=keep") == APPLY_OK && untouched(1) && untouched(3) && untouched(4) && untouched(6) && took(5, 11, 1),
        "sans=keep remapped the UI sans or skipped Cronos");

  build(2, larger); ini_keep = "6, 3,x,0,40";  /* 0 (sets the scale) and 40 are not keepable */
  CHECK(run("keep=6,3") == APPLY_OK && untouched(6) && untouched(3) && took(1, 11, 1) && took(0, 2, 0),
        "keep= did not keep fonts 6 and 3 only");

  build(2, larger); ini_scale = "2";
  CHECK(run("scale 2.0") == APPLY_OK && took(0, 7, 0) && fabs(new_scale - 37.0 / 18) < 1e-9,
        "scale 2 should give font 7 step 0 (37), got %f", new_scale);

  build(2, larger); g_w = 1571; g_h = 883;  /* 1920x1080: the floor allows 1.405 */
  CHECK(run("1080p: the 1024x768 floor") == APPLY_OK && took(0, 11, 0) && fabs(new_scale - 24.0 / 18) < 1e-9,
        "1080p should give font 11 step 0 (24), got %f", new_scale);

  build(2, 1.0f); g_w = 1024; g_h = 768; screen_w = 1024; screen_h = 768;  /* nothing above Larger fits */
  CHECK(run("1024x768: no strike fits") == APPLY_FAIL && untouched(0), "wrote");

  build(2, 1.0f); g_w = 1024; g_h = 768;  /* every start so far: fonts loaded, not laid out yet */
  CHECK(run("before the first layout: the screen's floor") == APPLY_OK && took(0, 2, 0), "not applied");

  build(2, 18.0f / 20.0f);  /* size already Larger, scale still Large's */
  CHECK(run("game mid-update") == APPLY_RETRY && untouched(0), "wrote");

  build(0, 1.0f);
  CHECK(run("Normal selected, laid out") == APPLY_OK && took(0, 2, 0), "not applied");

  build(0, 1.0f); g_w = 1024; g_h = 768;  /* 15:23: a start at Normal, before the first layout */
  CHECK(run("start at Normal, not laid out: the screen's floor") == APPLY_OK && took(0, 2, 0) &&
        fabs(new_scale - 30.0 / 18) < 1e-9, "not applied");

  build(1, 1.0f); g_w = 1024; g_h = 768;  /* a start at Large, before the first layout */
  CHECK(run("start at Large, not laid out") == APPLY_OK && took(0, 2, 0), "not applied");

  build(-1, 1.0f); g_w = 1024; g_h = 768;  /* a start at Small, before the first layout */
  CHECK(run("start at Small, not laid out") == APPLY_OK && took(0, 2, 0), "not applied");

  build(-1, 1.0f / 0.9f);
  CHECK(run("Small selected") == APPLY_OK && took(0, 2, 0), "not applied");

  build(2, larger); put32(ents[0][1][4] + 4, 19);
  CHECK(run("the font table differs (game update)") == APPLY_FAIL && untouched(0), "wrote");

  build(2, 18.0f / 27.0f); put32(fc + FC_FAMILY, 1);  /* its fake font 0 at Larger: 27/18 */
  CHECK(run("another language's family") == APPLY_FAIL && untouched(0), "wrote");

  build(1, 18.0f / 20.0f); put32(fc + FC_FAMILY, 3);  /* no steps: GetScale falls back to family 0 */
  CHECK(run("family without steps, Large") == APPLY_OK && took(0, 2, 0), "not applied");

  build(2, larger); ini_enabled = "0";
  CHECK(run("enabled=0: observe, write nothing") == APPLY_OK && untouched(0) && npatches == 0, "wrote");

  build(2, larger); vtab[0] = 0;
  CHECK(run("wrong vtable") == APPLY_FAIL && untouched(0), "wrote");

  build(2, larger); put32(fams[3] + 0x14, 2); putp(fams[3] + 8, (uintptr_t)steps[0]);
  CHECK(run("a family with 2 steps") == APPLY_FAIL && untouched(0), "wrote");

  build(2, larger); put32(ents[5][1][7] + 8, 300);
  CHECK(run("a height above 255") == APPLY_FAIL && untouched(0), "wrote");

  build(2, larger); putp(steps[1][2] + 8, 0);
  CHECK(run("a missing font array") == APPLY_FAIL && untouched(0), "wrote");

  build(2, larger); ini_scale = "abc";
  CHECK(run("bad scale value: default") == APPLY_OK && took(0, 2, 0), "not applied");

  build(2, larger);
  table_t t1, t2; char why[160];
  read_table(&t1, 1, why, sizeof why);
  static uint8_t moved[14][24];
  memcpy(moved, ents[1][2], sizeof moved);
  putp(steps[1][2] + 8, (uintptr_t)moved);
  read_table(&t2, 1, why, sizeof why);
  CHECK(table_sig(&t1) != table_sig(&t2), "a reload went unnoticed");

  test_cinema();
  test_csspin();
  test_imports();
  test_barge_cs(0);
  test_barge_cs(SPIN_TSC);
  test_barge_cs_game_tid();
  test_barge_cs_prio_reads();
  test_fast_qpc();
  test_barge_cs_timed_spin();
  test_launcher();
  test_queue_probe();
  test_queue_lockfree();

  printf("%s (%d failure%s)\n", failures ? "FAILED" : "ok", failures, failures == 1 ? "" : "s");
  return failures != 0;
}
