// callsites: finds the hot call sites of one Gw2-64.exe again in another build of it (#416), for my
// FEX's FEX_INLINECALLS (#408). A list names its sites as offsets of the calls' return addresses
// from the image base (FEX_INLINECALLSITES), so it holds for one build only. A patch moves code but
// mostly leaves functions' bytes alone, so each site becomes a pattern: whole instructions around
// its direct call (E8 rel32), with every rel32 and RIP-relative disp32 masked, as few as make it
// unique in its exe, plus the first instructions of the callee, masked the same way. In another
// build a site is found where its pattern matches exactly once, the call there still goes to a
// callee that matches, and it is an instruction its function's start (.pdata) decodes to.
//
//   callsites make <exe> <list>               the pattern file of <list>'s sites in <exe>, on
//                                             stdout. It refuses a site that isn't a direct call
//                                             or whose pattern can't be made unique within its
//                                             function (a function the exe has several copies
//                                             of), naming each on stderr
//   callsites resolve <exe> <patterns> <out>  writes the sites the patterns find in <exe> to <out>
//                                             as a list (one hex offset a line, ascending) and
//                                             prints "<found> <the list's sites>". Exit 1 when
//                                             <exe> isn't an x86-64 PE, 2 on bad arguments or a
//                                             bad pattern file
//
// The pattern file: "# <patterns> of <the list's sites> ..." first, then a line per site,
// "<call> <anchor> <pattern> <callee>": the call's offset in the pattern, the offset of 4 unmasked
// bytes the scan looks up first, and the bytes in hex with ".." for a masked byte. Another line
// starting with # is a comment. It holds call sites' masked bytes only, nothing that runs.
//
// A callee that is a thunk (jmp rel32 first) matches any thunk: its pattern is E9 and a masked
// operand. 46 of the 2026-11-24 list's sites call one.
//
// The instruction decoder knows instruction lengths and where a 4-byte relative operand sits, not
// what an instruction does. Code it can't decode ends a function's region (make) or a callee's
// pattern; a site it can't reach from its function's start (.pdata) is refused.
#include <sys/types.h>
#include <fts.h>
#ifdef __APPLE__
#include <CommonCrypto/CommonDigest.h>
#endif
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAXPAT 256  // a site's pattern, at most
#define SIGWANT 12  // a callee's pattern stops at a ret or jmp, or once it has this many bytes
#define MAXSIG 32

// --- The decoder

// decode: the length of the x86-64 instruction at p (n bytes there), or -1 for one it doesn't
// know or that runs past n. *rel is the offset of its rel32 or RIP-relative disp32, or -1. *end
// is 1 for an instruction that doesn't fall through (ret, jmp, int3, ud2).
static int decode(const uint8_t *p, size_t n, int *rel, int *end)
{
    size_t i = 0, imm = 0;
    int o16 = 0, a32 = 0, f2 = 0, rexw = 0, map = 0, vex = 0, modrm = 1, reg = 0, mod = 3, relimm = 0;
    uint8_t op;
    *rel = -1;
    *end = 0;
    for (;; i++) {
        if (i >= n || i > 14) return -1;
        op = p[i];
        if (op == 0x66) o16 = 1;
        else if (op == 0x67) a32 = 1;
        else if (op == 0xf2) f2 = 1;
        else if (op != 0xf0 && op != 0xf2 && op != 0xf3 && op != 0x2e && op != 0x36 && op != 0x3e && op != 0x26 && op != 0x64 && op != 0x65) break;
    }
    if ((op & 0xf0) == 0x40) {
        rexw = (op >> 3) & 1;
        if (++i >= n) return -1;
        op = p[i];
    }
    i++;
    if (op == 0xc4 || op == 0xc5 || op == 0x62) {  // VEX, EVEX (always so in 64-bit mode)
        size_t k = op == 0xc5 ? 1 : op == 0xc4 ? 2 : 3;
        if (i + k >= n) return -1;
        map = op == 0xc5 ? 1 : op == 0xc4 ? (p[i] & 0x1f) : (p[i] & 0x07);
        if (map < 1 || map > 3) return -1;
        i += k;
        op = p[i++];
        vex = 1;
    } else if (op == 0x0f) {
        if (i >= n) return -1;
        op = p[i++];
        map = 1;
        if (op == 0x38 || op == 0x3a) {
            if (i >= n) return -1;
            map = op == 0x38 ? 2 : 3;
            op = p[i++];
        }
    }
    if (map == 0) {
        switch (op) {
        case 0x06: case 0x07: case 0x0e: case 0x16: case 0x17: case 0x1e: case 0x1f: case 0x27:
        case 0x2f: case 0x37: case 0x3f: case 0x60: case 0x61: case 0x82: case 0x9a: case 0xce:
        case 0xd4: case 0xd5: case 0xd6: case 0xea:
            return -1;
        }
        if (op == 0x8f && i < n && (p[i] & 0x38)) return -1;  // AMD's XOP, not pop
        if (op < 0x40) modrm = (op & 7) < 4;
        else modrm = op == 0x63 || op == 0x69 || op == 0x6b || (op >= 0x80 && op <= 0x8f) || op == 0xc0 || op == 0xc1 ||
                     op == 0xc6 || op == 0xc7 || (op >= 0xd0 && op <= 0xd3) || (op >= 0xd8 && op <= 0xdf) || op == 0xf6 ||
                     op == 0xf7 || op == 0xfe || op == 0xff;
        if (op < 0x40 && (op & 7) == 4) imm = 1;
        else if (op < 0x40 && (op & 7) == 5) imm = o16 && !rexw ? 2 : 4;
        else if (op == 0x68 || op == 0x69 || op == 0x81 || op == 0xa9 || op == 0xc7) imm = o16 && !rexw ? 2 : 4;
        else if (op == 0x6a || op == 0x6b || op == 0x80 || op == 0x83 || op == 0xa8 || (op >= 0xb0 && op <= 0xb7) ||
                 op == 0xc0 || op == 0xc1 || op == 0xc6 || op == 0xcd || (op >= 0xe4 && op <= 0xe7) ||
                 (op >= 0x70 && op <= 0x7f) || (op >= 0xe0 && op <= 0xe3) || op == 0xeb)
            imm = 1;
        else if (op >= 0xb8 && op <= 0xbf) imm = rexw ? 8 : o16 ? 2 : 4;
        else if (op >= 0xa0 && op <= 0xa3) imm = a32 ? 4 : 8;
        else if (op == 0xc2 || op == 0xca) imm = 2;
        else if (op == 0xc8) imm = 3;
        else if (op == 0xe8 || op == 0xe9) imm = 4, relimm = 1;
        *end = op == 0xc3 || op == 0xc2 || op == 0xcb || op == 0xca || op == 0xe9 || op == 0xeb || op == 0xcc;
    } else if (map == 1) {
        if (vex) modrm = op != 0x77;
        else modrm = !(op == 0x05 || op == 0x06 || op == 0x07 || op == 0x08 || op == 0x09 || op == 0x0b || op == 0x0e ||
                       (op >= 0x30 && op <= 0x37) || op == 0x77 || (op >= 0x80 && op <= 0x8f) || op == 0xa0 || op == 0xa1 ||
                       op == 0xa2 || op == 0xa8 || op == 0xa9 || op == 0xaa || (op >= 0xc8 && op <= 0xcf));
        if (!vex && op >= 0x80 && op <= 0x8f) imm = 4, relimm = 1;
        else if (!vex && op == 0x78 && (o16 || f2)) imm = 2;  // extrq, insertq (SSE4a)
        else if ((op >= 0x70 && op <= 0x73) || op == 0xc2 || op == 0xc4 || op == 0xc5 || op == 0xc6 ||
                 (!vex && (op == 0xa4 || op == 0xac || op == 0xba || op == 0x0f)))
            imm = 1;
        *end = !vex && op == 0x0b;
    } else if (map == 3) {
        imm = 1;
    }
    if (modrm) {
        uint8_t m;
        if (i >= n) return -1;
        m = p[i++];
        mod = m >> 6;
        reg = (m >> 3) & 7;
        if (mod != 3) {
            size_t disp = mod == 1 ? 1 : mod == 2 ? 4 : 0;
            if ((m & 7) == 4) {
                if (i >= n) return -1;
                if (mod == 0 && (p[i] & 7) == 5) disp = 4;
                i++;
            } else if (mod == 0 && (m & 7) == 5) {
                *rel = (int)i;
                disp = 4;
            }
            i += disp;
        }
        if (map == 0 && op == 0xf6 && reg < 2) imm = 1;
        else if (map == 0 && op == 0xf7 && reg < 2) imm = o16 && !rexw ? 2 : 4;
        else if (map == 0 && op == 0xc7 && m == 0xf8) {  // xbegin rel32 (rel16 with 66: unknown)
            if (o16) return -1;
            relimm = 1;
        }
        if (map == 0 && op == 0xff && (reg == 4 || reg == 5)) *end = 1;
    }
    if (relimm) *rel = (int)i;
    i += imm;
    return i > n ? -1 : (int)i;
}

// --- The image

struct sec { uint32_t va, vsz, raw, rawsz, ch; };
struct img {
    uint8_t *d;
    size_t n;
    int nsec;
    struct sec s[96];
    uint32_t pdata, npdata;
};

static uint16_t rd16(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }
static uint32_t rd32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }

// load: reads an x86-64 PE32+ image; 0 on success
static int load(const char *path, struct img *im)
{
    FILE *f = fopen(path, "rb");
    long sz;
    uint32_t pe, opt, nopt, ndir;
    memset(im, 0, sizeof *im);
    if (!f) return -1;
    if (fseek(f, 0, SEEK_END) != 0 || (sz = ftell(f)) < 0x200 || fseek(f, 0, SEEK_SET) != 0) { fclose(f); return -1; }
    im->n = (size_t)sz;
    im->d = malloc(im->n);
    if (!im->d || fread(im->d, 1, im->n, f) != im->n) { fclose(f); return -1; }
    fclose(f);
    if (im->d[0] != 'M' || im->d[1] != 'Z') return -1;
    pe = rd32(im->d + 0x3c);
    if ((size_t)pe + 24 + 112 > im->n || memcmp(im->d + pe, "PE\0\0", 4) != 0 || rd16(im->d + pe + 4) != 0x8664) return -1;
    im->nsec = rd16(im->d + pe + 6);
    nopt = rd16(im->d + pe + 20);
    opt = pe + 24;
    if (rd16(im->d + opt) != 0x20b || im->nsec > 96 || (size_t)opt + nopt + 40u * (unsigned)im->nsec > im->n) return -1;
    ndir = rd32(im->d + opt + 108);
    for (int k = 0; k < im->nsec; k++) {
        const uint8_t *h = im->d + opt + nopt + 40 * k;
        struct sec *s = &im->s[k];
        s->vsz = rd32(h + 8), s->va = rd32(h + 12), s->rawsz = rd32(h + 16), s->raw = rd32(h + 20), s->ch = rd32(h + 36);
        if (s->vsz && s->rawsz > s->vsz) s->rawsz = s->vsz;
        if (s->raw > im->n) s->rawsz = 0;
        else if (s->rawsz > im->n - s->raw) s->rawsz = (uint32_t)(im->n - s->raw);
    }
    if (ndir > 3 && 112 + 32 <= nopt) {  // the exception directory: RUNTIME_FUNCTION entries of 12 bytes
        im->pdata = rd32(im->d + opt + 112 + 24);
        im->npdata = rd32(im->d + opt + 112 + 28) / 12;
    }
    return 0;
}

// at: the bytes at <rva> and how many follow in its section's raw data (*avail), or NULL. exec:
// only in an executable section
static const uint8_t *at(const struct img *im, uint32_t rva, size_t *avail, int exec)
{
    for (int k = 0; k < im->nsec; k++) {
        const struct sec *s = &im->s[k];
        if (rva >= s->va && rva - s->va < s->rawsz && (!exec || (s->ch & 0x20000000))) {
            *avail = s->rawsz - (rva - s->va);
            return im->d + s->raw + (rva - s->va);
        }
    }
    return NULL;
}

// --- Patterns

struct pat {
    int len, call, anchor, clen;
    uint8_t b[MAXPAT], m[MAXPAT];  // m: 1 for a byte that has to match
    uint8_t cb[MAXSIG], cm[MAXSIG];
    int count;
    uint32_t where;  // the call's rva at the last match
};

// mask_insn: marks an instruction's bytes to match, all but its relative operand
static void mask_insn(uint8_t *m, int len, int rel)
{
    memset(m, 1, (size_t)len);
    if (rel >= 0) memset(m + rel, 0, 4);
}

// callee_sig: the callee's pattern for the call at <c>: its instructions up to a ret or jmp or
// SIGWANT bytes; 0 if not even its first instruction decodes
static int callee_sig(const struct img *im, uint32_t c, struct pat *p)
{
    size_t avail;
    const uint8_t *q = at(im, c, &avail, 1);
    uint32_t t;
    int len = 0, rel, end = 0;
    if (!q || avail < 5 || q[0] != 0xe8) return 0;
    t = c + 5 + rd32(q + 1);
    q = at(im, t, &avail, 1);
    if (!q) return 0;
    while (!end && len < SIGWANT) {
        int l = decode(q + len, avail - (size_t)len, &rel, &end);
        if (l < 0 || len + l > MAXSIG) break;
        memcpy(p->cb + len, q + len, (size_t)l);
        mask_insn(p->cm + len, l, rel);
        len += l;
    }
    p->clen = len;
    return len > 0;
}

static int callee_ok(const struct img *im, const uint8_t *call, uint32_t crva, const struct pat *p)
{
    size_t avail;
    const uint8_t *q = at(im, crva + 5 + rd32(call + 1), &avail, 1);
    if (!q || avail < (size_t)p->clen) return 0;
    for (int k = 0; k < p->clen; k++)
        if (p->cm[k] && q[k] != p->cb[k]) return 0;
    return 1;
}

// The scan: a bitmap of the anchors' hashes skips most positions, then a sorted table of
// (anchor, pattern) finds the patterns to compare
struct key { uint32_t v; int k; };
static int keycmp(const void *a, const void *b)
{
    const struct key *x = a, *y = b;
    return x->v < y->v ? -1 : x->v > y->v ? 1 : x->k - y->k;
}
#define HBITS 24
static uint32_t hash(uint32_t v) { return (v * 2654435761u) >> (32 - HBITS); }

// scan: counts each pattern's matches (all of them when only is NULL, else those with only[k])
static void scan(const struct img *im, struct pat *ps, int np, const char *only)
{
    struct key *keys = malloc(sizeof *keys * (size_t)(np ? np : 1));
    uint8_t *bits = calloc(1u << (HBITS - 3), 1);
    int nk = 0;
    if (!keys || !bits) { perror("callsites"); exit(2); }
    for (int k = 0; k < np; k++) {
        ps[k].count = 0;
        if (only && !only[k]) continue;
        keys[nk].v = rd32(ps[k].b + ps[k].anchor);
        keys[nk++].k = k;
        bits[hash(rd32(ps[k].b + ps[k].anchor)) >> 3] |= (uint8_t)(1 << (hash(rd32(ps[k].b + ps[k].anchor)) & 7));
    }
    qsort(keys, (size_t)nk, sizeof *keys, keycmp);
    for (int s = 0; s < im->nsec; s++) {
        const struct sec *sec = &im->s[s];
        const uint8_t *d = im->d + sec->raw;
        if (!(sec->ch & 0x20000000) || sec->rawsz < 4) continue;
        for (size_t i = 0; i + 4 <= sec->rawsz; i++) {
            uint32_t v = rd32(d + i), h = hash(v);
            int lo = 0, hi = nk;
            if (!(bits[h >> 3] & (1 << (h & 7)))) continue;
            while (lo < hi) {
                int mid = (lo + hi) / 2;
                if (keys[mid].v < v) lo = mid + 1; else hi = mid;
            }
            for (; lo < nk && keys[lo].v == v; lo++) {
                struct pat *p = &ps[keys[lo].k];
                size_t st;
                int k;
                if (i < (size_t)p->anchor) continue;
                st = i - (size_t)p->anchor;
                if (st + (size_t)p->len > sec->rawsz) continue;
                for (k = 0; k < p->len; k++)
                    if (p->m[k] && d[st + k] != p->b[k]) break;
                if (k < p->len || !callee_ok(im, d + st + p->call, sec->va + (uint32_t)(st + p->call), p)) continue;
                p->count++;
                p->where = sec->va + (uint32_t)(st + p->call);
            }
        }
    }
    free(keys);
    free(bits);
}

// --- make

struct site {
    uint32_t ret;     // the list's offset: the call's return address
    const uint8_t *code;  // its function's region, as region() checked it
    uint32_t *start;      // the instructions of the region from its start
    uint8_t *ilen;
    int8_t *irel;
    int nins, call, lo, hi, state;  // state: 0 pending, 1 unique, -1 refused
    const char *why;
};

// region: the instructions of the .pdata region around the call at <c>, decoded from its start
// until its end or the first that doesn't decode; s->call is the call's index, or -1 when no
// instruction starts there
static void region(const struct img *im, uint32_t c, struct site *s)
{
    size_t avail;
    uint32_t lo = 0, hi = im->npdata, b, e;
    const uint8_t *pd = at(im, im->pdata, &avail, 0), *q;
    s->call = -1;
    if (!pd || avail < (size_t)hi * 12) { s->why = "no .pdata"; return; }
    while (lo < hi) {  // the last entry that begins at or before c
        uint32_t mid = (lo + hi) / 2;
        if (rd32(pd + 12 * mid) <= c) lo = mid + 1; else hi = mid;
    }
    if (lo == 0 || c >= rd32(pd + 12 * (lo - 1) + 4)) { s->why = "in no function of .pdata"; return; }
    b = rd32(pd + 12 * (lo - 1)), e = rd32(pd + 12 * (lo - 1) + 4);
    q = at(im, b, &avail, 1);
    if (!q || avail < e - b) { s->why = "its function isn't in an executable section"; return; }
    s->code = q;
    s->start = malloc(sizeof *s->start * (e - b));
    s->ilen = malloc(e - b);
    s->irel = malloc(e - b);
    if (!s->start || !s->ilen || !s->irel) { perror("callsites"); exit(2); }
    for (uint32_t o = 0; o < e - b;) {
        int rel, end, l = decode(q + o, e - b - o, &rel, &end);
        if (l < 0) break;
        if (b + o == c) s->call = s->nins;
        s->start[s->nins] = b + o, s->ilen[s->nins] = (uint8_t)l, s->irel[s->nins++] = (int8_t)rel;
        o += (uint32_t)l;
    }
    if (s->call < 0) s->why = "not on an instruction its function's start decodes to";
}

// window: the pattern of instructions [lo, hi) of a site; 0 when it has no 4 unmasked bytes in a row
static int window(const struct site *s, struct pat *p)
{
    int run = 0, best = 0;
    p->len = 0;
    for (int k = s->lo; k < s->hi; k++) {
        memcpy(p->b + p->len, s->code + (s->start[k] - s->start[0]), s->ilen[k]);
        mask_insn(p->m + p->len, s->ilen[k], s->irel[k]);
        if (k == s->call) p->call = p->len;
        p->len += s->ilen[k];
    }
    p->anchor = -1;
    for (int k = 0; k < p->len; k++) {  // the longest run of matched bytes, its first 4
        run = p->m[k] ? run + 1 : 0;
        if (run >= 4 && run > best) best = run, p->anchor = k - run + 1;
    }
    return p->anchor >= 0;
}

// grow: one more instruction, after the window and before it in turn; 0 when it can't
static int grow(struct site *s, int len)
{
    int after = s->hi < s->nins && len + s->ilen[s->hi] <= MAXPAT;
    int before = s->lo > 0 && len + s->ilen[s->lo - 1] <= MAXPAT;
    if (after && (!before || (s->hi - s->call) <= (s->call - s->lo))) s->hi++;
    else if (before) s->lo--;
    else return 0;
    return 1;
}

static void put_hex(const uint8_t *b, const uint8_t *m, int n)
{
    for (int k = 0; k < n; k++) {
        if (m[k]) printf("%02x", b[k]);
        else fputs("..", stdout);
    }
}

static int make(const char *exe, const char *list)
{
    struct img im;
    struct site *ss;
    struct pat *ps;
    char *pend, line[64];
    int n = 0, cap = 2048, bad = 0, left;
    FILE *f;
    if (load(exe, &im) != 0) { fprintf(stderr, "callsites: %s isn't an x86-64 PE\n", exe); return 1; }
    if (!(f = fopen(list, "r"))) { perror(list); return 2; }
    ss = calloc((size_t)cap, sizeof *ss);
    while (ss && fgets(line, sizeof line, f)) {
        char *e;
        unsigned long v = strtoul(line, &e, 16);
        if (e == line || (*e != '\n' && *e != '\0') || v < 5 || v > 0xffffffffUL) { fprintf(stderr, "callsites: %s: not an offset: %s", list, line); return 2; }
        if (n == cap) ss = realloc(ss, sizeof *ss * (size_t)(cap *= 2));
        if (ss) memset(&ss[n], 0, sizeof *ss), ss[n++].ret = (uint32_t)v;
    }
    fclose(f);
    ps = calloc((size_t)(n ? n : 1), sizeof *ps);
    pend = calloc((size_t)(n ? n : 1), 1);
    if (!ss || !ps || !pend) { perror("callsites"); return 2; }
    for (int k = 0; k < n; k++) {
        size_t avail;
        const uint8_t *q = at(&im, ss[k].ret - 5, &avail, 1);
        ss[k].why = NULL;
        if (!q || avail < 5 || q[0] != 0xe8) ss[k].why = "no direct call before it";
        else if (!callee_sig(&im, ss[k].ret - 5, &ps[k])) ss[k].why = "its callee doesn't decode";
        else region(&im, ss[k].ret - 5, &ss[k]);
        if (ss[k].why) { ss[k].state = -1; continue; }
        ss[k].lo = ss[k].call, ss[k].hi = ss[k].call + 1;
    }
    // each round: the pending sites' windows grow until they have an anchor, a scan counts their
    // matches, and those that match more than once grow by an instruction
    for (;;) {
        left = 0;
        for (int k = 0; k < n; k++) {
            pend[k] = ss[k].state == 0;
            if (!pend[k]) continue;
            while (!window(&ss[k], &ps[k]))
                if (!grow(&ss[k], ps[k].len)) { ss[k].state = -1, ss[k].why = "no 4 unmasked bytes in a row"; pend[k] = 0; break; }
            left += pend[k];
        }
        if (!left) break;
        scan(&im, ps, n, pend);
        for (int k = 0; k < n; k++) {
            if (!pend[k]) continue;
            if (ps[k].count == 1 && ps[k].where == ss[k].ret - 5) ss[k].state = 1;
            else if (ps[k].count < 1) ss[k].state = -1, ss[k].why = "its pattern doesn't match itself";
            else if (!grow(&ss[k], ps[k].len)) ss[k].state = -1, ss[k].why = "no unique pattern within its function";
        }
    }
    for (int k = 0; k < n; k++)
        if (ss[k].state < 0) fprintf(stderr, "callsites: site %x: %s\n", ss[k].ret, ss[k].why), bad++;
    if (bad) fprintf(stderr, "callsites: %d of %d sites refused\n", bad, n);
    printf("# %d of %d sites (callsites make, #416). A line: <call> <anchor> <pattern> <callee>\n", n - bad, n);
    for (int k = 0; k < n; k++) {
        if (ss[k].state < 0) continue;
        printf("%d %d ", ps[k].call, ps[k].anchor);
        put_hex(ps[k].b, ps[k].m, ps[k].len);
        putchar(' ');
        put_hex(ps[k].cb, ps[k].cm, ps[k].clen);
        putchar('\n');
    }
    return 0;
}

// --- resolve

static int get_hex(const char *s, uint8_t *b, uint8_t *m, int max)
{
    int n = 0;
    for (; s[0] && s[0] != ' ' && s[0] != '\n'; s += 2, n++) {
        unsigned v;
        if (n >= max || !s[1]) return -1;
        if (s[0] == '.' && s[1] == '.') { b[n] = 0, m[n] = 0; continue; }
        if (sscanf(s, "%2x", &v) != 1 || !strchr("0123456789abcdef", s[0]) || !strchr("0123456789abcdef", s[1])) return -1;
        b[n] = (uint8_t)v, m[n] = 1;
    }
    return n;
}

static int u32cmp(const void *a, const void *b)
{
    uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b;
    return x < y ? -1 : x > y;
}

static int resolve(const char *exe, const char *patterns, const char *out)
{
    struct img im;
    struct pat *ps = NULL;
    uint32_t *sites;
    char line[2048];
    int n = 0, cap = 0, found = 0, u = 0, total = -1, a, end = 0;
    FILE *f = fopen(patterns, "r"), *o;
    if (!f) { perror(patterns); return 2; }
    while (fgets(line, sizeof line, f)) {
        char *sp1, *sp2, *sp3;
        struct pat *p;
        if (line[0] == '#') {
            if (total < 0 && sscanf(line, "# %6d of %6d", &a, &total) != 2) total = -1;
            continue;
        }
        if (n == cap && !(ps = realloc(ps, sizeof *ps * (size_t)(cap = cap ? cap * 2 : 2048)))) { perror("callsites"); return 2; }
        p = &ps[n];
        sp1 = strchr(line, ' ');
        sp2 = sp1 ? strchr(sp1 + 1, ' ') : NULL;
        sp3 = sp2 ? strchr(sp2 + 1, ' ') : NULL;
        if (!sp3 || line[0] < '0' || line[0] > '9' || sscanf(line, "%4d %4d%n", &p->call, &p->anchor, &end) != 2 || line + end != sp2 || (p->len = get_hex(sp2 + 1, p->b, p->m, MAXPAT)) < 0 ||
            (p->clen = get_hex(sp3 + 1, p->cb, p->cm, MAXSIG)) < 1 || p->call < 0 || p->call > p->len - 5 ||
            p->b[p->call] != 0xe8 || !p->m[p->call] || p->anchor < 0 || p->anchor > p->len - 4 ||
            !p->m[p->anchor] || !p->m[p->anchor + 1] || !p->m[p->anchor + 2] || !p->m[p->anchor + 3]) {
            fprintf(stderr, "callsites: %s: a bad line: %s", patterns, line);
            return 2;
        }
        n++;
    }
    fclose(f);
    if (load(exe, &im) != 0) { fprintf(stderr, "callsites: %s isn't an x86-64 PE\n", exe); return 1; }
    scan(&im, ps, n, NULL);
    sites = malloc(sizeof *sites * (size_t)(n ? n : 1));
    if (!sites) { perror("callsites"); return 2; }
    for (int k = 0; k < n; k++)
        if (ps[k].count == 1) {  // (and the call an instruction its function's start decodes to)
            struct site s = {0};
            region(&im, ps[k].where, &s);
            if (s.call >= 0) sites[found++] = ps[k].where + 5;
            free(s.start), free(s.ilen), free(s.irel);
        }
    qsort(sites, (size_t)found, sizeof *sites, u32cmp);
    for (int k = 0; k < found; k++)  // (a site two patterns find counts once)
        if (u == 0 || sites[k] != sites[u - 1]) sites[u++] = sites[k];
    if (!(o = fopen(out, "w"))) { perror(out); return 2; }
    for (int k = 0; k < u; k++) fprintf(o, "%x\n", sites[k]);
    if (fclose(o) != 0) { perror(out); return 2; }
    printf("%d %d\n", u, total < n ? n : total);
    return 0;
}

static int read_at(FILE *f, off_t offset, void *data, size_t size)
{
    return !fseeko(f, offset, SEEK_SET) && fread(data, 1, size, f) == size;
}

static void export_names(FILE *f)
{
    uint8_t h[64];
    if (!read_at(f, 0, h, sizeof h) || memcmp(h, "MZ", 2)) return;
    off_t pe = rd32(h + 60), opt = pe + 24;
    if (!read_at(f, pe, h, 26) || memcmp(h, "PE\0\0", 4)) return;
    unsigned sections = rd16(h + 6), magic = rd16(h + 24);
    off_t table = opt + rd16(h + 20);
    if (magic != 523 && magic != 267) return;
    if (!read_at(f, opt + (magic == 523 ? 112 : 96), h, 8)) return;
    uint32_t rva = rd32(h), size = rd32(h + 4);
    if (!rva || !size || size > 65536) return;
    for (unsigned i = 0; i < sections && i < 96; i++) {
        if (!read_at(f, table + i * 40, h, 24)) return;
        uint32_t va = rd32(h + 12), vs = rd32(h + 8), raw = rd32(h + 16);
        if (rva < va || rva - va >= (vs > raw ? vs : raw)) continue;
        if (fseeko(f, (off_t)rd32(h + 20) + (rva - va), SEEK_SET)) return;
        for (uint32_t j = 0; j < size; j++) {
            int c = getc(f);
            if (c == EOF) break;
            putchar(c ? c : '\n');
        }
        return;
    }
}

static int name_char(unsigned char c)
{
    return (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
}

struct names {
    char **items;
    size_t count, capacity;
};

static void remember(struct names *names, char *word)
{
    size_t lo = 0, hi = names->count;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        int order = strcmp(word, names->items[mid]);
        if (!order) return;
        if (order < 0) hi = mid;
        else lo = mid + 1;
    }
    if (names->count == names->capacity) {
        names->capacity = names->capacity ? names->capacity * 2 : 32;
        names->items = realloc(names->items, names->capacity * sizeof *names->items);
        if (!names->items) exit(2);
    }
    memmove(names->items + lo + 1, names->items + lo, (names->count - lo) * sizeof *names->items);
    if (!(names->items[lo] = strdup(word))) exit(2);
    names->count++;
}

static int dxmt_names(char *dir, const char *prefix)
{
    char *paths[] = {dir, NULL};
    FTS *tree = fts_open(paths, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
    if (!tree) return 2;
    FTSENT *entry;
    struct names names = {0};
    unsigned char buf[65536], prev = 0;
    char *word = NULL;
    size_t len = 0, capacity = 0, n, start = strlen(prefix);
    if (!start) return 2;
    while ((entry = fts_read(tree))) {
        if (entry->fts_info != FTS_F || entry->fts_namelen < 4 ||
            strcmp(entry->fts_name + entry->fts_namelen - 4, ".dll")) continue;
        FILE *f = fopen(entry->fts_accpath, "rb");
        if (!f) continue;
        while ((n = fread(buf, 1, sizeof buf, f))) {
            const unsigned char *p = buf, *end = buf + n;
            while (p < end) {
                if (!len) {
                    p = memchr(p, prefix[0], (size_t)(end - p));
                    if (!p) break;
                    if (name_char(p == buf ? prev : p[-1])) { p++; continue; }
                }
                unsigned char c = *p++;
                if (!name_char(c)) {
                    if (len >= start) { word[len] = 0; remember(&names, word); }
                    len = 0;
                } else if (len < start && c != (unsigned char)prefix[len]) {
                    len = 0;
                } else {
                    if (len + 1 >= capacity) {
                        capacity = capacity ? capacity * 2 : 64;
                        if (!(word = realloc(word, capacity))) exit(2);
                    }
                    word[len++] = (char)c;
                }
            }
            prev = buf[n - 1];
        }
        fclose(f);
    }
    fts_close(tree);
    if (len >= start) { word[len] = 0; remember(&names, word); }
    free(word);
    for (size_t i = 0; i < names.count; i++) {
        puts(names.items[i]);
        free(names.items[i]);
    }
    free(names.items);
    return 0;
}

#ifdef __APPLE__
static int sha256(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f) return 1;
    CC_SHA256_CTX hash;
    unsigned char buf[65536], digest[CC_SHA256_DIGEST_LENGTH];
    size_t n;
    CC_SHA256_Init(&hash);
    while ((n = fread(buf, 1, sizeof buf, f))) CC_SHA256_Update(&hash, buf, (CC_LONG)n);
    int failed = ferror(f);
    if (fclose(f) || failed) return 1;
    CC_SHA256_Final(digest, &hash);
    for (size_t i = 0; i < sizeof digest; i++) printf("%02x", digest[i]);
    puts("");
    return 0;
}
#endif

int main(int argc, char **argv)
{
    if (argc == 3 && !strcmp(argv[1], "exports")) {
        FILE *f = fopen(argv[2], "rb");
        if (f) { export_names(f); fclose(f); }
        return 0;
    }
    // (<prefix>: a name's start, DXMT_ without it; Mullion's names start with MULLION_. Its first
    // letter may not come again in it, since the scan never goes back)
    if ((argc == 3 || argc == 4) && !strcmp(argv[1], "dxmt-names")) return dxmt_names(argv[2], argc == 4 ? argv[3] : "DXMT_");
#ifdef __APPLE__
    if (argc == 3 && !strcmp(argv[1], "sha256")) return sha256(argv[2]);
#endif
    if (argc == 4 && strcmp(argv[1], "make") == 0) return make(argv[2], argv[3]);
    if (argc == 5 && strcmp(argv[1], "resolve") == 0) return resolve(argv[2], argv[3], argv[4]);
    fprintf(stderr, "usage: callsites make <exe> <list> | resolve <exe> <patterns> <out> | dxmt-names <dir> [<prefix>] | exports <dll> | sha256 <file>\n");
    return 2;
}
