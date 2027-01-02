/* A sharp "Largest" Interface Size for GW2 (docs/research/ui-scale-2026-10-28.md).
 *
 * GW2's interface scale is a ratio of font heights: GetScale() = height(current size step,
 * font 0) / height(Normal, font 0), and the layout divides the screen by it. The font data has
 * three steps (Normal, Large, Larger), and each font of each step names its own pre-rendered
 * glyph files: a size number alone draws no larger glyph. So this remaps: every font of the
 * Larger step borrows the files and sizes of a larger font of the same face found elsewhere in
 * the table (another font, or another step), about new scale / old scale times its cap height.
 * Font 0's donor sets the new layout scale. The small UI sans has no file above Larger's; it
 * borrows the Cronos face (sans=cronos) or keeps its own (sans=keep). One code detour (cinema=1,
 * 2026-11-04) makes the story cinematics' own text use its font's pixel size. One import patch
 * (csspin=, off by default, 2026-11-11) gives the game's critical sections a spin count. Eight
 * more (imports=, off by default, 2026-11-29, docs/adr/0029) point the game's calls of eight small
 * kernel32 functions at x86 bodies in imports.S. One more code patch (launcher=, off by default,
 * 2026-12-03, docs/adr/0035) makes the launcher's DPI function return a set scale. Nothing else is
 * written: no other code, no file of the game, no pref. With enabled=0 the eight import slots and
 * the launcher's scale are all it does (docs/adr/0030). The counting probe (queue_probe=, off by
 * default, 2026-12-23, docs/adr/0041) is the one exception to all of the above: two more jumps, at
 * enabled=0 too, around two of the game's functions that still run as they are. The lock-free pool
 * (queue_lockfree=, off by default, 2026-12-23, docs/adr/0043) takes the same two jumps instead and
 * replaces what the two functions do.
 *
 * Every check passes before anything is written, or nothing is written. The table is watched
 * for reloads (a language change) and patched again. gw2-ui-scale.ini next to the DLL sets the
 * target; gw2-ui-scale.log next to it records every decision. */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <math.h>
#include "sigs.h"
#include "ui_scale.h"

#define LAUNCHER_MAX  2.0    /* the largest launcher= (the app offers 1.5, 1.75 and 2) */
#define DEFAULT_SCALE 1.75   /* Larger's target scale (my pick, 2026-10-28); the font-0 strikes give 30/18 = 1.67 */
#define NSTEPS        3      /* size steps in the font data (measured 2026-10-28) */
#define LARGER        2      /* the step this changes */
#define MAX_FAMILIES  64
#define MAX_FONTS     64
#define MAX_HEIGHT    255    /* the data stores sizes as bytes */
#define POLL_MS       100    /* while waiting for the table */
#define IDLE_MS       500    /* once patched (or stopped): watch for reloads and size changes */
#define RETRIES       100    /* transient check failures tolerated (10 s) before giving up */

static char dir[MAX_PATH];
static CRITICAL_SECTION log_lock;
static HANDLE log_file = INVALID_HANDLE_VALUE;

void ui_log(const char *fmt, ...)
{
  char line[1024];
  SYSTEMTIME t;
  GetLocalTime(&t);
  int n = snprintf(line, sizeof line, "%04d-%02d-%02d %02d:%02d:%02d.%03d ", t.wYear, t.wMonth, t.wDay,
                   t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
  va_list a;
  va_start(a, fmt);
  n += vsnprintf(line + n, sizeof line - n - 2, fmt, a);
  va_end(a);
  if (n > (int)sizeof line - 3) n = sizeof line - 3;
  line[n++] = '\r';
  line[n++] = '\n';
  EnterCriticalSection(&log_lock);
  if (log_file == INVALID_HANDLE_VALUE) {
    char path[MAX_PATH + 32];
    snprintf(path, sizeof path, "%sgw2-ui-scale.log", dir);
    log_file = CreateFileA(path, FILE_APPEND_DATA, FILE_SHARE_READ, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
  }
  DWORD w;
  if (log_file != INVALID_HANDLE_VALUE) WriteFile(log_file, line, n, &w, NULL);
  LeaveCriticalSection(&log_lock);
}

/* ---- memory: reads and writes that fail instead of faulting ----
 * IsBadReadPtr/IsBadWritePtr probe locally (an exception handler, no wineserver round trip,
 * unlike ReadProcessMemory), which matters in a poll loop of a CPU-bound game. The table is
 * freed only when the game unloads it, which the loaded flag shows first. */

static int rd(uintptr_t a, void *out, size_t n)
{
  if (!a || IsBadReadPtr((const void *)a, n)) return 0;
  memcpy(out, (const void *)a, n);
  return 1;
}
static uint32_t rd32(uintptr_t a) { uint32_t v = 0; rd(a, &v, 4); return v; }
static uintptr_t rdp(uintptr_t a) { uintptr_t v = 0; rd(a, &v, sizeof v); return v; }
static float rdf(uintptr_t a) { float v = 0; rd(a, &v, 4); return v; }
static int wr32(uintptr_t a, uint32_t v)
{
  if (!a || (a & 3) || IsBadWritePtr((void *)a, 4)) return 0;
  InterlockedExchange((volatile LONG *)a, (LONG)v);  /* aligned, whole: never a torn size */
  return 1;
}

/* ---- what the patterns find ---- */

static uintptr_t image, image_end, ctx, get_scale, ui_w, ui_h, ui_px, getter_va;
static const uint8_t *text_sec;
static size_t text_len;

/* The .text section of the module at `base` (NULL without one) and its length */
static const uint8_t *text_of(uintptr_t base, size_t *len)
{
  const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(base + ((const IMAGE_DOS_HEADER *)base)->e_lfanew);
  const IMAGE_SECTION_HEADER *sec = IMAGE_FIRST_SECTION(nt);
  const uint8_t *text = NULL;
  *len = 0;
  for (int i = 0; i < nt->FileHeader.NumberOfSections; i++)
    if (!memcmp(sec[i].Name, ".text", 6)) { text = (const uint8_t *)(base + sec[i].VirtualAddress); *len = sec[i].Misc.VirtualSize; }
  return text;
}

static int locate(void)
{
  image = (uintptr_t)GetModuleHandleW(NULL);
  const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)image;
  const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(image + dos->e_lfanew);
  image_end = image + nt->OptionalHeader.SizeOfImage;
  size_t tlen;
  const uint8_t *text = text_of(image, &tlen);
  ui_log("Gw2-64.exe at %p, timestamp %08lx, .text %zu bytes", (void *)image, nt->FileHeader.TimeDateStamp, tlen);
  if (!text) { ui_log("check failed: no .text section"); return 0; }

  int c1, c2, c3;
  ptrdiff_t wrap = sig_scan(text, tlen, SIG_FONT_SET_SIZE, &c1);
  ptrdiff_t gsc = sig_scan(text, tlen, SIG_FONT_GET_SCALE, &c2);
  ptrdiff_t lay = sig_scan(text, tlen, SIG_UI_LAYOUT, &c3);
  ui_log("patterns: FontSetSize %d match(es), FontGetScale %d, UiLayout %d", c1, c2, c3);
  if (wrap < 0 || gsc < 0 || lay < 0) { ui_log("check failed: a pattern did not match exactly once (game update?)"); return 0; }

  ptrdiff_t getter = wrap + 13 + sig_rel32(text + wrap + 9);
  if (getter < 0 || (size_t)getter + 8 > tlen || text[getter] != 0x48 || text[getter + 1] != 0x8d ||
      text[getter + 2] != 0x05 || text[getter + 7] != 0xc3) {
    ui_log("check failed: the FontContext getter is not lea rax,[rip+x]; ret");
    return 0;
  }
  uintptr_t tva = (uintptr_t)text;
  text_sec = text;
  text_len = tlen;
  getter_va = tva + getter;
  ctx = tva + getter + 7 + sig_rel32(text + getter + 3);
  get_scale = tva + gsc;
  ui_h = tva + lay + UI_LAYOUT_HEIGHT_INSN + 8 + sig_rel32(text + lay + UI_LAYOUT_HEIGHT_INSN + 4);
  ui_px = tva + lay + UI_LAYOUT_PIXEL_INSN + 8 + sig_rel32(text + lay + UI_LAYOUT_PIXEL_INSN + 4);
  ui_w = tva + lay + UI_LAYOUT_WIDTH_INSN + 8 + sig_rel32(text + lay + UI_LAYOUT_WIDTH_INSN + 4);
  if (ctx < image || ctx >= image_end || ui_w < image || ui_w >= image_end) {
    ui_log("check failed: FontContext or UI globals outside the image");
    return 0;
  }
  ui_log("FontContext +%llx, GetScale +%llx, UI width/height/units-per-pixel +%llx/+%llx/+%llx",
         (unsigned long long)(ctx - image), (unsigned long long)(get_scale - image), (unsigned long long)(ui_w - image),
         (unsigned long long)(ui_h - image), (unsigned long long)(ui_px - image));
  return 1;
}

/* ---- the font table ---- */

typedef struct { uintptr_t ents; uint32_t n; } step_t;
typedef struct { uint32_t nsteps; step_t step[NSTEPS]; } family_t;
typedef struct { uintptr_t fams; uint32_t nfam; family_t fam[MAX_FAMILIES]; } table_t;

static uintptr_t entry(const table_t *t, uint32_t f, uint32_t s, uint32_t e)
{
  return t->fam[f].step[s].ents + (uintptr_t)e * FC_ENTRY_SIZE;
}
static uint32_t height(const table_t *t, uint32_t f, uint32_t s, uint32_t e)
{
  return rd32(entry(t, f, s, e) + FC_ENTRY_HEIGHT);
}

/* Reads the table's shape; with `values`, also checks the sizes are the game's own (bytes,
 * growing with the step). 0 and a reason when anything is off. */
static int read_table(table_t *t, int values, char *why, size_t whylen)
{
  memset(t, 0, sizeof *t);
  t->fams = rdp(ctx + FC_FAMILIES);
  t->nfam = rd32(ctx + FC_NFAMILIES);
  if (!t->fams || t->nfam < 1 || t->nfam > MAX_FAMILIES) {
    snprintf(why, whylen, "%u font families at %p", t->nfam, (void *)t->fams);
    return 0;
  }
  for (uint32_t f = 0; f < t->nfam; f++) {
    uintptr_t fam = t->fams + (uintptr_t)f * FC_REC_SIZE;
    uint32_t ns = rd32(fam + FC_REC_COUNT);
    uintptr_t steps = rdp(fam + FC_REC_PTR);
    if (ns != 0 && ns != NSTEPS) { snprintf(why, whylen, "family %u has %u size steps, not 0 or %d", f, ns, NSTEPS); return 0; }
    if (ns && !steps) { snprintf(why, whylen, "family %u: no step array", f); return 0; }
    t->fam[f].nsteps = ns;
    for (uint32_t s = 0; s < ns; s++) {
      uintptr_t step = steps + (uintptr_t)s * FC_REC_SIZE;
      step_t *st = &t->fam[f].step[s];
      st->n = rd32(step + FC_REC_COUNT);
      st->ents = rdp(step + FC_REC_PTR);
      if (!st->ents || st->n < 1 || st->n > MAX_FONTS || st->n != t->fam[f].step[0].n) {
        snprintf(why, whylen, "family %u step %u: %u fonts at %p", f, s, st->n, (void *)st->ents);
        return 0;
      }
      for (uint32_t e = 0; e < st->n; e++) {
        uint32_t v[6];
        if (!rd(entry(t, f, s, e), v, sizeof v)) { snprintf(why, whylen, "family %u step %u font %u unreadable", f, s, e); return 0; }
        if (values && (v[1] > MAX_HEIGHT || v[2] > MAX_HEIGHT || (!v[2] && v[1]) || (!e && !v[2]))) {
          snprintf(why, whylen, "family %u step %u font %u: sizes %u/%u", f, s, e, v[1], v[2]);
          return 0;
        }
      }
    }
  }
  if (t->fam[0].nsteps != NSTEPS) { snprintf(why, whylen, "family 0 has %u size steps", t->fam[0].nsteps); return 0; }
  if (values && !(height(t, 0, 0, 0) <= height(t, 0, 1, 0) && height(t, 0, 1, 0) <= height(t, 0, LARGER, 0))) {
    snprintf(why, whylen, "family 0 heights %u/%u/%u do not grow with the step", height(t, 0, 0, 0),
             height(t, 0, 1, 0), height(t, 0, LARGER, 0));
    return 0;
  }
  return 1;
}

/* The family GetScale uses: the current one, or family 0 when it has no steps. */
static uint32_t effective_family(const table_t *t)
{
  uint32_t f = rd32(ctx + FC_FAMILY);
  return f < t->nfam && t->fam[f].nsteps ? f : 0;
}

/* What the game's GetScale returns for the current state. */
static double game_scale(const table_t *t, int32_t size)
{
  if (size < 0) return 1.0 + 0.1 * size;
  uint32_t f = effective_family(t), s = size > LARGER ? LARGER : (uint32_t)size;
  if (f == 0 && s == 0) return 1.0;
  return (double)height(t, f, s, 0) / height(t, 0, 0, 0);
}

/* The arrays a reload replaces. */
static uint64_t table_sig(const table_t *t)
{
  uint64_t h = t->fams ^ ((uint64_t)t->nfam << 48);
  for (uint32_t f = 0; f < t->nfam; f++)
    if (t->fam[f].nsteps) h = h * 1000003u ^ t->fam[f].step[LARGER].ents;
  return h;
}

/* ---- the change ---- */

enum { IMPORTS_OFF, IMPORTS_ON, IMPORTS_COUNT };
static struct { int enabled, sans_keep, cinema, imports, barge_cs, fast_qpc, queue_probe, queue_lockfree; uint32_t keep; double scale, csspin, launcher; } cfg;  /* keep: bit per font index */

/* An option's value into v: the environment variable's, else the ini's, else "0"; 1 when the
 * environment had it */
static int env_or_ini(const char *name, const char *key, char *v, DWORD size, const char *path)
{
  char env[16];
  DWORD n = GetEnvironmentVariableA(name, env, sizeof env);
  if (n >= sizeof env) snprintf(v, size, "(%lu characters)", (unsigned long)n);  /* too long: no option's value */
  else if (n) snprintf(v, size, "%s", env);
  else GetPrivateProfileStringA("ui-scale", key, "0", v, size, path);
  return n != 0;
}

static int flag_option(const char *name, const char *key, const char *path, int *from_env)
{
  char v[64];
  *from_env = env_or_ini(name, key, v, sizeof v, path);
  if (strcmp(v, "0") && strcmp(v, "1")) ui_log("config: %s=%s is not 0 or 1; using 0 (off)", key, v);
  return !strcmp(v, "1");
}

static void read_config(void)
{
  char path[MAX_PATH + 32], v[64], *end;
  snprintf(path, sizeof path, "%sgw2-ui-scale.ini", dir);
  GetPrivateProfileStringA("ui-scale", "enabled", "1", v, sizeof v, path);
  cfg.enabled = atoi(v) != 0;
  GetPrivateProfileStringA("ui-scale", "scale", "", v, sizeof v, path);
  cfg.scale = strtod(v, &end);
  if (end == v || !(cfg.scale > 0)) {
    if (*v) ui_log("config: scale=%s is not a number; using %.2f", v, DEFAULT_SCALE);
    cfg.scale = DEFAULT_SCALE;
  }
  GetPrivateProfileStringA("ui-scale", "factor", "", v, sizeof v, path);
  if (*v) ui_log("config: factor= is no longer used (sizes alone draw no larger glyph); ignored");
  GetPrivateProfileStringA("ui-scale", "sans", "cronos", v, sizeof v, path);
  cfg.sans_keep = !lstrcmpiA(v, "keep");
  if (!cfg.sans_keep && lstrcmpiA(v, "cronos")) ui_log("config: sans=%s is not cronos or keep; using cronos", v);
  GetPrivateProfileStringA("ui-scale", "keep", "", v, sizeof v, path);
  cfg.keep = 0;
  for (char *p = v; *p;) {
    long i = strtol(p, &end, 10);
    if (end == p) { p++; continue; }
    if (i >= 1 && i < 32) cfg.keep |= 1u << i;
    else ui_log("config: keep=%ld is not a font index 1-31; ignored", i);
    p = end;
  }
  char keep[64];
  snprintf(keep, sizeof keep, "%s", *v ? v : "(none)");
  GetPrivateProfileStringA("ui-scale", "cinema", "1", v, sizeof v, path);
  cfg.cinema = atoi(v) != 0;
  GetPrivateProfileStringA("ui-scale", "csspin", "0", v, sizeof v, path);
  cfg.csspin = strtod(v, &end);
  if (end == v || !(cfg.csspin >= 0)) {
    ui_log("config: csspin=%s is not a number of microseconds; using 0 (off)", v);
    cfg.csspin = 0;
  }
  GetPrivateProfileStringA("ui-scale", "launcher", "0", v, sizeof v, path);
  cfg.launcher = strtod(v, &end);
  if (end == v || !(cfg.launcher == 0 || (cfg.launcher >= 1 && cfg.launcher <= LAUNCHER_MAX))) {
    ui_log("config: launcher=%s is not 0 or a scale from 1 to %g; using 0 (off)", v, LAUNCHER_MAX);
    cfg.launcher = 0;
  }
  /* each of these is the ini's, unless its environment variable is set (a development build's
   * dev-switches.conf); barge_cs and fast_qpc are active only with imports= */
  int en = env_or_ini("GW2_UI_SCALE_IMPORTS", "imports", v, sizeof v, path), ben, qen, pen, len;
  cfg.imports = !strcmp(v, "1") ? IMPORTS_ON : !lstrcmpiA(v, "count") ? IMPORTS_COUNT : IMPORTS_OFF;
  if (cfg.imports == IMPORTS_OFF && strcmp(v, "0")) ui_log("config: imports=%s is not 0, 1 or count; using 0 (off)", v);
  cfg.barge_cs = flag_option("GW2_UI_SCALE_BARGE_CS", "barge_cs", path, &ben);
  cfg.fast_qpc = flag_option("GW2_UI_SCALE_FAST_QPC", "fast_qpc", path, &qen);
  cfg.queue_probe = flag_option("GW2_UI_SCALE_QUEUE_PROBE", "queue_probe", path, &pen);
  cfg.queue_lockfree = flag_option("GW2_UI_SCALE_QUEUE_LOCKFREE", "queue_lockfree", path, &len);
  ui_log("config %s: enabled=%d scale=%.3f sans=%s keep=%s cinema=%d csspin=%g imports=%s%s barge_cs=%d%s fast_qpc=%d%s "
         "queue_probe=%d%s queue_lockfree=%d%s launcher=%g", path,
         cfg.enabled, cfg.scale, cfg.sans_keep ? "keep" : "cronos", keep, cfg.cinema, cfg.csspin,
         cfg.imports == IMPORTS_COUNT ? "count" : cfg.imports ? "1" : "0",
         en ? " (from GW2_UI_SCALE_IMPORTS)" : "", cfg.barge_cs,
         ben ? " (from GW2_UI_SCALE_BARGE_CS)" : "", cfg.fast_qpc,
         qen ? " (from GW2_UI_SCALE_FAST_QPC)" : "", cfg.queue_probe,
         pen ? " (from GW2_UI_SCALE_QUEUE_PROBE)" : "", cfg.queue_lockfree,
         len ? " (from GW2_UI_SCALE_QUEUE_LOCKFREE)" : "", cfg.launcher);
}

/* The Latin font table this remap knows (family 0, from the AFNT file 154945 and its glyph
 * files, decoded 2026-10-28): per font index, its face and, per step, its sizes (+0x04/+0x08)
 * and the cap height of its glyphs ('H', in pixels). The live table must match the sizes
 * exactly, or nothing is written. */
enum { CRONOS, CRONOS_ITALIC, SANS, SANS_ITALIC };
static const char *face_name[] = { "Cronos", "Cronos italic", "UI sans", "UI sans italic" };
static const struct { uint8_t face, s4[NSTEPS], s8[NSTEPS], cap[NSTEPS]; } known[] = {
  { CRONOS,        { 20, 22, 24 }, { 18, 20, 22 }, { 12, 13, 15 } },
  { SANS,          { 14, 16, 17 }, { 16, 16, 18 }, { 10, 11, 13 } },
  { CRONOS,        { 33, 36, 38 }, { 30, 33, 34 }, { 20, 22, 24 } },
  { SANS,          { 14, 16, 17 }, { 16, 16, 18 }, { 10, 11, 13 } },
  { SANS_ITALIC,   { 16, 18, 18 }, { 15, 16, 19 }, { 10, 11, 13 } },
  { CRONOS,        { 18, 20, 22 }, { 16, 18, 20 }, { 11, 12, 13 } },
  { SANS,          { 13, 14, 16 }, { 15, 16, 17 }, {  9, 11, 12 } },
  { CRONOS,        { 40, 43, 47 }, { 37, 39, 43 }, { 25, 27, 29 } },
  { CRONOS_ITALIC, { 41, 44, 48 }, { 37, 39, 43 }, { 25, 27, 29 } },
  { CRONOS,        { 33, 36, 38 }, { 30, 33, 34 }, { 20, 22, 24 } },
  { CRONOS_ITALIC, { 34, 36, 39 }, { 30, 33, 34 }, { 20, 22, 24 } },
  { CRONOS,        { 26, 30, 32 }, { 24, 27, 29 }, { 16, 18, 20 } },
  { CRONOS_ITALIC, { 27, 30, 32 }, { 24, 27, 29 }, { 16, 18, 20 } },
  { CRONOS_ITALIC, { 31, 36, 38 }, { 28, 32, 34 }, { 19, 22, 23 } },
};
#define NKNOWN (sizeof known / sizeof *known)
/* the entry fields a remap copies: sizes, sub-font count, first name, first range */
static const uint32_t remap_fields[] = { 0x04, FC_ENTRY_HEIGHT, FC_ENTRY_SUBFONTS, FC_ENTRY_NAME, FC_ENTRY_RANGE };
#define NFIELDS (sizeof remap_fields / sizeof *remap_fields)

/* 1 when family 0 is exactly the known table; else 0 and the first difference */
static int known_table(const table_t *t, char *why, size_t whylen)
{
  if (t->fam[0].nsteps != NSTEPS || t->fam[0].step[0].n != NKNOWN) {
    snprintf(why, whylen, "family 0 has %u steps of %u fonts, not %d of %u", t->fam[0].nsteps, t->fam[0].step[0].n,
             NSTEPS, (unsigned)NKNOWN);
    return 0;
  }
  for (uint32_t s = 0; s < NSTEPS; s++)
    for (uint32_t e = 0; e < NKNOWN; e++) {
      uintptr_t a = entry(t, 0, s, e);
      if (rd32(a + 4) != known[e].s4[s] || rd32(a + FC_ENTRY_HEIGHT) != known[e].s8[s]) {
        snprintf(why, whylen, "step %u font %u is %u/%u, not %u/%u", s, e, rd32(a + 4), rd32(a + FC_ENTRY_HEIGHT),
                 known[e].s4[s], known[e].s8[s]);
        return 0;
      }
    }
  return 1;
}

typedef struct { uintptr_t addr; uint32_t orig, wrote; } patch_t;
static patch_t patches[NKNOWN * NFIELDS];
static int npatches;
static uint64_t applied_sig;
static double new_scale, old_scale;

enum { APPLY_OK, APPLY_RETRY, APPLY_FAIL };

static void log_fonts(const table_t *t, uint32_t f);

static int try_apply(int first_try)
{
  char why[160];
  table_t t;
  uintptr_t vt = rdp(ctx + FC_VTABLE);
  if (vt < image || vt >= image_end || rdp(vt) != get_scale) {
    ui_log("check failed: FontContext vtable %p slot 0 %p is not GetScale %p", (void *)vt, (void *)rdp(vt), (void *)get_scale);
    return APPLY_FAIL;
  }
  if (!read_table(&t, 1, why, sizeof why)) { ui_log("check failed: %s; writing nothing", why); return APPLY_FAIL; }

  int32_t size = (int32_t)rd32(ctx + FC_SIZE);
  float inv = rdf(ctx + FC_INV_SCALE);
  double expect = game_scale(&t, size);
  /* Before the first layout with the fonts loaded, 1/scale is still the constructor's 1.0 (the
   * layout ran while GetScale had no table): patching now means no font is ever built at the
   * old size. Seen at every start so far: size 2, 1/scale 1.0, UI 1024x768. */
  int unlaid = inv == 1.0f && fabs(expect - 1.0) > 1e-3;
  if (size < -1 || size > LARGER || !(inv > 0) || (!unlaid && fabs(1.0 / inv - expect) > 1e-3)) {
    if (first_try)
      ui_log("waiting: size %d, 1/scale %.6f, table says %.6f (the game may be mid-update)", size, inv, expect);
    return APPLY_RETRY;
  }
  if (unlaid) ui_log("the UI is not laid out with the fonts yet (size %d, 1/scale 1.0): patching before it is", size);

  uint32_t f = effective_family(&t);
  log_fonts(&t, f);
  if (f != 0) {
    ui_log("the current font family is %u, not 0 (the Latin fonts this remap knows); writing nothing", f);
    return APPLY_FAIL;
  }
  if (!known_table(&t, why, sizeof why)) {
    ui_log("the font table is not the one this remap knows (%s), probably a game update; writing nothing", why);
    return APPLY_FAIL;
  }
  uint32_t h00 = known[0].s8[0];
  old_scale = (double)known[0].s8[LARGER] / h00;

  /* Font 0 sets the layout scale: the Cronos strike whose height is nearest the target (ties
   * down), capped so the layout stays at or above 1024x768. The layout before the scale is the
   * UI size times the current scale once laid out; before that the screen (the game runs
   * fullscreen; a smaller window or DPI Scaling only gets the warning once active). */
  float w = rdf(ui_w), h = rdf(ui_h);
  double pre_w = 0, pre_h = 0;
  if (!unlaid && w > 0 && h > 0) {
    pre_w = w / inv;
    pre_h = h / inv;
  }
  /* A layout at exactly the 1024x768 floor is also what the game shows before its first real
   * layout, and at Normal 1/scale 1.0 can't tell the two apart (2026-10-28 15:23: a start at
   * Normal wrote nothing). Then the screen decides, as before the first layout. */
  if (pre_w < 1024.5 && pre_h < 768.5) {
    pre_w = GetSystemMetrics(SM_CXSCREEN);
    pre_h = GetSystemMetrics(SM_CYSCREEN);
  }
  double smax = pre_w > 0 && pre_h > 0 ? fmin(pre_w / 1024, pre_h / 768) : 1e9;
  if (smax == 1e9) ui_log("screen size not known; the 1024x768 floor is checked once the scale is active");
  int d0i = -1, d0s = 0;
  for (uint32_t e = 0; e < NKNOWN; e++)
    for (int st = 0; st < NSTEPS; st++) {
      if (known[e].face != CRONOS || (double)known[e].s8[st] / h00 > smax) continue;
      double dist = fabs(known[e].s8[st] - cfg.scale * h00), best = d0i < 0 ? 1e9 : fabs(known[d0i].s8[d0s] - cfg.scale * h00);
      if (d0i < 0 || dist < best - 1e-9 || (fabs(dist - best) < 1e-9 && known[e].s8[st] < known[d0i].s8[d0s])) {
        d0i = (int)e;
        d0s = st;
      }
    }
  double scale = d0i < 0 ? old_scale : (double)known[d0i].s8[d0s] / h00;
  if (scale <= old_scale + 1e-9) {
    ui_log("target scale %.3f: no Cronos strike above Larger's %.4f fits; writing nothing", cfg.scale, old_scale);
    return APPLY_FAIL;
  }
  double r = scale / old_scale;
  ui_log("target scale %.3f: font 0 takes font %d step %d (%u/%u), scale %.4f -> %.4f, text x%.3f%s", cfg.scale, d0i,
         d0s, known[d0i].s4[d0s], known[d0i].s8[d0s], old_scale, scale, r, smax < 1e9 ? "" : " (floor unchecked)");

  /* every Larger font: the strike of its face (Cronos for the UI sans, unless sans=keep) whose
   * cap height is nearest r times its own (ties down); kept when that is no larger */
  int donor_i[NKNOWN], donor_s[NKNOWN];
  for (uint32_t x = 0; x < NKNOWN; x++) {
    donor_i[x] = -1;
    int face = known[x].face, cap = known[x].cap[LARGER];
    if (x == 0) { donor_i[0] = d0i; donor_s[0] = d0s; }
    else {
      if (cfg.keep & (1u << x)) {
        ui_log(" font %2u (%s, cap %d): kept (keep=)", x, face_name[face], cap);
        continue;
      }
      if ((face == SANS || face == SANS_ITALIC) && cfg.sans_keep) {
        ui_log(" font %2u (%s, cap %d): kept (sans=keep)", x, face_name[face], cap);
        continue;
      }
      int want = face == SANS ? CRONOS : face == SANS_ITALIC ? CRONOS_ITALIC : face;
      double target = cap * r;
      for (uint32_t e = 0; e < NKNOWN; e++)
        for (int st = 0; st < NSTEPS; st++) {
          if (known[e].face != want) continue;
          int c = known[e].cap[st];
          double dist = fabs(c - target), best = donor_i[x] < 0 ? 1e9 : fabs(known[donor_i[x]].cap[donor_s[x]] - target);
          if (donor_i[x] < 0 || dist < best - 1e-9 || (fabs(dist - best) < 1e-9 && c < known[donor_i[x]].cap[donor_s[x]])) {
            donor_i[x] = (int)e;
            donor_s[x] = st;
          }
        }
      if (donor_i[x] < 0 || known[donor_i[x]].cap[donor_s[x]] <= cap) {
        ui_log(" font %2u (%s, cap %d): kept (no larger %s strike)", x, face_name[face], cap, face_name[want]);
        donor_i[x] = -1;
        continue;
      }
    }
    ui_log(" font %2u (%s, cap %d): font %d step %d (%s, cap %d, %u/%u)", x, face_name[face], cap, donor_i[x],
           donor_s[x], face_name[known[donor_i[x]].face], known[donor_i[x]].cap[donor_s[x]],
           known[donor_i[x]].s4[donor_s[x]], known[donor_i[x]].s8[donor_s[x]]);
  }

  /* the plan from the table as it is now, before anything changes (a donor may be a Larger font) */
  npatches = 0;
  for (uint32_t x = 0; x < NKNOWN; x++) {
    if (donor_i[x] < 0) continue;
    uintptr_t to = entry(&t, 0, LARGER, x), from = entry(&t, 0, donor_s[x], donor_i[x]);
    for (uint32_t k = 0; k < NFIELDS; k++)
      patches[npatches++] = (patch_t){ to + remap_fields[k], rd32(to + remap_fields[k]), rd32(from + remap_fields[k]) };
  }
  if (!cfg.enabled) {
    /* enabled=0: everything above (checks, the font table and the plan in the log) but no write */
    ui_log("observing only (enabled=0): would write %d fields; writing nothing", npatches);
    npatches = 0;
    new_scale = old_scale;
    applied_sig = table_sig(&t);
    return APPLY_OK;
  }
  int failed = 0;
  for (int i = 0; i < npatches; i++)
    if (!wr32(patches[i].addr, patches[i].wrote) || rd32(patches[i].addr) != patches[i].wrote) failed++;
  new_scale = (double)height(&t, 0, LARGER, 0) / h00;
  applied_sig = table_sig(&t);
  ui_log("wrote %d entry fields (%d failed) in step Larger of family 0: Larger's scale %.4f -> %.4f", npatches, failed,
         old_scale, new_scale);
  if (failed) {
    for (int i = 0; i < npatches; i++) wr32(patches[i].addr, patches[i].orig);
    ui_log("a write failed; put the game's values back");
    return APPLY_FAIL;
  }
  if (size == LARGER && !unlaid)
    ui_log("Interface Size is Larger already: select another size and Larger again if it does not change");
  return APPLY_OK;
}

/* Every font of family f, per size step: its two sizes and its sub-font names with their
 * character ranges, read-only, for the log (what each face is made of, and whether a face
 * names other files at other sizes). Logged once per table, before anything is written. */
static void log_fonts(const table_t *t, uint32_t f)
{
  uintptr_t names = rdp(ctx + FC_NAMES), ranges = rdp(ctx + FC_RANGES);
  uint32_t nnames = rd32(ctx + FC_NNAMES), nranges = rd32(ctx + FC_NRANGES);
  ui_log("fonts of family %u (%u name chars, %u ranges):", f, nnames, nranges);
  for (uint32_t s = 0; s < NSTEPS; s++)
    for (uint32_t e = 0; e < t->fam[f].step[s].n; e++) {
      uintptr_t a = entry(t, f, s, e);
      uint32_t subs = rd32(a + FC_ENTRY_SUBFONTS), name = rd32(a + FC_ENTRY_NAME), range = rd32(a + FC_ENTRY_RANGE);
      char line[900];
      int o = snprintf(line, sizeof line, " step %u font %2u: %u/%u", s, e, rd32(a + 4), rd32(a + FC_ENTRY_HEIGHT));
      for (uint32_t i = 0; i < subs && i < 16 && name < nnames && o < (int)sizeof line - 80; i++) {
        /* names are dat file references (two code units each so far), so raw hex, not text */
        char n[48];
        int k = 0;
        for (uint16_t c; name < nnames && rd(names + 2 * (uintptr_t)name, &c, 2) && c; name++)
          if (k < (int)sizeof n - 6) k += snprintf(n + k, sizeof n - k, "%s%04x", k ? ":" : "", c);
        name++;  /* past the terminator */
        n[k] = 0;
        uint32_t lo = 0, hi = 0;
        if (range + i < nranges) {
          lo = rd32(ranges + 8 * (uintptr_t)(range + i)) & 0xffff;
          hi = rd32(ranges + 8 * (uintptr_t)(range + i) + 4) & 0xffff;
        }
        if (k) o += snprintf(line + o, sizeof line - o, " [%x-%x %s]", lo, hi, n);
      }
      ui_log("%s", line);
    }
}

/* The fonts the game has built (GetFont's cache), "index:height", for the log. */
static void log_cache(void)
{
  char line[700];
  int o = 0;
  uint32_t n = rd32(ctx + FC_NCACHE);
  uintptr_t c = rdp(ctx + FC_CACHE);
  for (uint32_t i = 0; i < n && i < 64 && o < (int)sizeof line - 16; i++) {
    uintptr_t e = c + (uintptr_t)i * FC_CACHE_SIZE;
    uintptr_t obj = rdp(e);
    /* index:cached height/the font object's own line height (+0x2c) */
    if (obj) o += snprintf(line + o, sizeof line - o, " %u:%u/%u", i, rd32(e + FC_CACHE_HEIGHT), rd32(obj + 0x2c));
  }
  ui_log("font cache: %u entries,%s", n, o ? line : " none built");
}

/* A fingerprint of GetFont's cache (which fonts are built, their objects and heights), so the
 * log shows every font the game builds later, e.g. when a story dialogue opens. I saw on 2026-11-04
 * that story dialogue text stays small. Read-only. */
static uint64_t cache_sig(void)
{
  uint64_t h = 1469598103934665603ull;
  uint32_t n = rd32(ctx + FC_NCACHE);
  uintptr_t c = rdp(ctx + FC_CACHE);
  h = (h ^ n) * 1099511628211ull;
  h = (h ^ c) * 1099511628211ull;
  for (uint32_t i = 0; i < n && i < 64; i++) {
    uintptr_t e = c + (uintptr_t)i * FC_CACHE_SIZE;
    h = (h ^ rdp(e)) * 1099511628211ull;
    h = (h ^ rd32(e + FC_CACHE_HEIGHT)) * 1099511628211ull;
  }
  return h;
}

/* 1 while the addon's values are in place, 0 when the game replaced some (logged). */
static int still_applied(void)
{
  int orig = 0, ours = 0;
  for (int i = 0; i < npatches; i++) {
    uint32_t v = rd32(patches[i].addr);
    if (v == patches[i].wrote) ours++;
    else if (v == patches[i].orig) orig++;
  }
  if (ours == npatches) return 1;
  ui_log("font sizes changed by the game (%d ours, %d back to the original, %d other); checking again",
         ours, orig, npatches - ours - orig);
  return 0;
}

/* ---- cinema text: draw it at its font's pixel size (2026-11-04) ----
 * The story cinematics' subtitles (the letterboxed dialogue) are the cinema engine's own text
 * (sigs.h, SIG_CINE_TEXT_FONT). It sizes glyphs and line pitch by GetFont's height in UI
 * units, pixel height / scale, times the cinema's own scale: the UI scale divides it and nothing
 * multiplies it back. Every Interface Size therefore draws it about as tall as Normal, scaled from
 * the step's raster, and the remap (a raster 1.36x larger, a scale 1.36x larger) changes nothing.
 * A detour after that GetFont call divides the stored height by 1/scale (font context +0x14,
 * read live): the text then is its font's pixel height, drawn 1:1 like the rest of the UI. At
 * Normal 1/scale is 1 and nothing changes. This is the addon's one code patch: 7 bytes at the
 * site, the rest in a page of its own next to the game. cinema=0 in the ini leaves it out. */

/* The trampoline's data, on the page after its code (read-write; the code page is read-execute):
 * the last cinema text it converted. 2026-11-04: the slots shared the code page, which is made
 * read-execute after writing, so the first cinematic crashed on the first store. */
#define CINE_SLOTS 0x1000
typedef struct { uint64_t key; uint64_t obj; float units, px; volatile LONG count; } cine_slots_t;

static int put_rel32(uint8_t *p, uintptr_t end, uintptr_t to)
{
  int64_t d = (int64_t)to - (int64_t)end;
  if (d < INT32_MIN || d > INT32_MAX) return 0;
  int32_t v = (int32_t)d;
  memcpy(p, &v, 4);
  return 1;
}

/* The trampoline for code at `va`, slots at va + CINE_SLOTS: records the font key (rbx) and the
 * text object (rsi), turns +0x2d8 from UI units into pixels when 1/scale is above 0, then runs
 * the displaced instruction and jumps back. xmm0-2 are free here: the code right after the site
 * calls functions or returns, and GetFont (a call) has just clobbered them. Returns its length,
 * or 0 when a target is out of rel32 range. */
static int cine_tramp(uint8_t *c, uintptr_t va, uintptr_t back, uintptr_t inv_va, const uint8_t *displaced)
{
  uintptr_t s = va + CINE_SLOTS;
  int n = 0, ok = 1;
#define EMIT(...) do { const uint8_t b_[] = { __VA_ARGS__ }; memcpy(c + n, b_, sizeof b_); n += sizeof b_; } while (0)
#define REL(to) do { ok &= put_rel32(c + n, va + n + 4, (to)); n += 4; } while (0)
  EMIT(0x48, 0x89, 0x1d); REL(s + offsetof(cine_slots_t, key));               /* mov [rip+key], rbx */
  EMIT(0x48, 0x89, 0x35); REL(s + offsetof(cine_slots_t, obj));               /* mov [rip+obj], rsi */
  EMIT(0xf3, 0x0f, 0x10, 0x86, 0xd8, 0x02, 0x00, 0x00);                       /* movss xmm0,[rsi+0x2d8] */
  EMIT(0xf3, 0x0f, 0x11, 0x05); REL(s + offsetof(cine_slots_t, units));       /* movss [rip+units], xmm0 */
  EMIT(0xf3, 0x0f, 0x10, 0x0d); REL(inv_va);                                  /* movss xmm1,[rip+1/scale] */
  EMIT(0x0f, 0x57, 0xd2);                                                     /* xorps xmm2,xmm2 */
  EMIT(0x0f, 0x2f, 0xca);                                                     /* comiss xmm1,xmm2 */
  EMIT(0x76, 0x1a);                                                           /* jbe skip (not above 0, NaN) */
  EMIT(0xf3, 0x0f, 0x5e, 0xc1);                                               /* divss xmm0,xmm1 */
  EMIT(0xf3, 0x0f, 0x11, 0x86, 0xd8, 0x02, 0x00, 0x00);                       /* movss [rsi+0x2d8],xmm0 */
  EMIT(0xf3, 0x0f, 0x11, 0x05); REL(s + offsetof(cine_slots_t, px));          /* movss [rip+px], xmm0 */
  EMIT(0xff, 0x05); REL(s + offsetof(cine_slots_t, count));                   /* inc dword [rip+count] */
  /* skip: */
  memcpy(c + n, displaced, CINE_SITE_LEN); n += CINE_SITE_LEN;               /* lea r14,[rsi+0x2fc] */
  EMIT(0xe9); REL(back);                                                      /* jmp back */
#undef EMIT
#undef REL
  return ok && n <= CINE_SLOTS ? n : 0;
}

static cine_slots_t *cine_slots;

/* The site, checked: the pattern once, its call is the font context's getter, and the height's use
 * follows. 0 and a reason otherwise. */
static uintptr_t cine_find(const uint8_t *text, size_t tlen, uintptr_t tva, uintptr_t getter, char *why, size_t whylen)
{
  int c;
  ptrdiff_t at = sig_scan(text, tlen, SIG_CINE_TEXT_FONT, &c);
  if (at < 0) { snprintf(why, whylen, "its pattern matched %d times, not once (game update?)", c); return 0; }
  uintptr_t call = tva + at + 5 + sig_rel32(text + at + 1);
  if (call != getter) { snprintf(why, whylen, "its call goes to %p, not the FontContext getter %p", (void *)call, (void *)getter); return 0; }
  size_t from = at + CINE_SITE, span = from + CINE_USE_RANGE <= tlen ? CINE_USE_RANGE : tlen - from;
  if (!sig_within(text + from, span, SIG_CINE_TEXT_USE)) { snprintf(why, whylen, "the glyph height's use is not after it"); return 0; }
  return tva + from;
}

/* `size` bytes, read-write, within a rel32's reach of the image lo..hi: below it first, then above.
 * NULL when nothing is free there. */
static uint8_t *near_page(uintptr_t lo, uintptr_t hi, size_t size)
{
  uint8_t *page = NULL;
  for (int64_t d = 0x10000; !page && d < 0x7ff00000; d += 0x10000) {
    uintptr_t below = (lo & ~(uintptr_t)0xffff) - (uintptr_t)d;
    uintptr_t above = ((hi + 0xffff) & ~(uintptr_t)0xffff) + (uintptr_t)d - 0x10000;
    if (below < lo && lo - below < 0x7ff00000)
      page = VirtualAlloc((void *)below, size, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
    if (!page && above - lo < 0x7ff00000)
      page = VirtualAlloc((void *)above, size, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
  }
  return page;
}

static void cine_install(void)
{
  char why[160];
  uintptr_t site = cine_find(text_sec, text_len, (uintptr_t)text_sec, getter_va, why, sizeof why);
  if (!site) { ui_log("cinema text: %s; leaving it as it is", why); return; }
  uint8_t *page = near_page(image, image_end, 0x2000);
  if (!page) { ui_log("cinema text: no memory near the game for the detour; leaving it as it is"); return; }
  int n = cine_tramp(page, (uintptr_t)page, site + CINE_SITE_LEN, ctx + FC_INV_SCALE, (const uint8_t *)site);
  uint8_t jmp[CINE_SITE_LEN] = { 0xe9, 0, 0, 0, 0, 0x90, 0x90 };
  if (!n || !put_rel32(jmp + 1, site + 5, (uintptr_t)page)) {
    VirtualFree(page, 0, MEM_RELEASE);
    ui_log("cinema text: the detour at %p is out of reach of the site; leaving it as it is", (void *)page);
    return;
  }
  DWORD old, tmp;
  /* only the code page becomes read-execute; the slots' page stays read-write */
  if (!VirtualProtect(page, 0x1000, PAGE_EXECUTE_READ, &old)) {
    VirtualFree(page, 0, MEM_RELEASE);
    ui_log("cinema text: cannot make the detour executable (%lu); leaving it as it is", (unsigned long)GetLastError());
    return;
  }
  FlushInstructionCache(GetCurrentProcess(), page, n);
  /* Written once at load, long before a cinematic runs: nothing executes the site meanwhile. */
  if (!VirtualProtect((void *)site, CINE_SITE_LEN, PAGE_EXECUTE_READWRITE, &old)) {
    ui_log("cinema text: cannot unprotect %p (%lu); leaving it as it is", (void *)site, (unsigned long)GetLastError());
    return;
  }
  memcpy((void *)site, jmp, CINE_SITE_LEN);
  VirtualProtect((void *)site, CINE_SITE_LEN, old, &tmp);
  FlushInstructionCache(GetCurrentProcess(), (void *)site, CINE_SITE_LEN);
  cine_slots = (cine_slots_t *)(page + CINE_SLOTS);
  ui_log("cinema text: detour at +%llx -> %p (%d bytes): its height is now its font's pixel height (/ 1/scale)",
         (unsigned long long)(site - image), (void *)page, n);
}

/* Each cinema text the detour converted, for the log: its font (key, pixel height, so its
 * index), and a second later what the cinema multiplies it by. */
static void cine_watch(void)
{
  static LONG seen;
  static DWORD at;
  static int pending;
  if (!cine_slots) return;
  LONG n = cine_slots->count;
  if (n != seen) {
    seen = n;
    pending = 1;
    at = GetTickCount();
    ui_log("cinema text #%ld: font key %016llx, %.3f UI units -> %.1f px (1/scale %.6f)", (long)n,
           (unsigned long long)cine_slots->key, cine_slots->units, cine_slots->px, rdf(ctx + FC_INV_SCALE));
  } else if (pending && GetTickCount() - at > 1000) {
    pending = 0;
    uintptr_t o = (uintptr_t)cine_slots->obj;
    /* +0x2e8: the cinema screen's +0x4c and +0x48, the DPI factor x/y, the cinema scale (+0x50) */
    float f[5], px = cine_slots->px, h = 0;
    if (rd(o + CINE_SCREEN, f, sizeof f) && rd(o + CINE_HEIGHT, &h, 4) && h == px)
      ui_log("cinema text #%ld: screen %.4g x %.4g, DPI factor %.4g/%.4g, cinema scale %.4g: line height %.1f",
             (long)n, f[0], f[1], f[2], f[3], f[4], px * f[4] * f[3]);
  }
}

/* ---- the launcher's size (launcher=, 2026-12-03, #446, docs/adr/0035) ----
 * With Retina mode on, Wine draws the launcher at two Wine pixels a point, so its 1120x976 window
 * shows at 560x488 points, half its size on Windows. Its own DPI function (sigs.h,
 * SIG_LAUNCHER_DPI) scales the window, its bitmap, the page and the mouse mapping by DPI / 96, but
 * only with the game's DPI Scaling option on, which also stretches the game's interface at any DPI
 * above 96. With launcher=<s> the function's first 12 bytes become a jump to launcher_scale, which
 * returns s and never goes back into the original. The bottle stays at 96 DPI, so nothing else in
 * the process changes. Written from DllMain, before the game's code runs and long before the
 * launcher exists, at enabled=0 too: the addon is in every player's game folder. launcher=0, the
 * default, leaves the function as it is. */
#define UI_LAUNCHER "gw2-on-mac ui-scale launcher-size"

static double launcher_asked;
static uintptr_t launcher_rva;
static volatile LONG launcher_logged;
static float launcher_s;  /* 0 until the first call */

/* The scale for a work area of w x h Wine pixels: the one asked, at most what keeps the launcher
 * (1120x976 at scale 1) within 95% of it, never below 1. *fits is that most. */
static float launcher_pick(double asked, long w, long h, double *fits)
{
  *fits = fmin(0.95 * h / 976, 0.95 * w / 1120);
  double s = fmin(asked, *fits);
  return (float)(s < 1 ? 1 : s);
}

/* The launcher's DPI function from now on (rcx: the launcher, unused; the scale in xmm0). The
 * first call, in the launcher's thread, reads the work area and logs the scale once. */
float launcher_scale(void *self)
{
  (void)self;
  if (!launcher_s) {
    RECT r = { 0, 0, 0, 0 };
    double fits;
    int ok = SystemParametersInfoA(SPI_GETWORKAREA, 0, &r, 0);
    float s = launcher_pick(launcher_asked, ok ? r.right - r.left : 0, ok ? r.bottom - r.top : 0, &fits);
    launcher_s = s;
    if (!InterlockedExchange(&launcher_logged, 1))
      ui_log("launcher: scale %.3g (asked %g, the work area allows %.3g) at +%llx", s, launcher_asked, fits,
             (unsigned long long)launcher_rva);
  }
  return launcher_s;
}

/* The import slot of `name` in the module at `base` (the first by that name), or 0 */
static uintptr_t import_slot(uintptr_t base, const char *name)
{
  const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(base + ((const IMAGE_DOS_HEADER *)base)->e_lfanew);
  const IMAGE_DATA_DIRECTORY *imp = &nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
  if (!imp->VirtualAddress || !imp->Size) return 0;
  for (const IMAGE_IMPORT_DESCRIPTOR *d = (const IMAGE_IMPORT_DESCRIPTOR *)(base + imp->VirtualAddress); d->Name; d++) {
    if (!d->OriginalFirstThunk) continue;
    const IMAGE_THUNK_DATA64 *names = (const IMAGE_THUNK_DATA64 *)(base + d->OriginalFirstThunk);
    for (int i = 0; names[i].u1.AddressOfData; i++) {
      if (IMAGE_SNAP_BY_ORDINAL64(names[i].u1.Ordinal)) continue;
      const IMAGE_IMPORT_BY_NAME *by = (const IMAGE_IMPORT_BY_NAME *)(base + (uintptr_t)names[i].u1.AddressOfData);
      if (!strcmp((const char *)by->Name, name)) return base + d->FirstThunk + (uintptr_t)i * sizeof(IMAGE_THUNK_DATA64);
    }
  }
  return 0;
}

/* The function, checked: the pattern once, its call at +0x16 goes to an 8-byte getter (lea
 * rax,[rip+x]; ret), and +0x4b calls through MonitorFromWindow's import slot. 0 and a reason
 * otherwise. */
static uintptr_t launcher_find(const uint8_t *text, size_t tlen, uintptr_t tva, uintptr_t monitor_slot, char *why,
                               size_t whylen)
{
  int c;
  ptrdiff_t at = sig_scan(text, tlen, SIG_LAUNCHER_DPI, &c);
  if (at < 0) { snprintf(why, whylen, "its pattern matched %d times, not once (game update?)", c); return 0; }
  ptrdiff_t g = at + LAUNCHER_GETTER_CALL + 5 + sig_rel32(text + at + LAUNCHER_GETTER_CALL + 1);
  if (g < 0 || (size_t)g + 8 > tlen || text[g] != 0x48 || text[g + 1] != 0x8d || text[g + 2] != 0x05 || text[g + 7] != 0xc3) {
    snprintf(why, whylen, "its call at +%x does not go to a getter (lea rax,[rip+x]; ret)", LAUNCHER_GETTER_CALL);
    return 0;
  }
  size_t m = at + LAUNCHER_MONITOR_CALL;
  if (!monitor_slot || m + 6 > tlen || text[m] != 0xff || text[m + 1] != 0x15 ||
      tva + m + 6 + sig_rel32(text + m + 2) != monitor_slot) {
    snprintf(why, whylen, "+%x is not a call through MonitorFromWindow's import slot %p", LAUNCHER_MONITOR_CALL,
             (void *)monitor_slot);
    return 0;
  }
  return tva + at;
}

/* mov rax,<to>; jmp rax */
static void launcher_jump(uint8_t *out, uintptr_t to)
{
  out[0] = 0x48;
  out[1] = 0xb8;
  uint64_t v = to;
  memcpy(out + 2, &v, 8);
  out[10] = 0xff;
  out[11] = 0xe0;
}

static void launcher_install(uintptr_t base)
{
  if (!(cfg.launcher > 0)) {
    ui_log("%s: the launcher's DPI function left as it is (launcher=0)", UI_LAUNCHER);
    return;
  }
  char why[160];
  size_t tlen;
  const uint8_t *text = text_of(base, &tlen);
  uintptr_t site = text ? launcher_find(text, tlen, (uintptr_t)text, import_slot(base, "MonitorFromWindow"), why, sizeof why) : 0;
  if (!site) {
    ui_log("%s: the launcher's DPI function: %s; leaving it as it is", UI_LAUNCHER, text ? why : "no .text section");
    return;
  }
  uint8_t jmp[LAUNCHER_JUMP_LEN];
  launcher_jump(jmp, (uintptr_t)launcher_scale);
  launcher_asked = cfg.launcher;
  launcher_rva = site - base;
  DWORD old, tmp;
  if (!VirtualProtect((void *)site, LAUNCHER_JUMP_LEN, PAGE_EXECUTE_READWRITE, &old)) {
    ui_log("%s: cannot unprotect %p (%lu); leaving it as it is", UI_LAUNCHER, (void *)site, (unsigned long)GetLastError());
    return;
  }
  memcpy((void *)site, jmp, LAUNCHER_JUMP_LEN);
  VirtualProtect((void *)site, LAUNCHER_JUMP_LEN, old, &tmp);
  FlushInstructionCache(GetCurrentProcess(), (void *)site, LAUNCHER_JUMP_LEN);
  ui_log("%s: the launcher's DPI function at +%llx returns launcher=%g, at most what fits the work area", UI_LAUNCHER,
         (unsigned long long)launcher_rva, cfg.launcher);
}

/* ---- critical sections: a spin count sized in time (csspin=, 2026-11-11) ----
 * Wine gives InitializeCriticalSection no spin count, and a critical section without one sleeps
 * (RtlWaitOnAddress, then NtWaitForAlertByThreadId) on every contended enter: dlls/ntdll/sync.c,
 * RtlEnterCriticalSection. GW2 passes a spin count at 3 call sites and none at the rest. With
 * csspin=<us> the exe's import of InitializeCriticalSection goes to cs_init, which calls
 * InitializeCriticalSectionAndSpinCount with as many turns of Wine's spin loop as last that long.
 * A turn's cost depends on what runs the x86 code: under Rosetta a pause is nearly free (2,000
 * turns in 0.48 us, 2026-11-10), under FEX it is something else, so the count comes from timing
 * the loop at load. The import is patched from DllMain, after the loader has bound the exe's
 * imports and before the game's own code runs, so every critical section the game makes this
 * way gets the count. The PE ntdll is not touched. csspin=0, the default, leaves the import
 * table as it is. */
#define CS_SPIN_MAX 0x00ffffffu  /* Windows keeps flags in a spin count's top byte */
#define CS_CAL_US   100          /* the calibration times runs at least this long */

static volatile LONG cs_cal_lock;  /* 0: held, no other waiter, so the loop runs every turn */
static ULONG cs_count;

/* RtlEnterCriticalSection's spin loop (dlls/ntdll/sync.c), on a lock that stays held */
static ULONG cs_wine_spin(ULONG n)
{
  ULONG count;
  for (count = n; count > 0; count--) {
    if (cs_cal_lock > 0) break;
    if (cs_cal_lock == -1 && InterlockedCompareExchange(&cs_cal_lock, 0, -1) == -1) break;
    YieldProcessor();
  }
  return count;
}

/* Turns of that loop per microsecond here: the turns double until one run lasts CS_CAL_US, then
 * the fastest of 5 runs of that length (a preempted run only reads slower). 0 when the clock
 * gives no time: with a counter that stands still the doubling stops at 2^24 turns, about 8 ms
 * in all under Rosetta, since this runs in DllMain. *turns is the run's length. */
static double cs_spin_rate(ULONG *turns)
{
  LARGE_INTEGER f, a, b;
  if (!QueryPerformanceFrequency(&f) || f.QuadPart <= 0) return 0;
  ULONG n = 1024;
  double best = 0;
  for (int run = 0; run < 5;) {
    QueryPerformanceCounter(&a);
    cs_wine_spin(n);
    QueryPerformanceCounter(&b);
    double us = (double)(b.QuadPart - a.QuadPart) * 1e6 / (double)f.QuadPart;
    if (us < CS_CAL_US && !run && n < (1u << 24)) { n *= 2; continue; }
    if (!(us > 0)) return 0;
    if (n / us > best) best = n / us;
    run++;
  }
  *turns = n;
  return best;
}

static void WINAPI cs_init(CRITICAL_SECTION *cs)
{
  InitializeCriticalSectionAndSpinCount(cs, cs_count);
}

/* The images of kernel32 and ntdll, where an import of imports= has to point before it's changed */
static uintptr_t sys_lo[2], sys_hi[2];

static const char *sys_name(uintptr_t p)
{
  static const char *const names[2] = { "kernel32.dll", "ntdll.dll" };
  for (int i = 0; i < 2; i++)
    if (p >= sys_lo[i] && p < sys_hi[i]) return names[i];
  return NULL;
}

/* Points every import of `name` by the module at `base` to `to`, found by the name in its import
 * table, never by address. Returns how many it changed. With `old`, a slot changes only while it
 * holds the pointer the first slot of that name held and that pointer is inside kernel32 or ntdll;
 * *old keeps it (set before the slot changes: the body's way back); each slot gets a log line. */
static int redirect(uintptr_t base, const char *name, uintptr_t to, uintptr_t *old)
{
  const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)base;
  const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(base + dos->e_lfanew);
  const IMAGE_DATA_DIRECTORY *imp = &nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
  if (!imp->VirtualAddress || !imp->Size) return 0;
  int n = 0;
  uintptr_t first = 0;
  int seen = 0;
  for (const IMAGE_IMPORT_DESCRIPTOR *d = (const IMAGE_IMPORT_DESCRIPTOR *)(base + imp->VirtualAddress); d->Name; d++) {
    if (!d->OriginalFirstThunk) continue;  /* no names to match */
    const IMAGE_THUNK_DATA64 *names = (const IMAGE_THUNK_DATA64 *)(base + d->OriginalFirstThunk);
    IMAGE_THUNK_DATA64 *slots = (IMAGE_THUNK_DATA64 *)(base + d->FirstThunk);
    for (int i = 0; names[i].u1.AddressOfData; i++) {
      if (IMAGE_SNAP_BY_ORDINAL64(names[i].u1.Ordinal)) continue;
      const IMAGE_IMPORT_BY_NAME *by = (const IMAGE_IMPORT_BY_NAME *)(base + (uintptr_t)names[i].u1.AddressOfData);
      if (strcmp((const char *)by->Name, name)) continue;
      uintptr_t held = slots[i].u1.Function;
      const char *in = NULL;
      if (old) {
        if (!seen) { seen = 1; first = held; }
        if (held != first) {
          ui_log("imports: %s at +%llx points to %p, not where its first import does (%p); leaving it", name,
                 (unsigned long long)((uintptr_t)&slots[i] - base), (void *)held, (void *)first);
          continue;
        }
        in = sys_name(held);
        if (!in) {
          ui_log("imports: %s at +%llx points to %p, outside kernel32 and ntdll; leaving it", name,
                 (unsigned long long)((uintptr_t)&slots[i] - base), (void *)held);
          continue;
        }
        *old = held;
      }
      DWORD prot, tmp;
      if (!VirtualProtect(&slots[i], sizeof slots[i], PAGE_READWRITE, &prot)) {
        ui_log("cannot unprotect the import of %s at %p (%lu); leaving it", name, (void *)&slots[i],
               (unsigned long)GetLastError());
        continue;
      }
      slots[i].u1.Function = to;
      VirtualProtect(&slots[i], sizeof slots[i], prot, &tmp);
      if (in)
        ui_log("imports: %s at +%llx, %s+%llx, now the addon's", name, (unsigned long long)((uintptr_t)&slots[i] - base),
               in, (unsigned long long)(held - (held >= sys_lo[0] && held < sys_hi[0] ? sys_lo[0] : sys_lo[1])));
      n++;
    }
  }
  return n;
}

static void cs_install(uintptr_t base)
{
  if (!(cfg.csspin > 0) || !cfg.enabled) {
    ui_log("critical sections: left as they are (%s)", cfg.enabled ? "csspin=0" : "enabled=0");
    return;
  }
  ULONG turns = 0;
  double rate = cs_spin_rate(&turns);
  if (!(rate > 0)) { ui_log("critical sections: the clock gave no time for Wine's spin loop; left as they are"); return; }
  double c = cfg.csspin * rate;
  cs_count = c >= CS_SPIN_MAX ? CS_SPIN_MAX : c < 1 ? 1 : (ULONG)(c + 0.5);
  ui_log("critical sections: Wine's spin loop runs %.0f turns a microsecond here (fastest of 5 runs of %lu); "
         "csspin=%g us gives a spin count of %lu%s", rate, (unsigned long)turns, cfg.csspin, (unsigned long)cs_count,
         c >= CS_SPIN_MAX ? ", the most a spin count holds" : "");
  int n = redirect(base, "InitializeCriticalSection", (uintptr_t)cs_init, NULL);
  ui_log("critical sections: redirected %d import%s of InitializeCriticalSection to "
         "InitializeCriticalSectionAndSpinCount(cs, %lu)", n, n == 1 ? "" : "s", (unsigned long)cs_count);
}

/* ---- eight imports in x86 code (imports=, 2026-11-29, #404, docs/adr/0029) ----
 * On the arm64 engine a call from the game into a Windows DLL leaves FEX's translated code and
 * comes back, about 16 ns, and at the busy spot the game thread makes 33,000 such calls a frame to
 * these eight, each a few native instructions. imports.S has an x86 body for each, which FEX runs
 * like the game's own code. With imports=1 the exe's import slots of the eight point at the
 * bodies, with imports=count at entries that count each call first, logged every 5 s. Only the
 * exe's slots change: Wine's own code and every other DLL call kernel32 as before, and the bodies
 * work on the same memory as Wine's functions. Patched from DllMain like csspin=, before the
 * game's code runs. imports=0, the default, leaves the eight slots as they are. */
enum { IMP_BASE_N = 8, IMP_N = 9, IMP_CS_FIRST = 2, IMP_ENTER = 3, IMP_LEAVE = 4, IMP_POP = 5, IMP_SLIST = 5, IMP_QPC = 8 };  /* imp_names' order is imports.S's; 2-4 are CS, 5-7 are SLists, 8 is QPC (fast_qpc=1) */
static const char *const imp_names[IMP_N] = { "GetCurrentThreadId", "TlsGetValue", "TryEnterCriticalSection",
                                              "EnterCriticalSection", "LeaveCriticalSection", "InterlockedPopEntrySList",
                                              "InterlockedPushEntrySList", "QueryDepthSList", "QueryPerformanceCounter" };
enum { QPC_MODE_SERIALIZE = 0, QPC_MODE_RDTSCP = 1 };
extern const uintptr_t imp_bodies[IMP_BASE_N], imp_counted[IMP_BASE_N];  /* imports.S */
extern const uintptr_t imp_barge_cs[3], imp_barge_cs_counted[3];  /* imports.S: barging CS bodies for indices 2..4 */
extern const uintptr_t imp_fast_qpc[2], imp_fast_qpc_counted[2];  /* imports.S: [0]=serialize+rdtsc, [1]=rdtscp */
extern char imp_slist_pop_load[], imp_slist_pop_retry[];
/* read by imports.S: the pointer each slot held (a body's way back), ntdll's
 * RtlpUnWaitCriticalSection, the counts and the loading thread's id */
uintptr_t imp_old[IMP_N], imp_unwait;
volatile LONG64 imp_calls[IMP_N];
LONG64 imp_main_calls[IMP_N];
DWORD imp_main_tid;
static volatile LONG imp_restarts;
static int imp_fast_qpc_active;

/* ---- user-space QueryPerformanceCounter via ordered TSC (fast_qpc=1, #452, docs/adr/0038) ----
 * Read by imports.S's imp_QueryPerformanceCounter_*. Anchored at (qpc_base_tsc, qpc_base_qpc)
 * with fixed-point 128-bit scale (qpc_mul, qpc_shift) where qpc_shift is in [0, 63]. */
uint64_t qpc_base_tsc;
int64_t qpc_base_qpc;
uint64_t qpc_mul;
uint32_t qpc_shift;

_Static_assert(IMP_QPC * sizeof(imp_old[0]) == 64, "imp_old[IMP_QPC] offset for imports.S");

#define QPC_MIN_FREQ      100000ull        /* 100 kHz */
#define QPC_MAX_FREQ      10000000000ull   /* 10 GHz */
#define QPC_MIN_TSC_HZ    1000000ull       /* 1 MHz */
#define QPC_MAX_TSC_HZ    100000000000ull  /* 100 GHz */
#define QPC_VERIFY_US     10000ull         /* 10 ms drift verification against real QPC */
#define QPC_CAL_HALF_US   10000ull         /* two 10 ms halves (20 ms total) when calibrating without CPUID 0x15 */
#define QPC_MAX_DRIFT_PM  4ull             /* 0.4% (4 per 1000), strictly tighter than stress test's 0.5% */
#define QPC_POLL_MAX      (1u << 21)       /* hard cap on spin polls so a stalled clock cannot hang DllMain */

#ifdef UI_SCALE_NATIVE_TEST
static void qpc_cpuid(uint32_t leaf, uint32_t subleaf, uint32_t *eax, uint32_t *ebx, uint32_t *ecx, uint32_t *edx)
{
  test_cpuid(leaf, subleaf, eax, ebx, ecx, edx);
}
static uint64_t qpc_rdtsc_ordered(int mode) { (void)mode; return test_rdtsc(); }
#else
static void qpc_cpuid(uint32_t leaf, uint32_t subleaf, uint32_t *eax, uint32_t *ebx, uint32_t *ecx, uint32_t *edx)
{
  __asm__ volatile ("cpuid" : "=a"(*eax), "=b"(*ebx), "=c"(*ecx), "=d"(*edx) : "a"(leaf), "c"(subleaf));
}
static uint64_t qpc_rdtsc_ordered(int mode)
{
  uint32_t lo, hi;
  if (mode == QPC_MODE_RDTSCP)
    __asm__ volatile ("rdtscp" : "=a"(lo), "=d"(hi) : : "rcx");
  else
    __asm__ volatile (".byte 0x0f, 0x01, 0xe8\n\trdtsc" : "=a"(lo), "=d"(hi));
  return ((uint64_t)hi << 32) | lo;
}
#endif

/* Computes (mul, shift) with shift in [0, 63] so ((delta_tsc * mul) >> shift) approximates
 * delta_tsc * qpf / tsc_hz with up to 64 bits of mantissa precision and zero division on the hot
 * path. Returns 1 on success, 0 if frequencies are out of sanity bounds. */
static int qpc_compute_scale(uint64_t qpf, uint64_t tsc_hz, uint64_t *mul_out, uint32_t *shift_out)
{
  if (qpf < QPC_MIN_FREQ || qpf > QPC_MAX_FREQ) return 0;
  if (tsc_hz < QPC_MIN_TSC_HZ || tsc_hz > QPC_MAX_TSC_HZ) return 0;
  for (int s = 63; s >= 0; s--) {
    unsigned __int128 num = ((unsigned __int128)qpf << s) + (tsc_hz >> 1);
    unsigned __int128 q = num / tsc_hz;
    if (q <= UINT64_MAX) {
      if (q == 0) return 0;
      *mul_out = (uint64_t)q;
      *shift_out = (uint32_t)s;
      return 1;
    }
  }
  return 0;
}

/* C equivalent of imports.S's imp_qpc_scale math for delta >= 0 (used in verification and tests). */
static __attribute__((unused)) int64_t qpc_from_tsc(uint64_t tsc, uint64_t base_tsc, int64_t base_qpc, uint64_t mul,
                                                    uint32_t shift)
{
  uint64_t delta = tsc >= base_tsc ? tsc - base_tsc : 0;
  uint64_t scaled = (uint64_t)(((unsigned __int128)delta * mul) >> shift);
  return base_qpc + (int64_t)scaled;
}

/* Brackets one real QueryPerformanceCounter read between two ordered counter reads, keeping the
 * tightest pair out of 8 tries to discard preemption or first-call JIT jitter. */
static int qpc_bracket(int mode, uint64_t *tsc_out, int64_t *qpc_out)
{
  uint64_t best_gap = UINT64_MAX, best_tsc = 0;
  int64_t best_qpc = 0;
  int ok = 0;
  for (int i = 0; i < 8; i++) {
    uint64_t t0 = qpc_rdtsc_ordered(mode);
    LARGE_INTEGER q;
    if (!QueryPerformanceCounter(&q)) return 0;
    uint64_t t1 = qpc_rdtsc_ordered(mode);
    if (t1 >= t0 && (!ok || (t1 - t0) < best_gap)) {
      best_gap = t1 - t0;
      best_tsc = t0 + ((t1 - t0) >> 1);
      best_qpc = q.QuadPart;
      ok = 1;
    }
  }
  if (!ok) return 0;
  *tsc_out = best_tsc;
  *qpc_out = best_qpc;
  return 1;
}

static int qpc_spin_wait(int64_t start_qpc, int64_t target_ticks)
{
  for (unsigned iter = 0; iter < QPC_POLL_MAX; iter++) {
    for (int j = 0; j < 64; j++) YieldProcessor();
    LARGE_INTEGER q;
    if (!QueryPerformanceCounter(&q)) return 0;
    if (q.QuadPart < start_qpc) return 0;
    if ((uint64_t)(q.QuadPart - start_qpc) >= (uint64_t)target_ticks) return 1;
  }
  return 0;
}

static int qpc_measure_hz(uint64_t qpf, uint64_t tsc_a, int64_t qpc_a, uint64_t tsc_b, int64_t qpc_b,
                          uint64_t *hz_out)
{
  if (tsc_b <= tsc_a || qpc_b <= qpc_a) return 0;
  uint64_t dtsc = tsc_b - tsc_a;
  uint64_t dqpc = (uint64_t)(qpc_b - qpc_a);
  unsigned __int128 hz = ((unsigned __int128)dtsc * qpf + (dqpc >> 1)) / dqpc;
  if (hz < QPC_MIN_TSC_HZ || hz > QPC_MAX_TSC_HZ) return 0;
  *hz_out = (uint64_t)hz;
  return 1;
}

static int qpc_within_permille(uint64_t a, uint64_t b, uint64_t pm)
{
  uint64_t diff = a >= b ? a - b : b - a;
  return (unsigned __int128)diff * 1000 <= (unsigned __int128)b * pm;
}

/* Verifies invariant TSC and an ordered counter-read instruction (RDTSCP or SERIALIZE+RDTSC) via
 * CPUID, determines TSC frequency from CPUID leaf 0x15 or a two-half 20 ms bounded calibration
 * fallback, and verifies the resulting (mul, shift) stays within 0.4% (QPC_MAX_DRIFT_PM) of real
 * QPC over a 10 ms interval before populating qpc_base_tsc, qpc_base_qpc, qpc_mul and qpc_shift. */
static int qpc_calibrate(char *why, size_t whylen, const char **src_out, int *mode_out, uint64_t *tsc_hz_out,
                         uint64_t *qpf_out)
{
  uint32_t eax = 0, ebx = 0, ecx = 0, edx = 0;
  qpc_cpuid(0, 0, &eax, &ebx, &ecx, &edx);
  uint32_t max_basic = eax;
  if (max_basic < 1) { snprintf(why, whylen, "CPUID max basic leaf %u < 1", max_basic); return 0; }
  qpc_cpuid(1, 0, &eax, &ebx, &ecx, &edx);
  if (!(edx & (1u << 4))) { snprintf(why, whylen, "CPUID reports no RDTSC"); return 0; }
  qpc_cpuid(0x80000000u, 0, &eax, &ebx, &ecx, &edx);
  uint32_t max_ext = eax;
  if (max_ext < 0x80000007u) { snprintf(why, whylen, "CPUID lacks leaf 0x80000007"); return 0; }
  qpc_cpuid(0x80000007u, 0, &eax, &ebx, &ecx, &edx);
  if (!(edx & (1u << 8))) { snprintf(why, whylen, "CPUID reports no invariant TSC"); return 0; }

  int has_rdtscp = 0, has_serialize = 0;
  qpc_cpuid(0x80000001u, 0, &eax, &ebx, &ecx, &edx);
  has_rdtscp = (edx & (1u << 27)) != 0;
  if (max_basic >= 7u) {
    qpc_cpuid(7u, 0, &eax, &ebx, &ecx, &edx);
    has_serialize = (edx & (1u << 14)) != 0;
  }
  int mode;
  if (has_rdtscp) mode = QPC_MODE_RDTSCP;
  else if (has_serialize) mode = QPC_MODE_SERIALIZE;
  else {
    snprintf(why, whylen, "CPUID reports neither RDTSCP nor SERIALIZE for ordered counter reads");
    return 0;
  }

  LARGE_INTEGER f;
  if (!QueryPerformanceFrequency(&f) || f.QuadPart < (int64_t)QPC_MIN_FREQ || f.QuadPart > (int64_t)QPC_MAX_FREQ) {
    snprintf(why, whylen, "QueryPerformanceFrequency unavailable or out of bounds");
    return 0;
  }
  uint64_t qpf = (uint64_t)f.QuadPart;

  uint64_t cpuid_hz = 0;
  if (max_basic >= 0x15u) {
    qpc_cpuid(0x15u, 0, &eax, &ebx, &ecx, &edx);
    if (eax != 0 && ebx != 0 && ecx != 0) {
      unsigned __int128 hz = ((unsigned __int128)ecx * ebx + (eax >> 1)) / eax;
      if (hz < QPC_MIN_TSC_HZ || hz > QPC_MAX_TSC_HZ) {
        snprintf(why, whylen, "CPUID leaf 0x15 TSC frequency out of bounds");
        return 0;
      }
      cpuid_hz = (uint64_t)hz;
    }
  }

  uint64_t tsc_a = 0, tsc_b = 0, tsc_hz = 0, mul = 0;
  int64_t qpc_a = 0, qpc_b = 0;
  uint32_t shift = 0;
  if (!qpc_bracket(mode, &tsc_a, &qpc_a)) {
    snprintf(why, whylen, "failed to read initial QPC/TSC bracket");
    return 0;
  }

  int64_t verify_ticks = (int64_t)((qpf * QPC_VERIFY_US + 999999ull) / 1000000ull);
  if (verify_ticks < 1) verify_ticks = 1;
  const char *src;
  if (cpuid_hz) {
    if (!qpc_compute_scale(qpf, cpuid_hz, &mul, &shift)) {
      snprintf(why, whylen, "could not compute fixed-point scale");
      return 0;
    }
    uint64_t measured_hz = 0;
    if (!qpc_spin_wait(qpc_a, verify_ticks) || !qpc_bracket(mode, &tsc_b, &qpc_b) ||
        !qpc_measure_hz(qpf, tsc_a, qpc_a, tsc_b, qpc_b, &measured_hz)) {
      snprintf(why, whylen, "QPC or TSC did not advance during CPUID 0x15 verification");
      return 0;
    }
    uint64_t fast_delta = (uint64_t)qpc_from_tsc(tsc_b, tsc_a, 0, mul, shift);
    uint64_t real_delta = (uint64_t)(qpc_b - qpc_a);
    if (!qpc_within_permille(fast_delta, real_delta, QPC_MAX_DRIFT_PM)) {
      snprintf(why, whylen, "CPUID 0x15 (%llu Hz) disagrees with QPC (%llu Hz, drift > 0.4%%)",
               (unsigned long long)cpuid_hz, (unsigned long long)measured_hz);
      return 0;
    }
    tsc_hz = cpuid_hz;
    src = "CPUID 0x15";
  } else {
    int64_t half = (int64_t)((qpf * QPC_CAL_HALF_US + 999999ull) / 1000000ull);
    if (half < 1) half = 1;
    uint64_t tsc_m = 0, tsc_c = 0, hz1 = 0, hz2 = 0;
    int64_t qpc_m = 0, qpc_c = 0;
    if (!qpc_spin_wait(qpc_a, half) || !qpc_bracket(mode, &tsc_m, &qpc_m) ||
        !qpc_spin_wait(qpc_m, half) || !qpc_bracket(mode, &tsc_b, &qpc_b) ||
        !qpc_measure_hz(qpf, tsc_a, qpc_a, tsc_m, qpc_m, &hz1) ||
        !qpc_measure_hz(qpf, tsc_m, qpc_m, tsc_b, qpc_b, &hz2) ||
        !qpc_measure_hz(qpf, tsc_a, qpc_a, tsc_b, qpc_b, &tsc_hz)) {
      snprintf(why, whylen, "fallback TSC calibration failed to advance within bounds");
      return 0;
    }
    if (!qpc_within_permille(hz1, hz2, QPC_MAX_DRIFT_PM)) {
      snprintf(why, whylen, "fallback TSC calibration unstable (%llu Hz vs %llu Hz)",
               (unsigned long long)hz1, (unsigned long long)hz2);
      return 0;
    }
    if (!qpc_compute_scale(qpf, tsc_hz, &mul, &shift)) {
      snprintf(why, whylen, "could not compute fixed-point scale");
      return 0;
    }
    /* End-to-end 10 ms drift check with the computed (mul, shift) before writing the IAT */
    if (!qpc_spin_wait(qpc_b, verify_ticks) || !qpc_bracket(mode, &tsc_c, &qpc_c) ||
        tsc_c <= tsc_b || qpc_c <= qpc_b) {
      snprintf(why, whylen, "QPC or TSC did not advance during fallback verification");
      return 0;
    }
    uint64_t fast_delta = (uint64_t)qpc_from_tsc(tsc_c, tsc_b, 0, mul, shift);
    uint64_t real_delta = (uint64_t)(qpc_c - qpc_b);
    if (!qpc_within_permille(fast_delta, real_delta, QPC_MAX_DRIFT_PM)) {
      snprintf(why, whylen, "fallback calibration drift exceeds 0.4%% (%llu vs %llu ticks)",
               (unsigned long long)fast_delta, (unsigned long long)real_delta);
      return 0;
    }
    tsc_b = tsc_c;
    qpc_b = qpc_c;
    src = "calibrated";
  }

  if (qpc_b < 0) { snprintf(why, whylen, "negative base QPC"); return 0; }

  qpc_base_tsc = tsc_b;
  qpc_base_qpc = qpc_b;
  qpc_mul = mul;
  qpc_shift = shift;
  *src_out = src;
  *mode_out = mode;
  *tsc_hz_out = tsc_hz;
  *qpf_out = qpf;
  return 1;
}

/* ---- barging exact-sleeper critical section slow paths (barge_cs=1, #451, #464, docs/adr/0037) ----
 * LockCount = S - 1, where S = (sleepers << 2) | (wake << 1) | locked:
 *   -1 (S=0): unlocked, wake=0, 0 sleepers; 0 (S=1): locked, wake=0, 0 sleepers;
 *   4*k - 1 (odd, S=4k): unlocked, wake=0, k sleepers;
 *   4*k (even, S=4k+1): locked, wake=0, k sleepers (a wake is already in flight);
 *   4*k + 2 (even, S=4k+3): locked, wake=1, k sleepers (next Leave wakes one and clears wake).
 * LockSemaphore is never touched (stays NULL for DeleteCriticalSection safety). imports.S runs the
 * uncontended, odd-barging and recursive fast paths inline and tail-calls these helpers on
 * contention or non-zero release. */
typedef LONG (WINAPI *wait_addr_fn)(const volatile void *addr, const void *cmp, SIZE_T size,
                                    const LARGE_INTEGER *timeout);
typedef void (WINAPI *wake_addr_fn)(const volatile void *addr);
static wait_addr_fn imp_wait_addr;
static wake_addr_fn imp_wake_single;

#define BARGE_SPIN_MAIN_US     15    /* the active game thread's spin before sleeping, timed with the TSC (#735) */
#define BARGE_SPIN_MAIN_MAX    131072 /* its most turns, for a TSC that stands still: 15 us are 32,600 on an M5 Max */
#define BARGE_SPIN_MAIN        2048  /* its turns without a calibrated TSC */
#define BARGE_SPIN_WORKER      768   /* covers ~150 ns holds while staying well below BARGE_SPIN_MAIN */
#define BARGE_SPIN_WAKE_MAIN   256   /* post-wake barging spin for the active game thread before re-sleeping */
#define BARGE_SPIN_WAKE_WORKER 128   /* brief post-wake barging spin for workers before re-sleeping */
#define BARGE_S_LOCKED         1u
#define BARGE_S_WAKE           2u
#define BARGE_S_SLEEPER        4u
#define BARGE_TID_SLOTS        256u  /* power of 2; GW2 has ~30 threads hitting exe CS imports */
#define BARGE_TID_MASK         (BARGE_TID_SLOTS - 1u)
#define BARGE_PRIO_LAST        65536u /* power of 2; the last contended enter that reads a thread's priority */
#define BARGE_SETTLE_HITS      64u   /* contended enters at HIGHEST before logging barge_cs: game thread */
/* Protocol bits in SpinCount[63:62] (byte +39, mask 0xc0): 00 undecided, 11 claiming (transient),
 * 10 barging (permanent), 01 Wine (permanent). Wine's InitializeCriticalSectionEx masks SpinCount
 * to 31 bits (so 00 on init) and DeleteCriticalSection ignores SpinCount. */
#define WINE_TAG          ((uintptr_t)1 << 62)
#define BARGE_TAG         ((uintptr_t)2 << 62)
#define CLAIM_TAG         ((uintptr_t)3 << 62)
#define PROTO_MASK        ((uintptr_t)3 << 62)

_Static_assert(offsetof(CRITICAL_SECTION, LockCount) == 8, "LockCount offset");
_Static_assert(offsetof(CRITICAL_SECTION, RecursionCount) == 12, "RecursionCount offset");
_Static_assert(offsetof(CRITICAL_SECTION, OwningThread) == 16, "OwningThread offset");
_Static_assert(offsetof(CRITICAL_SECTION, SpinCount) == 32 && sizeof(((CRITICAL_SECTION *)0)->SpinCount) == 8,
               "SpinCount layout");
_Static_assert(BARGE_TID_SLOTS == 256u, "barge_tid_find_or_add shift assumes 256 slots");
_Static_assert((BARGE_SETTLE_HITS & (BARGE_SETTLE_HITS - 1u)) == 0, "BARGE_SETTLE_HITS power of 2");

/* Game-thread identification for barge_cs (#469, #473, #485): DllMain runs on Gw2-64.exe's idle
 * startup thread (NORMAL), the 17 job workers run at THREAD_PRIORITY_ABOVE_NORMAL (+1), minor
 * helpers run at THREAD_PRIORITY_NORMAL (0), and GW2 runs its game thread plus a few light helper
 * threads at THREAD_PRIORITY_HIGHEST (+2). Cache per-thread priority eligibility in a
 * cache-line-aligned table keyed by tid so the hot path does zero syscalls. GetThreadPriority asks
 * the wineserver (50 to 129 us), so a thread is read at its contended enters 1, 2, 4, 8 and so on
 * up to BARGE_PRIO_LAST, which follows a priority that changes while the thread starts, and never
 * again after that (#735). Keep the single-thread / DllMain fallback until a HIGHEST thread is seen.
 *
 * Every HIGHEST thread keeps the long spin (BARGE_SPIN_MAIN_US / BARGE_SPIN_WAKE_MAIN): in played
 * sessions only a few helpers run at HIGHEST and they rarely contend on locks, so the extra spin is
 * negligible, while the real game thread gets the long spin from its first contended enter without
 * waiting for leadership to settle or risking a helper briefly taking its spin. Only the HIGHEST
 * thread with the most contended enters leads barge_highest_leader / imp_main_tid and logs
 * "barge_cs: game thread <tid>". */
enum {
  BARGE_ELIG_UNKNOWN = 0,
  BARGE_ELIG_WORKER  = 1,  /* prio < THREAD_PRIORITY_HIGHEST (NORMAL, ABOVE_NORMAL, etc.) */
  BARGE_ELIG_HIGHEST = 2,  /* prio >= THREAD_PRIORITY_HIGHEST (+2): gets BARGE_SPIN_MAIN_US / BARGE_SPIN_WAKE_MAIN */
};

typedef struct __attribute__((aligned(64))) {
  DWORD tid;
  uint32_t hits;
  uint32_t high_hits;
  uint8_t elig;
} barge_tid_slot_t;

_Static_assert(sizeof(barge_tid_slot_t) == 64, "barge_tid_slot_t aligned to cache line");

typedef struct __attribute__((aligned(64))) {
  uint64_t leader;
} barge_leader_line_t;

_Static_assert(sizeof(barge_leader_line_t) == 64, "barge_highest_leader isolated to cache line");

static barge_tid_slot_t barge_tid_tab[BARGE_TID_SLOTS];
static DWORD barge_init_tid;
/* Own cache line so leader hit updates never false-share with qpc_* or barge_init_tid.
 * High 32 bits: leading HIGHEST thread's contended enters at HIGHEST; low 32 bits: its tid. */
static barge_leader_line_t barge_highest_leader_line;
#define barge_highest_leader (barge_highest_leader_line.leader)
static DWORD barge_settled_tid;
static volatile LONG barge_highest_seen;
static volatile LONG barge_state_lock;
static uint64_t barge_spin_tsc;  /* BARGE_SPIN_MAIN_US in TSC ticks, 0 without a calibrated TSC */

#ifdef UI_SCALE_NATIVE_TEST
static inline int barge_thread_prio(DWORD tid) { return test_thread_priority(tid); }
static inline uint64_t barge_rdtsc(void) { return test_rdtsc(); }
#else
static inline int barge_thread_prio(DWORD tid) { (void)tid; return GetThreadPriority(GetCurrentThread()); }
static inline uint64_t barge_rdtsc(void) { return __builtin_ia32_rdtsc(); }
#endif

static inline int barge_prio_is_main(int prio)
{
  return prio != THREAD_PRIORITY_ERROR_RETURN && prio >= THREAD_PRIORITY_HIGHEST;
}

static void barge_tid_reset(DWORD init_tid)
{
  memset(barge_tid_tab, 0, sizeof barge_tid_tab);
  __atomic_store_n(&barge_state_lock, 0, __ATOMIC_RELAXED);
  __atomic_store_n(&barge_init_tid, init_tid, __ATOMIC_RELAXED);
  __atomic_store_n(&barge_highest_leader, 0ull, __ATOMIC_RELAXED);
  __atomic_store_n(&barge_settled_tid, 0, __ATOMIC_RELAXED);
  __atomic_store_n(&barge_highest_seen, 0, __ATOMIC_RELAXED);
  __atomic_store_n(&imp_main_tid, init_tid, __ATOMIC_RELEASE);
}

static inline barge_tid_slot_t *barge_tid_find_or_add(DWORD tid)
{
  uint32_t idx = ((uint32_t)tid * 2654435761u) >> 24;
  for (uint32_t i = 0; i < BARGE_TID_SLOTS; i++) {
    barge_tid_slot_t *s = &barge_tid_tab[(idx + i) & BARGE_TID_MASK];
    DWORD cur = __atomic_load_n(&s->tid, __ATOMIC_ACQUIRE);
    if (cur == tid) return s;
    if (cur == 0) {
      DWORD zero = 0;
      if (__atomic_compare_exchange_n(&s->tid, &zero, tid, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
        return s;
      if (zero == tid) return s;
    }
  }
  return NULL;
}

static inline uint64_t barge_cs_overtake_need(DWORD leader_tid, uint32_t leader_hits, DWORD settled_tid)
{
  if (!leader_tid) return 1u;
  if (!settled_tid) return (uint64_t)leader_hits + 1u;
  return (uint64_t)leader_hits + (leader_hits >> 2) + BARGE_SETTLE_HITS;
}

static void barge_cs_mark_highest(DWORD tid)
{
  __atomic_store_n(&barge_highest_seen, 1, __ATOMIC_RELEASE);
  ui_log("barge_cs: thread %04lx at HIGHEST, spin %d%s/%d", (unsigned long)tid,
         barge_spin_tsc ? BARGE_SPIN_MAIN_US : BARGE_SPIN_MAIN, barge_spin_tsc ? " us" : "", BARGE_SPIN_WAKE_MAIN);
}

static void barge_cs_update_leader(DWORD tid, uint32_t high_hits)
{
  int log_game = 0;
  while (InterlockedCompareExchange(&barge_state_lock, 1, 0) != 0) YieldProcessor();
  uint64_t cur = __atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE);
  for (;;) {
    DWORD leader_tid = (DWORD)cur;
    uint32_t leader_hits = (uint32_t)(cur >> 32);
    DWORD settled_tid = __atomic_load_n(&barge_settled_tid, __ATOMIC_RELAXED);
    if (leader_tid == tid) {
      if (high_hits > leader_hits) {
        uint64_t next = ((uint64_t)high_hits << 32) | tid;
        if (!__atomic_compare_exchange_n(&barge_highest_leader, &cur, next, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
          continue;
      }
      if (high_hits >= BARGE_SETTLE_HITS && settled_tid != tid) {
        __atomic_store_n(&barge_settled_tid, tid, __ATOMIC_RELEASE);
        log_game = 1;
      }
      break;
    }
    if ((uint64_t)high_hits < barge_cs_overtake_need(leader_tid, leader_hits, settled_tid))
      break;
    uint64_t next = ((uint64_t)high_hits << 32) | tid;
    if (__atomic_compare_exchange_n(&barge_highest_leader, &cur, next, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
      __atomic_store_n(&imp_main_tid, tid, __ATOMIC_RELEASE);
      if (high_hits >= BARGE_SETTLE_HITS && settled_tid != tid) {
        __atomic_store_n(&barge_settled_tid, tid, __ATOMIC_RELEASE);
        log_game = 1;
      }
      break;
    }
  }
  __atomic_store_n(&barge_state_lock, 0, __ATOMIC_RELEASE);
  if (log_game)
    ui_log("barge_cs: game thread %04lx", (unsigned long)tid);
}

static void barge_cs_unmark_highest(DWORD tid, int prio)
{
  while (InterlockedCompareExchange(&barge_state_lock, 1, 0) != 0) YieldProcessor();
  uint64_t cur = __atomic_load_n(&barge_highest_leader, __ATOMIC_ACQUIRE);
  while ((DWORD)cur == tid) {
    if (__atomic_compare_exchange_n(&barge_highest_leader, &cur, 0ull, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
      __atomic_store_n(&imp_main_tid, 0, __ATOMIC_RELEASE);
      break;
    }
  }
  if (__atomic_load_n(&barge_settled_tid, __ATOMIC_RELAXED) == tid)
    __atomic_store_n(&barge_settled_tid, 0, __ATOMIC_RELEASE);
  __atomic_store_n(&barge_state_lock, 0, __ATOMIC_RELEASE);
  ui_log("barge_cs: thread %04lx left highest priority (prio %d); using worker spin",
         (unsigned long)tid, prio);
}

static int barge_cs_is_main(CRITICAL_SECTION *cs, DWORD tid)
{
  if (!tid || cs == &log_lock) return 0;
  barge_tid_slot_t *slot = barge_tid_find_or_add(tid);
  if (!slot) return tid == __atomic_load_n(&imp_main_tid, __ATOMIC_RELAXED);

  uint32_t hits = ++slot->hits;
  uint8_t elig = slot->elig;
  if (hits <= BARGE_PRIO_LAST && (hits & (hits - 1u)) == 0) {
    int prio = barge_thread_prio(tid);
    uint8_t next_elig = barge_prio_is_main(prio) ? BARGE_ELIG_HIGHEST : BARGE_ELIG_WORKER;
    if (next_elig != elig) {
      slot->elig = next_elig;
      slot->high_hits = 0;
      if (next_elig == BARGE_ELIG_HIGHEST)
        barge_cs_mark_highest(tid);
      else if (elig == BARGE_ELIG_HIGHEST)
        barge_cs_unmark_highest(tid, prio);
    }
    elig = next_elig;
  }

  if (elig == BARGE_ELIG_HIGHEST) {
    uint32_t high_hits = slot->high_hits;
    if (high_hits < UINT32_MAX) slot->high_hits = ++high_hits;

    uint64_t cur = __atomic_load_n(&barge_highest_leader, __ATOMIC_RELAXED);
    DWORD leader_tid = (DWORD)cur;
    uint32_t leader_hits = (uint32_t)(cur >> 32);

    if (tid == leader_tid) {
      DWORD settled_tid = __atomic_load_n(&barge_settled_tid, __ATOMIC_RELAXED);
      if (settled_tid != tid || (high_hits & (BARGE_SETTLE_HITS - 1u)) == 0) {
        while (tid == (DWORD)cur && high_hits > (uint32_t)(cur >> 32)) {
          uint64_t next = ((uint64_t)high_hits << 32) | tid;
          if (__atomic_compare_exchange_n(&barge_highest_leader, &cur, next, 0, __ATOMIC_RELAXED, __ATOMIC_RELAXED))
            break;
        }
      }
      if (tid == (DWORD)cur && high_hits >= BARGE_SETTLE_HITS && settled_tid != tid)
        barge_cs_update_leader(tid, high_hits);
    } else {
      DWORD settled_tid = __atomic_load_n(&barge_settled_tid, __ATOMIC_RELAXED);
      if ((uint64_t)high_hits >= barge_cs_overtake_need(leader_tid, leader_hits, settled_tid))
        barge_cs_update_leader(tid, high_hits);
    }
    return 1;
  }
  return tid == __atomic_load_n(&barge_init_tid, __ATOMIC_RELAXED) &&
         !__atomic_load_n(&barge_highest_seen, __ATOMIC_RELAXED);
}

/* Attempts to acquire from any unlocked (odd) LockCount (-1 -> 0, 3 -> 4, 7 -> 8, ...), preserving
 * wake and exact sleeper count (and arming BARGE_S_WAKE when arm_wake != 0 and sleepers remain).
 * Plain load first so spinners avoid cache-line writes while held. */
static inline int barge_cs_try_lock_ex(volatile LONG *lock, int arm_wake)
{
  LONG c = __atomic_load_n(lock, __ATOMIC_RELAXED);
  while ((c & 1) != 0) {
    uint32_t s = (uint32_t)c + 1u;
    uint32_t next_s = (s | BARGE_S_LOCKED) | (arm_wake && (s & ~3u) ? BARGE_S_WAKE : 0u);
    LONG prev = InterlockedCompareExchange(lock, (LONG)(next_s - 1u), c);
    if (prev == c) return 1;
    c = prev;
  }
  return 0;
}

static inline int barge_cs_try_lock(volatile LONG *lock)
{
  return barge_cs_try_lock_ex(lock, 0);
}

/* The game thread's spin before its first sleep: 1 when it took the lock. FEX turns a pause into a
 * yield, which takes Apple's cores no time, so a count of turns is no measure of the spin: 2,048 of
 * them were over in 0.5 us (#735). */
static int barge_cs_spin_timed(volatile LONG *lock)
{
  uint64_t start = barge_rdtsc();
  for (int i = 0; i < BARGE_SPIN_MAIN_MAX; i++) {
    if (barge_cs_try_lock(lock)) return 1;
    YieldProcessor();
    if (barge_rdtsc() - start >= barge_spin_tsc) break;  /* unsigned, so a TSC that went back ends it too */
  }
  return 0;
}

LONG WINAPI barge_cs_enter_slow(CRITICAL_SECTION *cs, DWORD tid)
{
  volatile LONG *lock = &cs->LockCount;
  int is_main = barge_cs_is_main(cs, tid);
  int spins = is_main ? BARGE_SPIN_MAIN : BARGE_SPIN_WORKER;
  int wake_spins = is_main ? BARGE_SPIN_WAKE_MAIN : BARGE_SPIN_WAKE_WORKER;
  int need_wake = 0;

  if (is_main && barge_spin_tsc) {
    if (barge_cs_spin_timed(lock)) goto acquired;
    spins = 0;
  }
  for (;;) {
    for (int i = 0; i < spins; i++) {
      if (barge_cs_try_lock_ex(lock, need_wake)) goto acquired;
      YieldProcessor();
    }

    /* Register as a sleeper (+BARGE_S_SLEEPER) and arm BARGE_S_WAKE only from a locked (even)
     * state. If unlocked (odd), acquire directly without incrementing sleepers. */
    LONG expected;
    for (;;) {
      LONG c = __atomic_load_n(lock, __ATOMIC_RELAXED);
      if ((c & 1) != 0) {
        uint32_t s = (uint32_t)c + 1u;
        uint32_t next_s = (s | BARGE_S_LOCKED) | (need_wake && (s & ~3u) ? BARGE_S_WAKE : 0u);
        if (InterlockedCompareExchange(lock, (LONG)(next_s - 1u), c) == c) goto acquired;
        continue;
      }
      uint32_t s = (uint32_t)c + 1u;
      if ((s & ~3u) >= 0x7ffffffcu) {
        YieldProcessor();
        continue;
      }
      uint32_t next_s = (s + BARGE_S_SLEEPER) | BARGE_S_WAKE;
      expected = (LONG)(next_s - 1u);
      if (InterlockedCompareExchange(lock, expected, c) == c) break;
    }

    /* Park only while *lock still equals expected (which has LOCKED=1 and WAKE=1, guaranteeing
     * the current holder clears WAKE and calls RtlWakeAddressSingle on release: zero lost wakeups). */
    int waited = 0;
    if (__atomic_load_n(lock, __ATOMIC_RELAXED) == expected) {
      imp_wait_addr(lock, &expected, sizeof(LONG), NULL);
      waited = 1;
    }

    /* Unregister (-BARGE_S_SLEEPER). If unlocked, acquire in the same CAS (arming WAKE only if
     * we entered RtlWaitOnAddress or already carried need_wake and other sleepers remain). If
     * locked, preserve WAKE instead of waking another sleeper while we are awake spinning, and
     * carry need_wake forward so we arm WAKE on acquire or re-sleep: RtlWaitOnAddress returns 0
     * identically on wake and mismatch, so conservatively re-arming guarantees zero lost wakeups. */
    int carry = need_wake | waited;
    int got = 0;
    for (;;) {
      LONG c = __atomic_load_n(lock, __ATOMIC_RELAXED);
      uint32_t s = (uint32_t)c + 1u;
      uint32_t rem = (s & ~3u) - BARGE_S_SLEEPER;
      int unlocked = (s & BARGE_S_LOCKED) == 0;
      uint32_t wake_bit = rem ? ((unlocked && carry) ? BARGE_S_WAKE : (s & BARGE_S_WAKE)) : 0u;
      uint32_t next_s = rem | wake_bit | BARGE_S_LOCKED;
      if (InterlockedCompareExchange(lock, (LONG)(next_s - 1u), c) == c) {
        got = unlocked;
        break;
      }
    }
    if (got) goto acquired;
    need_wake = carry;
    spins = wake_spins;
  }

acquired:
  cs->OwningThread = (HANDLE)(uintptr_t)tid;
  cs->RecursionCount = 1;
  return 0;
}

LONG WINAPI barge_cs_leave_slow(CRITICAL_SECTION *cs)
{
  volatile LONG *lock = &cs->LockCount;
  for (;;) {
    LONG c = __atomic_load_n(lock, __ATOMIC_RELAXED);
    uint32_t s = (uint32_t)c + 1u;
    int wake = (s & BARGE_S_WAKE) != 0;
    uint32_t next_s = s & ~(BARGE_S_LOCKED | BARGE_S_WAKE);
    if (InterlockedCompareExchange(lock, (LONG)(next_s - 1u), c) == c) {
      if (wake) imp_wake_single(lock);
      return 0;
    }
  }
}

/* Fixes an undecided CS's permanent protocol via 00 -> 11 (CLAIM_TAG) before any thread can take
 * the barging path or delegate to Wine:
 *   1  acquired and published BARGE_TAG (10) with LockCount = 0, OwningThread = tid, RecursionCount = 1;
 *   0  already BARGE_TAG (10) (caller proceeds on the barging path);
 *  -1  permanently WINE_TAG (01) (caller delegates to Wine);
 *  -2  claim in progress and is_try != 0 (TryEnter returns FALSE promptly without spinning). */
static int barge_cs_decide(CRITICAL_SECTION *cs, int is_try, DWORD tid)
{
  volatile LONG64 *spin = (volatile LONG64 *)&cs->SpinCount;
  volatile LONG *lock = &cs->LockCount;
  for (;;) {
    uintptr_t s = (uintptr_t)*spin;
    uintptr_t p = s & PROTO_MASK;
    if (p == BARGE_TAG) return 0;
    if (p == WINE_TAG) return -1;
    if (p == CLAIM_TAG) {
      if (is_try) return -2;
      YieldProcessor();
      continue;
    }
    uintptr_t claiming = s | CLAIM_TAG;
    if ((uintptr_t)InterlockedCompareExchange64(spin, (LONG64)claiming, (LONG64)s) != s) continue;
    if (InterlockedCompareExchange(lock, 0, -1) == -1) {
      cs->OwningThread = (HANDLE)(uintptr_t)tid;
      cs->RecursionCount = 1;
      InterlockedExchange64(spin, (LONG64)(s | BARGE_TAG));
      return 1;
    }
    InterlockedExchange64(spin, (LONG64)(s | WINE_TAG));
    return -1;
  }
}

/* 1 when the section was free or already this thread's, now entered (once more) */
static inline int barge_cs_take(CRITICAL_SECTION *cs, DWORD tid)
{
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

BOOL WINAPI barge_cs_untagged_try_enter(CRITICAL_SECTION *cs, DWORD tid)
{
  int r = barge_cs_decide(cs, 1, tid);
  if (r > 0) return 1;
  if (r == -2) return 0;
  if (r == -1) return imp_old[IMP_CS_FIRST] ? ((BOOL (WINAPI *)(CRITICAL_SECTION *))imp_old[IMP_CS_FIRST])(cs) : 0;
  return barge_cs_take(cs, tid);
}

LONG WINAPI barge_cs_untagged_enter(CRITICAL_SECTION *cs, DWORD tid)
{
  int r = barge_cs_decide(cs, 0, tid);
  if (r > 0) return 0;
  if (r == -1) {
    if (imp_old[IMP_ENTER]) ((void (WINAPI *)(CRITICAL_SECTION *))imp_old[IMP_ENTER])(cs);
    return 0;
  }
  return barge_cs_take(cs, tid) ? 0 : barge_cs_enter_slow(cs, tid);
}

LONG WINAPI barge_cs_untagged_leave(CRITICAL_SECTION *cs)
{
  volatile LONG64 *spin = (volatile LONG64 *)&cs->SpinCount;
  for (;;) {
    uintptr_t s = (uintptr_t)*spin;
    uintptr_t p = s & PROTO_MASK;
    if (p == CLAIM_TAG) {
      YieldProcessor();
      continue;
    }
    if (p == 0 && cs->RecursionCount >= 1) {
      if ((uintptr_t)InterlockedCompareExchange64(spin, (LONG64)(s | WINE_TAG), (LONG64)s) != s) continue;
    }
    break;
  }
  if (imp_old[IMP_LEAVE]) ((void (WINAPI *)(CRITICAL_SECTION *))imp_old[IMP_LEAVE])(cs);
  return 0;
}

/* Gathers every IAT slot of TryEnter, Enter and Leave in `base`, verifying all three exist and
 * every slot of each points consistently into kernel32 or ntdll. Returns the total slot count,
 * or 0 and a reason if barge_cs cannot safely own all three together. */
#define MAX_CS_SLOTS 32
typedef struct { IMAGE_THUNK_DATA64 *slot; int idx; uintptr_t held; const char *in; } cs_slot_t;

static int cs_imports_gather(uintptr_t base, cs_slot_t out[MAX_CS_SLOTS], char *why, size_t whylen)
{
  const IMAGE_DOS_HEADER *dos = (const IMAGE_DOS_HEADER *)base;
  const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(base + dos->e_lfanew);
  const IMAGE_DATA_DIRECTORY *imp = &nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
  if (!imp->VirtualAddress || !imp->Size) { snprintf(why, whylen, "no import table"); return 0; }
  int total = 0;
  for (int k = 0; k < 3; k++) {
    const char *name = imp_names[IMP_CS_FIRST + k];
    int seen = 0;
    uintptr_t first = 0;
    for (const IMAGE_IMPORT_DESCRIPTOR *d = (const IMAGE_IMPORT_DESCRIPTOR *)(base + imp->VirtualAddress); d->Name; d++) {
      if (!d->OriginalFirstThunk) continue;
      const IMAGE_THUNK_DATA64 *names = (const IMAGE_THUNK_DATA64 *)(base + d->OriginalFirstThunk);
      IMAGE_THUNK_DATA64 *slots = (IMAGE_THUNK_DATA64 *)(base + d->FirstThunk);
      for (int i = 0; names[i].u1.AddressOfData; i++) {
        if (IMAGE_SNAP_BY_ORDINAL64(names[i].u1.Ordinal)) continue;
        const IMAGE_IMPORT_BY_NAME *by = (const IMAGE_IMPORT_BY_NAME *)(base + (uintptr_t)names[i].u1.AddressOfData);
        if (strcmp((const char *)by->Name, name)) continue;
        uintptr_t held = slots[i].u1.Function;
        if (!seen) first = held;
        seen++;
        if (held != first) { snprintf(why, whylen, "%s has conflicting import slots", name); return 0; }
        const char *in = sys_name(held);
        if (!in) { snprintf(why, whylen, "%s points outside kernel32 and ntdll", name); return 0; }
        if (total >= MAX_CS_SLOTS) { snprintf(why, whylen, "too many critical section import slots"); return 0; }
        out[total++] = (cs_slot_t){ &slots[i], IMP_CS_FIRST + k, held, in };
      }
    }
    if (!seen) { snprintf(why, whylen, "no import of %s", name); return 0; }
  }
  return total;
}

/* Unprotects every CS import slot before modifying any pointer, so a VirtualProtect failure leaves
 * every CS slot untouched instead of mixing barging and Wine protocols. Returns slots changed. */
static int install_barge_cs_slots(uintptr_t base, const cs_slot_t *slots, int nslots, const uintptr_t barge_to[3])
{
  DWORD prots[MAX_CS_SLOTS], tmp;
  for (int s = 0; s < nslots; s++) {
    if (!VirtualProtect(slots[s].slot, sizeof *slots[s].slot, PAGE_READWRITE, &prots[s])) {
      ui_log("cannot unprotect the import of %s at %p (%lu); barge_cs=off (keeping standard CS bodies)",
             imp_names[slots[s].idx], (void *)slots[s].slot, (unsigned long)GetLastError());
      for (int r = s - 1; r >= 0; r--) VirtualProtect(slots[r].slot, sizeof *slots[r].slot, prots[r], &tmp);
      return 0;
    }
  }
  for (int s = 0; s < nslots; s++) {
    imp_old[slots[s].idx] = slots[s].held;
    slots[s].slot->u1.Function = barge_to[slots[s].idx - IMP_CS_FIRST];
  }
  for (int r = nslots - 1; r >= 0; r--) VirtualProtect(slots[r].slot, sizeof *slots[r].slot, prots[r], &tmp);
  for (int s = 0; s < nslots; s++) {
    uintptr_t held = slots[s].held;
    ui_log("imports: %s at +%llx, %s+%llx, now the addon's", imp_names[slots[s].idx],
           (unsigned long long)((uintptr_t)slots[s].slot - base), slots[s].in,
           (unsigned long long)(held - (held >= sys_lo[0] && held < sys_hi[0] ? sys_lo[0] : sys_lo[1])));
  }
  return nslots;
}

/* The SList pop's fault guard: a fault on the one load of the first entry's Next goes back to the
 * header, as Wine's __TRY around the same load does. Any other exception is someone else's. */
static LONG CALLBACK imp_guard(EXCEPTION_POINTERS *e)
{
  if (e->ExceptionRecord->ExceptionCode != EXCEPTION_ACCESS_VIOLATION ||
      e->ContextRecord->Rip != (uintptr_t)imp_slist_pop_load)
    return EXCEPTION_CONTINUE_SEARCH;
  e->ContextRecord->Rip = (uintptr_t)imp_slist_pop_retry;
  InterlockedIncrement(&imp_restarts);
  return EXCEPTION_CONTINUE_EXECUTION;
}

static DWORD WINAPI imp_count_log(LPVOID arg)
{
  (void)arg;
  LONG64 last[IMP_N] = { 0 }, last_main[IMP_N] = { 0 };
  for (;;) {
    Sleep(5000);
    DWORD mtid = __atomic_load_n(&imp_main_tid, __ATOMIC_RELAXED);
    char line[768];
    int n = snprintf(line, sizeof line, "imports, calls in 5 s, all threads / thread %04lx:", (unsigned long)mtid);
    for (int i = 0; i < IMP_N && n < (int)sizeof line; i++) {
      if (i == IMP_QPC && !imp_fast_qpc_active) continue;
      LONG64 c = imp_calls[i], m = imp_main_calls[i];
      n += snprintf(line + n, sizeof line - n, " %s %lld/%lld", imp_names[i], (long long)(c - last[i]),
                    (long long)(m - last_main[i]));
      last[i] = c;
      last_main[i] = m;
    }
    ui_log("%s; SList pops restarted after a fault: %ld in all", line, (long)imp_restarts);
  }
  return 0;
}

static void image_range(const char *dll, int i)
{
  uintptr_t b = (uintptr_t)GetModuleHandleA(dll);
  if (!b) return;
  const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(b + ((const IMAGE_DOS_HEADER *)b)->e_lfanew);
  sys_lo[i] = b;
  sys_hi[i] = b + nt->OptionalHeader.SizeOfImage;
}

static void imp_install(uintptr_t base)
{
  if (!cfg.imports) {
    ui_log("imports: the eight left as they are (imports=0, barge_cs=off, fast_qpc=off)");
    return;
  }
  image_range("kernel32.dll", 0);
  image_range("ntdll.dll", 1);
  HMODULE ntdll = GetModuleHandleA("ntdll.dll");
  imp_unwait = (uintptr_t)GetProcAddress(ntdll, "RtlpUnWaitCriticalSection");
  imp_wait_addr = NULL;
  imp_wake_single = NULL;
  imp_fast_qpc_active = 0;
  int barge = 0, fast_qpc = 0, cs_nslots = 0;
  cs_slot_t cs_slots[MAX_CS_SLOTS];
  if (cfg.barge_cs) {
    char why[160];
    imp_wait_addr = (wait_addr_fn)(uintptr_t)GetProcAddress(ntdll, "RtlWaitOnAddress");
    imp_wake_single = (wake_addr_fn)(uintptr_t)GetProcAddress(ntdll, "RtlWakeAddressSingle");
    if (!imp_wait_addr || !imp_wake_single)
      ui_log("imports: ntdll lacks RtlWaitOnAddress or RtlWakeAddressSingle; barge_cs=off (keeping standard CS bodies)");
    else if (!(cs_nslots = cs_imports_gather(base, cs_slots, why, sizeof why)))
      ui_log("imports: %s; barge_cs=off (keeping standard CS bodies)", why);
    else barge = 1;
  }
  int guard = AddVectoredExceptionHandler(1, imp_guard) != NULL;
  DWORD init_tid = GetCurrentThreadId();
  barge_tid_reset(init_tid);
  const uintptr_t *to = cfg.imports == IMPORTS_COUNT ? imp_counted : imp_bodies;
  const uintptr_t *barge_to = cfg.imports == IMPORTS_COUNT ? imp_barge_cs_counted : imp_barge_cs;
  int total = 0;
  /* the TSC's rate, for fast_qpc's body and for the game thread's spin */
  char tsc_why[160];
  const char *src = NULL;
  int qpc_mode = QPC_MODE_SERIALIZE;
  uint64_t tsc_hz = 0, qpf = 0;
  int tsc_ok = (barge || cfg.fast_qpc) && qpc_calibrate(tsc_why, sizeof tsc_why, &src, &qpc_mode, &tsc_hz, &qpf);
  barge_spin_tsc = tsc_ok ? tsc_hz * BARGE_SPIN_MAIN_US / 1000000u : 0;
  if (barge && !tsc_ok)
    ui_log("barge_cs: no timed spin (%s); the game thread spins %d turns", tsc_why, BARGE_SPIN_MAIN);
  if (barge) {
    int patched = install_barge_cs_slots(base, cs_slots, cs_nslots, barge_to);
    if (patched) total += patched;
    else barge = 0;
  }
  for (int i = 0; i < IMP_BASE_N; i++) {
    if (barge && i >= IMP_CS_FIRST && i <= IMP_LEAVE) continue;
    if (i == IMP_LEAVE && !imp_unwait) {
      ui_log("imports: ntdll has no RtlpUnWaitCriticalSection; leaving %s", imp_names[i]);
      continue;
    }
    if (i >= IMP_SLIST && !guard) { ui_log("imports: no fault guard for the SList pop; leaving %s", imp_names[i]); continue; }
    int n = redirect(base, imp_names[i], to[i], &imp_old[i]);
    if (!n) ui_log("imports: no import of %s changed", imp_names[i]);
    total += n;
  }
  if (cfg.fast_qpc) {
    if (!tsc_ok) {
      ui_log("imports: fast_qpc=off (%s)", tsc_why);
    } else {
      uintptr_t qpc_to = (cfg.imports == IMPORTS_COUNT ? imp_fast_qpc_counted : imp_fast_qpc)[qpc_mode];
      int n = redirect(base, imp_names[IMP_QPC], qpc_to, &imp_old[IMP_QPC]);
      if (n) {
        fast_qpc = 1;
        imp_fast_qpc_active = 1;
        total += n;
        ui_log("imports: fast_qpc=on (%s, %s, tsc=%llu Hz, qpf=%llu Hz, mul=%llu, shift=%u)", src,
               qpc_mode == QPC_MODE_RDTSCP ? "rdtscp" : "serialize+rdtsc",
               (unsigned long long)tsc_hz, (unsigned long long)qpf, (unsigned long long)qpc_mul, qpc_shift);
      } else {
        imp_old[IMP_QPC] = 0;
        ui_log("imports: fast_qpc=off (no import of %s changed)", imp_names[IMP_QPC]);
      }
    }
  }
  ui_log("imports: %d of the game's imports now run in the addon's x86 code%s, barge_cs=%s, fast_qpc=%s, init thread %04lx", total,
         cfg.imports == IMPORTS_COUNT ? ", each call counted" : "", barge ? "on" : "off", fast_qpc ? "on" : "off",
         (unsigned long)init_tid);
  if (cfg.imports == IMPORTS_COUNT && total) {
    HANDLE h = CreateThread(NULL, 0, imp_count_log, NULL, 0, NULL);
    if (h) CloseHandle(h);
  }
}

/* ---- the deferred-update queue's two functions, for queue_lockfree= and queue_probe= ---- */

#define QUEUE_JUMP 16  /* room for a relay or a trampoline in the detours' page */

/* (four integer arguments passed on: more than either function takes) */
typedef uintptr_t (WINAPI *queue_fn)(uintptr_t, uintptr_t, uintptr_t, uintptr_t);

static uintptr_t image_end_of(uintptr_t base)
{
  const IMAGE_NT_HEADERS64 *nt = (const IMAGE_NT_HEADERS64 *)(base + ((const IMAGE_DOS_HEADER *)base)->e_lfanew);
  return base + nt->OptionalHeader.SizeOfImage;
}

/* Both functions and the drain's two gate variables, or 0 and a reason. lo and hi are the image's
 * bounds, where the variables have to be. */
typedef struct { uintptr_t append, drain, gate[2]; } queue_sites_t;

static int queue_find(const uint8_t *text, size_t tlen, uintptr_t lo, uintptr_t hi, queue_sites_t *s, char *why, size_t whylen)
{
  int ca, cd;
  ptrdiff_t a = sig_scan(text, tlen, SIG_QUEUE_APPEND, &ca), d = sig_scan(text, tlen, SIG_QUEUE_DRAIN, &cd);
  if (a < 0 || d < 0) {
    snprintf(why, whylen, "the append's pattern matched %d times and the drain's %d, not once each (game update?)", ca, cd);
    return 0;
  }
  s->append = (uintptr_t)text + a;
  s->drain = (uintptr_t)text + d;
  static const int insn[2] = { QUEUE_GATE1_INSN, QUEUE_GATE2_INSN };
  for (int i = 0; i < 2; i++) {
    s->gate[i] = s->drain + insn[i] + 7 + sig_rel32(text + d + insn[i] + 2);
    if (s->gate[i] < lo || s->gate[i] > hi - 4 || (s->gate[i] & 3)) {
      snprintf(why, whylen, "the drain's gate variable %d is not in the game's image", i + 1);
      return 0;
    }
  }
  return 1;
}

/* The detours' page: a relay to each of my functions (jmp [rip+0] and its address: this DLL can be
 * out of a rel32's reach), then a trampoline for each of the game's, which runs the instructions the
 * jump replaced and goes on after them. The drain's second one reads its gate variable relative to
 * itself, so its displacement is made again for here. 0 when a target is out of reach. */
enum { QUEUE_RELAY_APPEND, QUEUE_RELAY_DRAIN, QUEUE_TRAMP_APPEND, QUEUE_TRAMP_DRAIN, QUEUE_CODES };

static int queue_code(uint8_t *page, const queue_sites_t *s, uintptr_t my_append, uintptr_t my_drain)
{
  static const uint8_t jmp_mem[6] = { 0xff, 0x25, 0, 0, 0, 0 };
  uintptr_t to[2] = { my_append, my_drain };
  memset(page, 0xcc, QUEUE_CODES * QUEUE_JUMP);
  for (int i = 0; i < 2; i++) {
    memcpy(page + i * QUEUE_JUMP, jmp_mem, sizeof jmp_mem);
    memcpy(page + i * QUEUE_JUMP + sizeof jmp_mem, &to[i], sizeof to[i]);
  }
  uint8_t *a = page + QUEUE_TRAMP_APPEND * QUEUE_JUMP, *d = page + QUEUE_TRAMP_DRAIN * QUEUE_JUMP;
  memcpy(a, (const void *)s->append, QUEUE_APPEND_LEN);
  a[QUEUE_APPEND_LEN] = 0xe9;
  memcpy(d, (const void *)s->drain, QUEUE_DRAIN_LEN);
  d[QUEUE_DRAIN_LEN] = 0xe9;
  return put_rel32(a + QUEUE_APPEND_LEN + 1, (uintptr_t)a + QUEUE_APPEND_LEN + 5, s->append + QUEUE_APPEND_LEN) &&
         put_rel32(d + QUEUE_GATE1_INSN + 2, (uintptr_t)d + QUEUE_GATE1_INSN + 7, s->gate[0]) &&
         put_rel32(d + QUEUE_DRAIN_LEN + 1, (uintptr_t)d + QUEUE_DRAIN_LEN + 5, s->drain + QUEUE_DRAIN_LEN);
}

/* Jumps from the game's two functions to mine, whose originals go on through *append_orig and
 * *drain_orig. NULL, or what failed, and then neither function has changed. */
static const char *queue_detour(uintptr_t base, uintptr_t end, const queue_sites_t *s, uintptr_t my_append,
                                uintptr_t my_drain, queue_fn *append_orig, queue_fn *drain_orig)
{
  uint8_t *page = near_page(base, end, 0x1000);
  if (!page) return "no memory near the game for the detours";
  uint8_t ja[QUEUE_APPEND_LEN], jd[QUEUE_DRAIN_LEN];
  memset(ja, 0x90, sizeof ja);
  memset(jd, 0x90, sizeof jd);
  ja[0] = jd[0] = 0xe9;
  DWORD olda, oldd, tmp;
  const char *failed = NULL;
  if (!queue_code(page, s, my_append, my_drain) ||
      !put_rel32(ja + 1, s->append + 5, (uintptr_t)page + QUEUE_RELAY_APPEND * QUEUE_JUMP) ||
      !put_rel32(jd + 1, s->drain + 5, (uintptr_t)page + QUEUE_RELAY_DRAIN * QUEUE_JUMP))
    failed = "the detours are out of reach of the functions";
  else if (!VirtualProtect(page, 0x1000, PAGE_EXECUTE_READ, &tmp))
    failed = "cannot make the detours executable";
  else if (!VirtualProtect((void *)s->append, sizeof ja, PAGE_EXECUTE_READWRITE, &olda))
    failed = "cannot unprotect the append";
  else if (!VirtualProtect((void *)s->drain, sizeof jd, PAGE_EXECUTE_READWRITE, &oldd)) {
    failed = "cannot unprotect the drain";
    VirtualProtect((void *)s->append, sizeof ja, olda, &tmp);
  }
  if (failed) {
    VirtualFree(page, 0, MEM_RELEASE);
    return failed;
  }
  FlushInstructionCache(GetCurrentProcess(), page, QUEUE_CODES * QUEUE_JUMP);
  *append_orig = (queue_fn)(uintptr_t)(page + QUEUE_TRAMP_APPEND * QUEUE_JUMP);
  *drain_orig = (queue_fn)(uintptr_t)(page + QUEUE_TRAMP_DRAIN * QUEUE_JUMP);
  /* both writable: nothing from here on can fail */
  memcpy((void *)s->append, ja, sizeof ja);
  memcpy((void *)s->drain, jd, sizeof jd);
  /* (in reverse: the two can share a page) */
  VirtualProtect((void *)s->drain, sizeof jd, oldd, &tmp);
  VirtualProtect((void *)s->append, sizeof ja, olda, &tmp);
  FlushInstructionCache(GetCurrentProcess(), (void *)s->append, sizeof ja);
  FlushInstructionCache(GetCurrentProcess(), (void *)s->drain, sizeof jd);
  return NULL;
}

/* ---- the queue without its lock (queue_lockfree=, 2026-12-23, #555, docs/adr/0043) ----
 * The game's append takes a lock only to give each entry its place in an order. Mine gives it a slot
 * of a fixed pool with one atomic increment. The drain keeps the lock, since nothing contends for it
 * there, runs the pool's entries in order with the game's own two update functions, then has the
 * game's drain run what didn't fit.
 *
 * An append only returns the entry, and its caller fills it afterwards. The game's threads join
 * before a drain, but I can't prove that for every one of them, so each empty slot carries a marker
 * in the fields a caller writes last, and the drain waits until it is gone. waits= in the log counts
 * those, and in the game it should stay 0.
 *
 * Once the pool is full, every append goes to the game's own list until a drain has emptied both, so
 * the pool and then the list is the order they came in. queue_lockfree=0, the default, leaves both
 * functions as they are. */
#define LOCKFREE_CAP      16384        /* slots: twice the largest batch my probe saw (7,917) */
#define LOCKFREE_LOG_MS   60000        /* a summary line a minute, and none while nothing was drained */
#define LOCKFREE_STUCK_MS 1000         /* an entry unfilled this long is worth a line */
#define OP_EMPTY          0xffffffffu  /* no op the game has */
#define MAX_EMPTY         0x7fa55aa5u  /* a signalling NaN: arithmetic never gives one */

/* The game's entry, on cache lines of its own. Its list links stay unused, since a slot is never on
 * a list. Ops 1 and 2 fill arg1 and arg2 and write op last; op 0 writes op first and max[2] last. */
typedef struct {
  _Alignas(128) uint64_t links[2];
  uint32_t op, unused;
  uintptr_t arg2, arg1, arg3;
  uint32_t min[3], max[3];  /* floats, only passed on */
} queue_slot_t;
_Static_assert(offsetof(queue_slot_t, op) == 0x10 && offsetof(queue_slot_t, arg2) == 0x18 &&
               offsetof(queue_slot_t, arg1) == 0x20 && offsetof(queue_slot_t, arg3) == 0x28 &&
               offsetof(queue_slot_t, min) == 0x30 && offsetof(queue_slot_t, max) == 0x3c &&
               sizeof(queue_slot_t) == 0x80, "the game's entry in a 128-byte slot");

static struct {
  _Alignas(128) uint32_t tail;  /* the next free slot; at cap or above, the pool is full */
  /* everything on this line only under the game's lock */
  _Alignas(128) uint32_t head;  /* the next slot to run */
  int draining;
  LONG64 ran;                   /* entries run from the pool */
  LONG64 spilled, spilled_ran;  /* entries that went to the game's list, and of those the ones run */
  LONG64 drains, aborted;       /* drains that ran, and those a gate stopped before the end */
  LONG64 waits, largest;        /* entries the drain waited for; the most entries of one drain */
  int stuck_logged;
  /* set once, at the install */
  _Alignas(128) queue_slot_t *pool;
  uint32_t cap;
  const volatile LONG *gate[2];
  volatile uintptr_t *list;     /* the first entry of the game's list: 0 or bit 0 set for none */
  void *lock;
  void *(WINAPI *enter)(void **guard, void *lock);  /* the game's own, so what barge_cs= changed is used */
  void (WINAPI *leave)(void *guard);
  void (WINAPI *op0)(uintptr_t, uintptr_t, uintptr_t, const void *min, const void *max);
  void (WINAPI *op12)(uintptr_t, uintptr_t, uint32_t is_op2);
  queue_fn append_orig, drain_orig;
} lockfree = { .cap = LOCKFREE_CAP };
static int lockfree_on;

static uintptr_t WINAPI lockfree_append(void)
{
  for (;;) {
    uint32_t i = __atomic_fetch_add(&lockfree.tail, 1, __ATOMIC_SEQ_CST);
    if (i < lockfree.cap) return (uintptr_t)&lockfree.pool[i];
    void *guard;
    lockfree.enter(&guard, lockfree.lock);
    /* a drain may have reset the pool while I waited: then this entry belongs in it, or it would
     * run after entries that came later */
    if (__atomic_load_n(&lockfree.tail, __ATOMIC_ACQUIRE) < lockfree.cap) { lockfree.leave(guard); continue; }
    __atomic_store_n(&lockfree.tail, lockfree.cap, __ATOMIC_SEQ_CST);  /* so it never wraps */
    uintptr_t entry = lockfree.append_orig(0, 0, 0, 0);                /* the lock is recursive */
    lockfree.spilled++;
    lockfree.leave(guard);
    return entry;
  }
}

static int lockfree_open(void)
{
  return !__atomic_load_n(lockfree.gate[0], __ATOMIC_ACQUIRE) && !__atomic_load_n(lockfree.gate[1], __ATOMIC_ACQUIRE);
}
static int lockfree_listed(void) { uintptr_t e = *lockfree.list; return e && !(e & 1); }
/* The pool's entries not run yet */
static uint32_t lockfree_left(void)
{
  uint32_t t = __atomic_load_n(&lockfree.tail, __ATOMIC_ACQUIRE), h = __atomic_load_n(&lockfree.head, __ATOMIC_RELAXED);
  if (t > lockfree.cap) t = lockfree.cap;
  return t > h ? t - h : 0;  /* (the log's thread can read the two around a reset) */
}

/* Returns the slot's op once its caller has written its last field. The caller only stores to it
 * after its append returned, so it needs nothing this thread holds. */
static uint32_t lockfree_ready(queue_slot_t *s)
{
  DWORD since = 0;
  for (int turn = 0;; turn++) {
    uint32_t op = __atomic_load_n(&s->op, __ATOMIC_ACQUIRE);
    if (op == 1 || op == 2 || (op == 0 && __atomic_load_n(&s->max[2], __ATOMIC_ACQUIRE) != MAX_EMPTY)) return op;
    if (!turn) lockfree.waits++;
    if (turn < 64) { YieldProcessor(); continue; }
    if (turn == 64) { since = GetTickCount(); SwitchToThread(); continue; }
    if (GetTickCount() - since >= LOCKFREE_STUCK_MS) {
      if (!lockfree.stuck_logged) {
        lockfree.stuck_logged = 1;
        ui_log("queue lockfree: slot %u not filled after %d ms, op %x; %s", (unsigned)(s - lockfree.pool), LOCKFREE_STUCK_MS,
               (unsigned)op, op ? "still waiting" : "a real value can equal the marker, so I take it");
      }
      if (!op) return op;
    }
    Sleep(1);
  }
}

static uintptr_t WINAPI lockfree_drain(void)
{
  if (!lockfree_open()) return 0;
  void *guard;
  lockfree.enter(&guard, lockfree.lock);
  if (lockfree.draining) { lockfree.leave(guard); return 0; }  /* called by an entry of the drain below */
  lockfree.draining = 1;
  LONG64 before = lockfree.ran + lockfree.spilled_ran;
  int done = 0;
  while (!done) {
    uint32_t raw = __atomic_load_n(&lockfree.tail, __ATOMIC_ACQUIRE), t = raw < lockfree.cap ? raw : lockfree.cap;
    /* a gate that closes stops it here, and the next drain goes on at head */
    while (lockfree.head < t && lockfree_open()) {
      queue_slot_t *s = &lockfree.pool[lockfree.head];
      uint32_t op = lockfree_ready(s);
      lockfree.head++;
      if (op == 0) lockfree.op0(s->arg1, s->arg2, s->arg3, s->min, s->max);
      else lockfree.op12(s->arg1, s->arg2, op == 2);
      lockfree.ran++;
      /* empty again before the reset below can hand it out */
      s->max[2] = MAX_EMPTY;
      __atomic_store_n(&s->op, OP_EMPTY, __ATOMIC_RELEASE);
    }
    if (lockfree.head < t) break;
    if (lockfree_listed()) {
      lockfree.drain_orig(0, 0, 0, 0);
      if (lockfree_listed()) break;
    }
    lockfree.spilled_ran = lockfree.spilled;
    if (!lockfree_open()) break;
    /* back to the pool's start, unless more came since I read tail: those go first */
    done = __atomic_compare_exchange_n(&lockfree.tail, &raw, 0, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
    if (done) lockfree.head = 0;
  }
  LONG64 n = lockfree.ran + lockfree.spilled_ran - before;
  if (n > lockfree.largest) lockfree.largest = n;
  lockfree.drains++;
  if (!done) lockfree.aborted++;
  lockfree.draining = 0;
  lockfree.leave(guard);
  return 0;
}

/* The counts since the start, one line. Kept by the drain and the full pool's appends, so an append
 * into the pool costs one atomic and no more. */
#define LOCKFREE_GET(f) ((long long)__atomic_load_n(&lockfree.f, __ATOMIC_RELAXED))
static void lockfree_log(const char *when)
{
  uint32_t left = lockfree_left();
  ui_log("queue lockfree, %s: appends %lld, drains %lld, largest batch %lld, spilled %lld, waits %lld, aborted %lld, left %u%s",
         when, LOCKFREE_GET(ran) + LOCKFREE_GET(spilled) + left, LOCKFREE_GET(drains), LOCKFREE_GET(largest),
         LOCKFREE_GET(spilled), LOCKFREE_GET(waits), LOCKFREE_GET(aborted), left,
         lockfree_listed() ? " and more in the game's list" : "");
}

static DWORD WINAPI lockfree_log_thread(LPVOID arg)
{
  (void)arg;
  LONG64 last = 0;
  for (;;) {
    Sleep(LOCKFREE_LOG_MS);
    LONG64 now = LOCKFREE_GET(drains) + LOCKFREE_GET(spilled);
    if (now != last) lockfree_log("so far");
    last = now;
  }
  return 0;
}

static uint64_t queue_body_hash(const uint8_t *code, const queue_body_t *b)
{
  uint64_t h = 0xcbf29ce484222325ull;
  for (int i = 0, d = 0; i < b->len; i++) {
    while (d < b->ndisp && i >= b->disp[d] + 4) d++;
    h = (h ^ (d < b->ndisp && i >= b->disp[d] ? 0 : code[i])) * 0x100000001b3ull;
  }
  return h;
}

/* Where everything the pool uses is (at, by QT_), or 0 and a reason. Only the two patterns are searched
 * for: every address comes from the displacements in the four functions, whose bodies have to be the
 * ones I read (bodies: sigs.h's, or a test's). Only the append's two known callers may call it. */
static int lockfree_find(const uint8_t *text, size_t tlen, uintptr_t lo, uintptr_t hi, const queue_body_t *bodies,
                         queue_sites_t *s, uintptr_t at[QT_N], char *why, size_t whylen)
{
  static const char *const body_name[QB_N] = { "the drain", "the append", "op 0's function", "the end of op 0's function",
                                               "ops 1 and 2's function" };
  static const char *const target[QT_N] = { "gate 1", "gate 2", "the lock", "the list", "the free list", "enter", "leave",
                                            "link", "op 0's function", "ops 1 and 2's function", "the append" };
  if (!queue_find(text, tlen, lo, hi, s, why, whylen)) return 0;
  uintptr_t tlo = (uintptr_t)text, thi = tlo + tlen;
  memset(at, 0, QT_N * sizeof *at);
  at[QT_APPEND] = s->append;
  for (int b = 0, r = 0; b < QB_N; b++) {
    uintptr_t code = (b == QB_DRAIN ? s->drain : b == QB_APPEND ? s->append : at[b == QB_OP12 ? QT_OP12 : QT_OP0]) + bodies[b].start;
    if (code < tlo || code >= thi || thi - code < bodies[b].len) {
      snprintf(why, whylen, "%s is not in the game's code", body_name[b]);
      return 0;
    }
    if (queue_body_hash((const uint8_t *)code, &bodies[b]) != bodies[b].hash) {
      snprintf(why, whylen, "%s is not the code I know (game update?)", body_name[b]);
      return 0;
    }
    for (; r < QUEUE_NREFS && queue_refs[r].body == b; r++) {
      const queue_ref_t *f = &queue_refs[r];
      uintptr_t to = code + f->disp + 4 + f->imm + sig_rel32((const uint8_t *)code + f->disp) - f->add;
      if (!at[f->what]) at[f->what] = to;
      if (at[f->what] != to) {
        snprintf(why, whylen, "%s has another address for %s than the code before it", body_name[b], target[f->what]);
        return 0;
      }
    }
  }
  for (int i = 0; i < QT_N; i++) {
    int code = i >= QT_CODE;
    /* (room for the lock and for a list's header; aligned as the pointers in them are) */
    if (code ? at[i] < tlo || at[i] >= thi : at[i] < lo || at[i] > hi - 0x28 || (at[i] & (i <= QT_GATE2 ? 3 : 7))) {
      snprintf(why, whylen, "%s is not in the game's %s", target[i], code ? "code" : "image");
      return 0;
    }
  }
  const uintptr_t known[2] = { at[QT_OP0] + bodies[QB_OP0_END].start, at[QT_OP12] + QUEUE_OP12_CALL };
  int calls = 0, others = 0;
  for (size_t i = 0; i + 5 <= tlen; i++) {
    if ((text[i] & 0xfe) != 0xe8 || tlo + i + 5 + sig_rel32(text + i + 1) != at[QT_APPEND]) continue;
    if (tlo + i == known[0] || tlo + i == known[1]) calls++;
    else others++;
  }
  if (calls != 2 || others) {
    snprintf(why, whylen, "%d of the append's two callers found, and %d others", calls, others);
    return 0;
  }
  return 1;
}

static const queue_body_t *lockfree_bodies = queue_bodies;  /* (a test has its own) */

static void lockfree_install(uintptr_t base)
{
  if (!cfg.queue_lockfree) { ui_log("queue lockfree: off (queue_lockfree=0)"); return; }
  uintptr_t end = image_end_of(base), at[QT_N];
  char why[160] = "no .text section";
  size_t tlen;
  queue_sites_t s;
  const uint8_t *text = text_of(base, &tlen);
  if (!text || !lockfree_find(text, tlen, base, end, lockfree_bodies, &s, at, why, sizeof why)) {
    ui_log("queue lockfree: %s; neither function changed", why);
    return;
  }
  lockfree.gate[0] = (const volatile LONG *)at[QT_GATE1];
  lockfree.gate[1] = (const volatile LONG *)at[QT_GATE2];
  lockfree.list = (volatile uintptr_t *)(at[QT_LIST] + QUEUE_FIRST);
  if (!lockfree_open() || lockfree_listed()) {
    ui_log("queue lockfree: the queue is already in use; neither function changed");
    return;
  }
  /* (VirtualAlloc's memory starts on a page) */
  size_t size = lockfree.cap * sizeof *lockfree.pool;
  lockfree.pool = VirtualAlloc(NULL, size, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
  if (!lockfree.pool) { ui_log("queue lockfree: no memory for the pool; neither function changed"); return; }
  for (uint32_t i = 0; i < lockfree.cap; i++) {
    lockfree.pool[i].op = OP_EMPTY;
    lockfree.pool[i].max[2] = MAX_EMPTY;
  }
  lockfree.lock = (void *)at[QT_LOCK];
  lockfree.enter = (void *(WINAPI *)(void **, void *))at[QT_ENTER];
  lockfree.leave = (void (WINAPI *)(void *))at[QT_LEAVE];
  lockfree.op0 = (void (WINAPI *)(uintptr_t, uintptr_t, uintptr_t, const void *, const void *))at[QT_OP0];
  lockfree.op12 = (void (WINAPI *)(uintptr_t, uintptr_t, uint32_t))at[QT_OP12];
  const char *failed = queue_detour(base, end, &s, (uintptr_t)lockfree_append, (uintptr_t)lockfree_drain, &lockfree.append_orig,
                                    &lockfree.drain_orig);
  if (failed) {
    VirtualFree(lockfree.pool, 0, MEM_RELEASE);
    lockfree.pool = NULL;
    ui_log("queue lockfree: %s; neither function changed", failed);
    return;
  }
  lockfree_on = 1;
  ui_log("queue lockfree: on, %u slots of %u bytes; the four functions are the ones I know; a line every %d s and one at exit",
         (unsigned)lockfree.cap, (unsigned)sizeof *lockfree.pool, LOCKFREE_LOG_MS / 1000);
  HANDLE h = CreateThread(NULL, 0, lockfree_log_thread, NULL, 0, NULL);
  if (h) CloseHandle(h);
}

/* ---- the deferred-update queue's counting probe (queue_probe=, 2026-12-23, #551, docs/adr/0041) ----
 * In busy scenes nearly half of the job workers' lock sleeps are on one critical section: the workers
 * append small entries to a queue, and the queue is drained once their phase is over. Before I
 * replace that lock I need two facts from a real session: how many entries a drain finds, and
 * whether an append ever overlaps a drain. So this only counts. Two detours (sigs.h,
 * SIG_QUEUE_APPEND and SIG_QUEUE_DRAIN) call the game's own functions, pass their arguments and
 * results through and write nothing of the game's but the two jumps. Both go in or neither does:
 * each pattern has to match exactly once, and both functions are writable before either changes.
 * The jumps are written from DllMain, before the game's code runs. The counters are atomics, so the
 * probe adds no lock. queue_probe=0, the default, leaves both functions as they are.
 *
 * What the overlap counts can't see: the caller fills an entry after the append has returned it, and
 * that store is outside both functions. */
#define PROBE_LOG_MS  60000  /* a summary line a minute, and none while nothing was counted */
#define PROBE_BUCKETS 6
static const LONG probe_le[PROBE_BUCKETS - 1] = { 16, 64, 256, 1024, 4096 };

static queue_fn probe_append_orig, probe_drain_orig;  /* the trampolines */
static const volatile LONG *probe_gate[2];            /* the drain runs while both are 0 */
static int probe_on;

typedef struct {
  /* the appends' cache line, written by every worker */
  _Alignas(64) LONG in_flight;  /* appends entered and not yet returned */
  LONG batch;                   /* appends returned since the last drain that ran */
  LONG64 entered_in_drain;      /* appends that found a drain running when they entered */
  LONG64 returned_in_drain;     /* and when they returned */
  /* the drains' */
  _Alignas(64) LONG draining;   /* drains entered and not yet returned */
  LONG min, max;                /* entries of a drain that found any */
  LONG64 gated;                 /* calls that a gate variable sent straight back */
  LONG64 drains, filled;        /* calls that ran, and those that found entries */
  LONG64 drained;               /* entries of all of them */
  LONG64 with_append;           /* drains that found an append in flight at their entry or exit */
  LONG64 gate_closed;           /* drains whose gate was closed again when they returned */
  LONG64 hist[PROBE_BUCKETS];
} probe_t;
static probe_t probe;

#define PROBE_ADD(p, n) __atomic_add_fetch((p), (n), __ATOMIC_SEQ_CST)
#define PROBE_GET(p)    __atomic_load_n((p), __ATOMIC_SEQ_CST)

static int probe_bucket(LONG n)
{
  int i = 0;
  while (i < PROBE_BUCKETS - 1 && n > probe_le[i]) i++;
  return i;
}

/* One drain that ran, with the n entries appended since the one before it */
static void probe_batch(LONG n)
{
  PROBE_ADD(&probe.drains, 1);
  if (n <= 0) return;
  PROBE_ADD(&probe.filled, 1);
  PROBE_ADD(&probe.drained, n);
  PROBE_ADD(&probe.hist[probe_bucket(n)], 1);
  LONG v = PROBE_GET(&probe.min);
  while ((!v || n < v) && !__atomic_compare_exchange_n(&probe.min, &v, n, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST)) {}
  v = PROBE_GET(&probe.max);
  while (n > v && !__atomic_compare_exchange_n(&probe.max, &v, n, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST)) {}
}

/* Each side counts itself in before it looks at the other, so of an append and a drain that overlap
 * at least the later one sees the other. */
static uintptr_t WINAPI probe_append(uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d)
{
  PROBE_ADD(&probe.in_flight, 1);
  if (PROBE_GET(&probe.draining)) PROBE_ADD(&probe.entered_in_drain, 1);
  uintptr_t r = probe_append_orig(a, b, c, d);
  if (PROBE_GET(&probe.draining)) PROBE_ADD(&probe.returned_in_drain, 1);
  PROBE_ADD(&probe.batch, 1);
  PROBE_ADD(&probe.in_flight, -1);
  return r;
}

static int probe_open(void) { return !PROBE_GET(probe_gate[0]) && !PROBE_GET(probe_gate[1]); }

/* The function makes the same two reads right after these. A call that finds the gate closed drains
 * nothing, so it counts as gated alone and the batch goes on. */
static uintptr_t WINAPI probe_drain(uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d)
{
  if (!probe_open()) {
    PROBE_ADD(&probe.gated, 1);
    return probe_drain_orig(a, b, c, d);
  }
  PROBE_ADD(&probe.draining, 1);
  int overlap = PROBE_GET(&probe.in_flight) != 0;
  LONG n = __atomic_exchange_n(&probe.batch, 0, __ATOMIC_SEQ_CST);
  uintptr_t r = probe_drain_orig(a, b, c, d);
  overlap |= PROBE_GET(&probe.in_flight) != 0;
  if (overlap) PROBE_ADD(&probe.with_append, 1);
  if (!probe_open()) PROBE_ADD(&probe.gate_closed, 1);
  PROBE_ADD(&probe.draining, -1);
  probe_batch(n);
  return r;
}

/* The counts since the start, one line */
static void probe_log(const char *when)
{
  LONG64 filled = PROBE_GET(&probe.filled), drained = PROBE_GET(&probe.drained), h[PROBE_BUCKETS];
  for (int i = 0; i < PROBE_BUCKETS; i++) h[i] = PROBE_GET(&probe.hist[i]);
  ui_log("queue probe, %s: %lld appends; %lld drains, %lld with entries, %lld more calls gated; entries a drain "
         "min %ld avg %.1f max %ld; drains by entries: <=16 %lld, <=64 %lld, <=256 %lld, <=1024 %lld, <=4096 %lld, "
         ">4096 %lld; overlap: %lld appends entered in a drain, %lld returned in one, %lld drains with an append in "
         "flight, %lld drains whose gate closed", when, (long long)(drained + PROBE_GET(&probe.batch)),
         (long long)PROBE_GET(&probe.drains), (long long)filled, (long long)PROBE_GET(&probe.gated),
         (long)PROBE_GET(&probe.min), filled ? (double)drained / filled : 0.0, (long)PROBE_GET(&probe.max),
         (long long)h[0], (long long)h[1], (long long)h[2], (long long)h[3], (long long)h[4], (long long)h[5],
         (long long)PROBE_GET(&probe.entered_in_drain), (long long)PROBE_GET(&probe.returned_in_drain),
         (long long)PROBE_GET(&probe.with_append), (long long)PROBE_GET(&probe.gate_closed));
}

static DWORD WINAPI probe_log_thread(LPVOID arg)
{
  (void)arg;
  LONG64 last = 0;
  for (;;) {
    Sleep(PROBE_LOG_MS);
    LONG64 now = PROBE_GET(&probe.drained) + PROBE_GET(&probe.batch) + PROBE_GET(&probe.drains);
    if (now != last) probe_log("so far");
    last = now;
  }
  return 0;
}

static void probe_install(uintptr_t base)
{
  if (!cfg.queue_probe) { ui_log("queue probe: off (queue_probe=0)"); return; }
  if (lockfree_on) { ui_log("queue probe: off, the lock-free pool has the same two functions (queue_lockfree=1)"); return; }
  uintptr_t end = image_end_of(base);
  char why[160];
  size_t tlen;
  queue_sites_t s;
  const uint8_t *text = text_of(base, &tlen);
  if (!text || !queue_find(text, tlen, base, end, &s, why, sizeof why)) {
    ui_log("queue probe: %s; neither function changed", text ? why : "no .text section");
    return;
  }
  probe_gate[0] = (const volatile LONG *)s.gate[0];
  probe_gate[1] = (const volatile LONG *)s.gate[1];
  const char *failed = queue_detour(base, end, &s, (uintptr_t)probe_append, (uintptr_t)probe_drain, &probe_append_orig,
                                    &probe_drain_orig);
  if (failed) { ui_log("queue probe: %s; neither function changed", failed); return; }
  probe_on = 1;
  ui_log("queue probe: on, the append's and the drain's patterns matched once each; it only counts, a line every %d s and "
         "one at exit", PROBE_LOG_MS / 1000);
  HANDLE h = CreateThread(NULL, 0, probe_log_thread, NULL, 0, NULL);
  if (h) CloseHandle(h);
}

static DWORD WINAPI worker(LPVOID arg)
{
  (void)arg;
  if (!locate()) { ui_log("writing nothing this session"); return 0; }
  if (cfg.cinema) cine_install();
  else ui_log("cinema text: left as it is (cinema=0)");

  enum { WAITING, APPLIED, STOPPED } state = WAITING;
  uint64_t stopped_sig = 0;
  int tries = 0, last_size = 99, active_logged = 0, hint_logged = 0;
  float last_inv = -1;
  uint64_t last_cache = 0;
  uint32_t last_family = 0xffffffffu;
  DWORD applied_at = 0;
  for (;; Sleep(state == WAITING ? POLL_MS : IDLE_MS)) {
    if (!rd32(ctx + FC_LOADED)) {
      if (state == APPLIED) ui_log("font table unloaded; waiting for it to load again");
      if (state != WAITING) tries = 0;
      state = WAITING;
      continue;
    }
    table_t t;
    char why[160];
    int shape = read_table(&t, 0, why, sizeof why);
    uint64_t sig = shape ? table_sig(&t) : 0;

    if (state == APPLIED && (sig != applied_sig || !still_applied())) {
      if (sig != applied_sig) ui_log("font table reloaded; checking again");
      state = WAITING;
      tries = 0;
    }
    if (state == STOPPED && sig && sig != stopped_sig) {
      ui_log("font table reloaded; checking again");
      state = WAITING;
      tries = 0;
    }
    if (state == WAITING) {
      int r = try_apply(tries == 0);
      if (r == APPLY_OK) {
        state = APPLIED;
        applied_at = GetTickCount();
        active_logged = hint_logged = 0;
      } else if (r == APPLY_FAIL || ++tries > RETRIES) {
        if (r == APPLY_RETRY) ui_log("check failed: the scale never matched the table; writing nothing");
        state = STOPPED;
        stopped_sig = sig;
      }
    }

    /* the game's view, for the log */
    int32_t size = (int32_t)rd32(ctx + FC_SIZE);
    float inv = rdf(ctx + FC_INV_SCALE);
    if (size != last_size || inv != last_inv) {
      float w = rdf(ui_w), h = rdf(ui_h);
      ui_log("Interface Size %d: scale %.4f, UI %.0fx%.0f", size + 1, inv > 0 ? 1 / inv : 0, w, h);
      log_cache();
      last_size = size;
      last_inv = inv;
      if (state == APPLIED && size == LARGER && fabs(1.0 / inv - new_scale) < 1e-3 && !active_logged) {
        ui_log("active: Larger at scale %.4f (was %.4f), UI %.0fx%.0f", new_scale, old_scale, w, h);
        if (w < 1024 || h < 768) ui_log("warning: UI %.0fx%.0f is below 1024x768; lower scale= in the ini", w, h);
        active_logged = 1;
      }
    }
    cine_watch();
    /* every later change of the built fonts, and of the family (language) */
    uint64_t csig = cache_sig();
    uint32_t family = rd32(ctx + FC_FAMILY);
    if (csig != last_cache || family != last_family) {
      if (family != last_family) ui_log("font family %u", family);
      if (last_cache) log_cache();
      last_cache = csig;
      last_family = family;
    }
    if (state == APPLIED && size == LARGER && !active_logged && !hint_logged &&
        GetTickCount() - applied_at > 3000 && fabs(1.0 / inv - old_scale) < 1e-3) {
      ui_log("Larger still shows scale %.4f: select another Interface Size, then Larger", old_scale);
      hint_logged = 1;
    }
  }
}

/* At load in the game, from DllMain: before the game's own code makes its first critical section.
 * The config, csspin=, imports=, launcher=, queue_lockfree= and queue_probe=. 1 when the font worker (the font table, the cinema
 * detour) should start. enabled=0 (the app's, with the larger interface off: #415, docs/adr/0030) is
 * the eight import slots, the launcher's scale and the queue's pool or probe alone: no spin count, no worker, so nothing reads
 * or writes the font table and the cinema code stays as it is. gw2om.sh installs the addon with enabled=0 only when the DLL
 * holds UI_IMPORTS_ONLY: an addon from before this would watch the font table instead. */
#define UI_IMPORTS_ONLY "gw2-on-mac ui-scale imports-only"
static int ui_scale_load(uintptr_t base)
{
  read_config();
  if (!cfg.enabled)
    ui_log("%s: enabled=0, so the eight import slots (imports=), the launcher's scale (launcher=) and the queue's pool or "
           "probe (queue_lockfree=, queue_probe=), nothing else",
           UI_IMPORTS_ONLY);
  cs_install(base);
  imp_install(base);
  launcher_install(base);
  lockfree_install(base);  /* before the probe, which only goes in without it */
  probe_install(base);
  return cfg.enabled;
}

/* At exit, from DllMain: the pool's or the probe's last counts. Every other thread is gone by then, and Wine never
 * waits for a critical section during shutdown, so a log lock one of them held can't stop it. */
void ui_scale_stop(void)
{
  if (lockfree_on) lockfree_log("at exit");
  if (probe_on) probe_log("at exit");
}

void ui_scale_start(HINSTANCE self)
{
  InitializeCriticalSection(&log_lock);
  DWORD n = GetModuleFileNameA(self, dir, MAX_PATH);
  while (n && dir[n - 1] != '\\') n--;
  dir[n] = 0;
  WCHAR exe[MAX_PATH];
  n = GetModuleFileNameW(NULL, exe, MAX_PATH);
  if (n < 11 || lstrcmpiW(exe + n - 11, L"\\Gw2-64.exe")) {
    ui_log("not Gw2-64.exe; doing nothing");
    return;
  }
  ui_log("gw2-on-mac ui-scale, loaded as version.dll");
  if (!ui_scale_load((uintptr_t)GetModuleHandleW(NULL))) return;
  HANDLE h = CreateThread(NULL, 0, worker, NULL, 0, NULL);
  if (h) CloseHandle(h);
}
