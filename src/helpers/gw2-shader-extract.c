// gw2-shader-extract: finds compiled D3D shaders (DXBC containers) by their SHA-1 in a player's own
// game files, which it only reads (docs/adr/0061). It writes no shader to disk: the ones asked for
// go to stdout, for the program on the other end of the pipe.
//
//   gw2-shader-extract [--recipes <db>] [--seed <file>] [--index <file>] <exe> [<archive>]
//                      < <SHA-1s, one in hex a line>
//
// What it looks for is what stdin asks for, with the shaders of --recipes, Mullion's recipes_d3d11.db
// (jdrly/mullion, src/winemetal/unix/mullion_recipes.h), and of --seed, a MULLD11S file
// (src/d3d11/d3d11_pipeline_replay.cpp): both name a shader by a record of 60 bytes. With either of
// them stdin may be empty.
//
// stdout is one record per shader found, in no order: its SHA-1 (20 bytes), its length (4 bytes,
// little-endian) and that many bytes. A record of 24 zero bytes ends it; without one the stream was
// cut short. Exit 0 with that end, whether or not every shader was found (stderr says how many), 1
// when a file can't be read or isn't what it should be, 2 on bad arguments or a bad list on stdin.
//
// --index keeps the archive's shaders as SHA-1s and entry numbers, no shader itself, so the next run
// decodes only the entries it needs. It holds for one state of the archive's file table, and a
// missing, damaged or outdated one is made again. One that can't be written costs only the time.
//
// Nothing in the files is trusted: every offset and length is checked against what was really read,
// and a container goes out only if the SHA-1 of its bytes is one that was asked for. So an entry
// that stops decoding halfway still gives the containers that were whole before that point.
#ifndef __APPLE__
#define _GNU_SOURCE
#endif
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sqlite3.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#define SHA1_LEN 20
#define MAX_EXE (1u << 29)
#define MAX_TABLE (1u << 28)
#define MAX_ENTRY (1u << 26)  // an entry of the archive, packed or not
#define MAX_WANTED (1u << 20)
#define MAX_SEED (1u << 26)   // Mullion's own limit
#define MAX_PLACES 10000000   // in an index, so it stays under MAX_TABLE
#define MAX_CHUNKS 64
#define MAX_THREADS 8

static uint32_t le32(const uint8_t *p)
{
    return p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}
static uint64_t le64(const uint8_t *p) { return le32(p) | (uint64_t)le32(p + 4) << 32; }
static void put32(uint8_t *p, uint32_t v)
{
    for (int i = 0; i < 4; i++) p[i] = (uint8_t)(v >> 8 * i);
}

// --- SHA-1: the system's on a Mac, and FIPS 180-4's for the tests on Linux

#ifdef __APPLE__
#include <CommonCrypto/CommonDigest.h>
static void sha1(const uint8_t *p, size_t n, uint8_t out[SHA1_LEN]) { CC_SHA1(p, (CC_LONG)n, out); }
#else
static uint32_t rol(uint32_t v, int n) { return v << n | v >> (32 - n); }
static void sha1_block(uint32_t h[5], const uint8_t *p)
{
    uint32_t w[80], a = h[0], b = h[1], c = h[2], d = h[3], e = h[4];
    for (int i = 0; i < 16; i++) w[i] = __builtin_bswap32(le32(p + 4 * i));
    for (int i = 16; i < 80; i++) w[i] = rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    for (int i = 0; i < 80; i++) {
        uint32_t f = i < 20 ? ((b & c) | (~b & d)) + 0x5a827999 : i < 40 ? (b ^ c ^ d) + 0x6ed9eba1
            : i < 60 ? ((b & c) | (b & d) | (c & d)) + 0x8f1bbcdc : (b ^ c ^ d) + 0xca62c1d6;
        uint32_t t = rol(a, 5) + f + e + w[i];
        e = d, d = c, c = rol(b, 30), b = a, a = t;
    }
    h[0] += a, h[1] += b, h[2] += c, h[3] += d, h[4] += e;
}
static void sha1(const uint8_t *p, size_t n, uint8_t out[SHA1_LEN])
{
    uint32_t h[5] = {0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0};
    uint8_t last[128] = {0};
    size_t left = n % 64, len = left < 56 ? 64 : 128;
    for (size_t i = 0; i + 64 <= n; i += 64) sha1_block(h, p + i);
    if (left) memcpy(last, p + n - left, left);
    last[left] = 0x80;
    for (int i = 0; i < 8; i++) last[len - 1 - i] = (uint8_t)((uint64_t)n * 8 >> 8 * i);
    for (size_t i = 0; i < len; i += 64) sha1_block(h, last + i);
    for (int i = 0; i < 5; i++) put32(out + 4 * i, __builtin_bswap32(h[i]));
}
#endif

// --- The archive's compression: Huffman and LZ77 in blocks, each with two codes of its own, one for
// literals and copy lengths and one for copy distances. The codes are canonical ones with every bit
// inverted, so the reader inverts the bits it looks up. The stream is 32-bit little-endian words
// read from the top bit, and the last word of each 64 KiB is a checksum, not data.

typedef struct {
    const uint8_t *p;
    size_t words, next;
    uint64_t acc;    // the next <have> bits, from the top
    int have, fake;  // <fake>: how many of them are zeros after the end of the data
} bits;

static uint32_t peek32(bits *b)
{
    if (b->have < 32) {
        uint32_t v = 0;
        if (b->next % 16384 == 16383) b->next++;
        if (b->next < b->words) v = le32(b->p + 4 * b->next++);
        else b->fake += 32;
        b->acc |= (uint64_t)v << (32 - b->have);
        b->have += 32;
    }
    return (uint32_t)(b->acc >> 32);
}
static void skip(bits *b, int n)
{
    peek32(b);
    b->acc <<= n;
    b->have -= n;
}
static uint32_t take(bits *b, int n)  // n: 1 to 32
{
    uint32_t v = peek32(b) >> (32 - n);
    skip(b, n);
    return v;
}
static int past_end(const bits *b) { return b->have < b->fake; }

#define MAX_SYMBOLS 285
typedef struct {
    uint64_t limit[32];  // by length: the first code after its last one, aligned to 32 bits
    uint32_t first[32];  // its first code, aligned the same way
    uint16_t at[32], symbol[MAX_SYMBOLS];
} code;

// code_make: the code that gives symbol i a length of len[i] bits (0: no code). -1 when they don't fit
static int code_make(code *c, const uint8_t *len, int n)
{
    int count[32] = {0};
    uint64_t next = 0;
    for (int i = 0; i < n; i++) count[len[i]]++;
    uint16_t at = 0;
    for (int l = 1; l < 32; l++) {
        c->first[l] = (uint32_t)next;
        c->at[l] = at;
        next += (uint64_t)count[l] << (32 - l);
        if (next > (uint64_t)1 << 32) return -1;
        c->limit[l] = next;
        for (int i = 0; count[l] && i < n; i++)
            if (len[i] == l) c->symbol[at++] = (uint16_t)i;
    }
    return 0;
}
static int code_read(const code *c, bits *b)
{
    uint32_t v = ~peek32(b);
    for (int l = 1; l < 32; l++)
        if (v < c->limit[l]) {
            skip(b, l);
            return c->symbol[c->at[l] + ((v - c->first[l]) >> (32 - l))];
        }
    return -1;
}

// The one fixed code of the format, which the blocks' own codes are written in. A symbol of it is a
// run: the length in the low 5 bits, how many symbols have it, less one, in the high 3.
static code runs;
static void runs_make(void)
{
    static const char *const of_length[] = {
        [3] = "\x08\x09\x0a", [4] = "\x07\x0b\x0c", [5] = "\x06\x29\x2a\xe0",
        [6] = "\x04\x05\x20\x28\x2b\x2c\x40\x4a", [7] = "\x03\x0d\x25\x26\x27\x48\x49",
        [8] = "\x24\x47\x4b\x4c\x69\x6a", [9] = "\x23\x46\x60\x63\x67\x68\x88\x89\xa0\xe8",
        [10] = "\x01\x02\x2d\x43\x44\x45\x65\x66\x80\x87\x8a\xa8\xa9\xc0\xc9\xe9",
        [11] = "\x0e\x4d\x64\x6b\x6c\x84\x85\x8b\xa4\xa5\xaa\xc8\xe5",
        [12] = "\x83\x86\xa6\xa7\xc7\xca\xe7", [13] = "\x22\x2e\x8c\xc4\xe4\xe6",
        [14] = "\x4e\x6d\xc6\xec", [15] = "\x0f\x10\x11\x8d\xab\xac\xcc\xea",
    };
    uint8_t len[256];
    memset(len, 16, sizeof len);
    for (int l = 3; l < 16; l++)
        for (const char *s = of_length[l]; *s; s++) len[(uint8_t)*s] = (uint8_t)l;
    len[0] = 4;
    code_make(&runs, len, 256);
}

static int block_code(bits *b, code *c)
{
    uint8_t len[MAX_SYMBOLS] = {0};
    int n = (int)take(b, 16), i = n;
    if (n > MAX_SYMBOLS) return -1;
    while (i > 0) {  // (from the last symbol down)
        int run = code_read(&runs, b);
        if (run < 0 || past_end(b)) return -1;
        for (int k = (run >> 5) + 1; k > 0; k--) {
            if (i == 0) {
                if (run & 31) return -1;
                break;
            }
            len[--i] = run & 31;
        }
    }
    return code_make(c, len, n);
}

static uint32_t unpacked_size(const uint8_t *in, size_t n) { return n < 12 ? 0 : le32(in + 4); }

// unpack: at most <max> bytes of what <in> decodes to. It returns how many there are, all of them
// decoded from bytes of <in>: fewer than unpacked_size() when the data ends or makes no sense.
static size_t unpack(const uint8_t *in, size_t n, uint8_t *out, size_t max)
{
    bits b = {.p = in, .words = n / 4, .next = 2};
    size_t size = unpacked_size(in, n), o = 0;
    if (size > max) size = max;
    if (!size) return 0;
    skip(&b, 4);
    uint32_t shortest = take(&b, 4) + 1;
    code literals, distances;
    while (o < size) {
        if (block_code(&b, &literals) || block_code(&b, &distances)) return o;
        for (uint32_t left = (take(&b, 4) + 1) << 12; left && o < size; left--) {
            int s = code_read(&literals, &b);
            if (s < 0 || past_end(&b)) return o;
            if (s < 256) {
                out[o++] = (uint8_t)s;
                continue;
            }
            s -= 256;  // (0 to 28)
            uint32_t length = s < 4 ? (uint32_t)s : s == 28 ? 255 : (4u + s % 4) << (s / 4 - 1);
            if (s >= 8 && s < 28) length |= take(&b, s / 4 - 1);
            length += shortest;
            int d = code_read(&distances, &b);
            if (d < 0 || d > 33) return o;
            uint32_t distance = d < 2 ? (uint32_t)d : (2u + d % 2) << (d / 2 - 1);
            if (d >= 4) distance |= take(&b, d / 2 - 1);
            if (past_end(&b) || ++distance > o) return o;
            for (; length && o < size; length--, o++) out[o] = out[o - distance];
        }
    }
    return o;
}

// --- The shaders asked for, and what the threads share

typedef struct {
    uint8_t sha[SHA1_LEN];
    uint32_t entry;
} place;  // where a shader is: an index record, 24 bytes

static struct {
    pthread_mutex_t lock;
    uint8_t (*wanted)[SHA1_LEN];
    uint8_t *sent;
    size_t nwanted, nsent;
    int out_failed;
    int keep;  // the places too, for the index
    place *places;
    size_t nplaces, room;
} g = {.lock = PTHREAD_MUTEX_INITIALIZER};

static int by_sha(const void *a, const void *b) { return memcmp(a, b, SHA1_LEN); }
static int by_place(const void *a, const void *b)
{
    const place *x = a, *y = b;
    int c = memcmp(x->sha, y->sha, SHA1_LEN);
    return c ? c : (x->entry > y->entry) - (x->entry < y->entry);
}

static size_t wanted_room;
static int want(const uint8_t sha[SHA1_LEN])
{
    if (g.nwanted == MAX_WANTED) return -1;
    if (g.nwanted == wanted_room) {
        size_t room = wanted_room ? 2 * wanted_room : 1024;
        void *p = realloc(g.wanted, room * SHA1_LEN);
        if (!p) return -1;
        g.wanted = p;
        wanted_room = room;
    }
    memcpy(g.wanted[g.nwanted++], sha, SHA1_LEN);
    return 0;
}

static int read_list(FILE *f)
{
    char line[64];
    while (fgets(line, sizeof line, f)) {
        size_t n = strcspn(line, "\r\n");
        uint8_t sha[SHA1_LEN];
        if ((line[n] && strcmp(line + n, "\n") && strcmp(line + n, "\r\n")) || n != 2 * SHA1_LEN || strspn(line, "0123456789abcdefABCDEF") != n) return -1;
        for (int i = 0; i < SHA1_LEN; i++) {
            char hex[3] = {line[2 * i], line[2 * i + 1], 0};
            sha[i] = (uint8_t)strtoul(hex, NULL, 16);
        }
        if (want(sha)) return -1;
    }
    return ferror(f) ? -1 : 0;
}

// Mullion's record of a shader: its stage (0 pixel, 1 vertex, 5 compute), its length, its SHA-1 and its
// SHA-256
#define RECORD 60
static int want_record(const uint8_t *p)
{
    uint32_t stage = le32(p);
    if ((stage > 1 && stage != 5) || !le32(p + 4)) return 1;
    return want(p + 8);
}

// read_recipes: the store may be the one of a game that didn't end cleanly, so it isn't opened as
// immutable: SQLite then reads its -wal too. A damaged row is passed over, as Mullion does
static int read_recipes(const char *path)
{
    sqlite3 *db = NULL;
    sqlite3_stmt *st = NULL;
    int rc = -1, step = SQLITE_ERROR;
    if (sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, NULL) != SQLITE_OK) goto out;
    sqlite3_busy_timeout(db, 2000);
    if (sqlite3_prepare_v2(db, "PRAGMA user_version", -1, &st, NULL) != SQLITE_OK || sqlite3_step(st) != SQLITE_ROW ||
        sqlite3_column_int(st, 0) != 1) goto out;
    sqlite3_finalize(st);
    st = NULL;
    if (sqlite3_prepare_v2(db, "SELECT record FROM shaders", -1, &st, NULL) != SQLITE_OK) goto out;
    while ((step = sqlite3_step(st)) == SQLITE_ROW) {
        const void *p = sqlite3_column_blob(st, 0);
        if (p && sqlite3_column_bytes(st, 0) == RECORD && want_record(p) < 0) goto out;
    }
    if (step == SQLITE_DONE) rc = 0;
out:
    sqlite3_finalize(st);
    sqlite3_close(db);
    return rc;
}

static int want_all(void)
{
    if (g.nwanted) qsort(g.wanted, g.nwanted, SHA1_LEN, by_sha);
    size_t n = 0;
    for (size_t i = 0; i < g.nwanted; i++)
        if (!n || memcmp(g.wanted[i], g.wanted[n - 1], SHA1_LEN)) memmove(g.wanted[n++], g.wanted[i], SHA1_LEN);
    g.nwanted = n;
    return (g.sent = calloc(n + 1, 1)) ? 0 : -1;
}

static void found(const uint8_t *p, uint32_t n, uint32_t entry)
{
    uint8_t head[SHA1_LEN + 4];
    sha1(p, n, head);
    put32(head + SHA1_LEN, n);
    pthread_mutex_lock(&g.lock);
    uint8_t (*w)[SHA1_LEN] = !g.nwanted ? NULL : bsearch(head, g.wanted, g.nwanted, SHA1_LEN, by_sha);
    if (w && !g.sent[w - g.wanted]) {
        g.sent[w - g.wanted] = 1;
        g.nsent++;
        if (fwrite(head, sizeof head, 1, stdout) != 1 || fwrite(p, n, 1, stdout) != 1) g.out_failed = 1;
    }
    if (g.keep && entry) {
        if (g.nplaces == g.room || g.nplaces == MAX_PLACES) {
            size_t room = g.room ? 2 * g.room : 65536;
            place *q = g.nplaces < MAX_PLACES ? realloc(g.places, room * sizeof *q) : NULL;
            if (q) {
                g.places = q;
                g.room = room;
            } else {
                free(g.places);
                g.places = NULL;
                g.keep = 0;
            }
        }
        if (g.keep) {
            memcpy(g.places[g.nplaces].sha, head, SHA1_LEN);
            g.places[g.nplaces++].entry = entry;
        }
    }
    pthread_mutex_unlock(&g.lock);
}

// container: the length of the whole DXBC container with a shader in it at p, or 0. Its header is
// "DXBC", a checksum, the version 1, the length, the number of chunks and each one's offset. A chunk
// is a name, a length and its bytes, and the shader's is SHDR or SHEX.
static uint32_t container(const uint8_t *p, size_t n)
{
    if (n < 32 || memcmp(p, "DXBC", 4) || le32(p + 20) != 1) return 0;
    uint32_t size = le32(p + 24), chunks = le32(p + 28);
    int shader = 0;
    if (size > n || chunks > MAX_CHUNKS || size < 32 + 4 * chunks) return 0;
    for (uint32_t i = 0; i < chunks; i++) {
        uint32_t at = le32(p + 32 + 4 * i);
        if (at < 32 + 4 * chunks || at > size - 8 || le32(p + at + 4) > size - 8 - at) return 0;
        shader |= !memcmp(p + at, "SHDR", 4) || !memcmp(p + at, "SHEX", 4);
    }
    return shader ? size : 0;
}

static void scan(const uint8_t *p, size_t n, uint32_t entry)
{
    const uint8_t *end = p + n;
    while (n && (p = memmem(p, (size_t)(end - p), "DXBC", 4))) {
        uint32_t size = container(p, (size_t)(end - p));
        if (size) found(p, size, entry);
        p += size ? size : 4;
    }
}

// --- The files

static int read_at(int fd, void *buf, size_t n, uint64_t at)
{
    for (size_t done = 0; done < n;) {
        ssize_t r = pread(fd, (uint8_t *)buf + done, n - done, (off_t)(at + done));
        if (r < 0 && errno == EINTR) continue;
        if (r <= 0) return -1;
        done += (size_t)r;
    }
    return 0;
}

static int open_file(const char *path, uint64_t *size)
{
    struct stat st;
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) return -1;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode)) {
        close(fd);
        return -1;
    }
    *size = (uint64_t)st.st_size;
    return fd;
}

// read_seed: "MULLD11S", the schema (1), the features (none), four tables, the shaders' first, each its
// count, its offset in the payload and its size, the payload's size and SHA-256, then the payload. Whether
// the file is the one the app pinned is for Mullion, which gets the SHA-256 with it
#define SEED_HEAD 100
static int read_seed(const char *path)
{
    uint64_t size;
    int fd = open_file(path, &size), rc = -1;
    if (fd < 0) return -1;
    uint8_t *p = size >= SEED_HEAD && size <= MAX_SEED ? malloc(size) : NULL;
    if (!p || read_at(fd, p, size, 0) || memcmp(p, "MULLD11S", 8) || le32(p + 8) != 1 || le32(p + 12)) goto out;
    uint32_t payload = (uint32_t)size - SEED_HEAD, count = le32(p + 16), bytes = le32(p + 24);
    if (le32(p + 64) != payload || le32(p + 20) || bytes > payload || bytes % RECORD || bytes / RECORD != count) goto out;
    for (uint32_t i = 0; i < count; i++)
        if (want_record(p + SEED_HEAD + (size_t)i * RECORD)) goto out;
    rc = 0;
out:
    free(p);
    close(fd);
    return rc;
}

static int scan_exe(const char *path)
{
    uint64_t size;
    int fd = open_file(path, &size), rc = -1;
    if (fd < 0) return -1;
    uint8_t *p = size >= 64 && size <= MAX_EXE ? malloc(size) : NULL;
    if (p && !read_at(fd, p, size, 0) && !memcmp(p, "MZ", 2) && le32(p + 60) <= size - 4 &&
        !memcmp(p + le32(p + 60), "PE\0", 4)) {
        scan(p, size, 0);
        rc = 0;
    }
    free(p);
    close(fd);
    return rc;
}

// The archive: a header of 40 bytes with the file table's offset (at 24) and length (at 32), and the
// table, 24 bytes a row. Row 0 is the table's own header, with the number of rows at 12. A row has
// its entry's offset (8 bytes), its length (4) and whether it is packed (2). A material, the one
// kind of entry with shaders in it, starts with "PF" and has its kind, "AMAT", at 8.
#define ROW 24
// Enough of a packed entry for its first 12 bytes: two codes of 285 runs of 16 bits at most, and 12
// literals of 31
#define PROBE 2048

typedef struct {
    int fd;
    uint64_t size;
    uint8_t *table;
    uint32_t rows;
    const uint32_t *only;  // the entries to read, or NULL for every row
    uint32_t todo;
    atomic_uint next;
    atomic_int failed;
} archive;

static int open_archive(archive *a, const char *path)
{
    uint8_t h[40];
    a->fd = open_file(path, &a->size);
    if (a->fd < 0) return -1;
    if (a->size < sizeof h || read_at(a->fd, h, sizeof h, 0) || memcmp(h + 1, "AN\x1a", 3)) return -1;
    uint64_t at = le64(h + 24);
    uint32_t n = le32(h + 32);
    if (n < ROW || n > MAX_TABLE || n > a->size || at > a->size - n) return -1;
    if (!(a->table = malloc(n)) || read_at(a->fd, a->table, n, at) || memcmp(a->table, "Mft\x1a", 4)) return -1;
    a->rows = le32(a->table + 12);
    return a->rows <= n / ROW ? 0 : -1;
}

static int is_material(const uint8_t *p, size_t n)
{
    return n >= 12 && !memcmp(p, "PF", 2) && !memcmp(p + 8, "AMAT", 4);
}

static void read_entry(archive *a, uint32_t row)
{
    const uint8_t *r = a->table + (size_t)row * ROW;
    uint64_t at = le64(r);
    uint32_t n = le32(r + 8);
    int packed = r[12] || r[13];
    uint8_t probe[PROBE], start[12];
    if (n < 12 || n > MAX_ENTRY || n > a->size || at > a->size - n) return;
    size_t some = n < PROBE ? n : PROBE;
    if (read_at(a->fd, probe, some, at)) {
        a->failed = 1;
        return;
    }
    if (packed ? !is_material(start, unpack(probe, some, start, sizeof start)) : !is_material(probe, some)) return;
    uint32_t size = packed ? unpacked_size(probe, some) : n;
    if (size > MAX_ENTRY) return;
    uint8_t *in = malloc(n), *out = packed ? malloc(size) : NULL;
    if (!in || (packed && !out) || read_at(a->fd, in, n, at)) a->failed = 1;
    else if (packed) scan(out, unpack(in, n, out, size), row);
    else scan(in, n, row);
    free(in);
    free(out);
}

static void *reader(void *arg)
{
    archive *a = arg;
    for (uint32_t i; (i = atomic_fetch_add(&a->next, 1)) < a->todo;) read_entry(a, a->only ? a->only[i] : i + 1);
    return NULL;
}

static void read_entries(archive *a)
{
    pthread_t t[MAX_THREADS];
    long cpus = sysconf(_SC_NPROCESSORS_ONLN);
    int n = 0, want = cpus < 1 ? 1 : cpus > MAX_THREADS ? MAX_THREADS : (int)cpus;
    while (n < want - 1 && !pthread_create(&t[n], NULL, reader, a)) n++;
    reader(a);
    while (n) pthread_join(t[--n], NULL);
}

// --- The index: "GW2SHIX1", the SHA-1 of the archive's table, the places in order, and the SHA-1 of
// all that

#define INDEX_HEAD 28

// index_entries: the entries with the shaders still wanted, as an index of this table has them. -1
// without one
static int index_entries(const char *path, archive *a, const uint8_t table[SHA1_LEN], uint32_t **only)
{
    uint64_t size;
    uint8_t *p = NULL, sum[SHA1_LEN];
    int fd = open_file(path, &size), rc = -1;
    if (fd < 0) return -1;
    if (size < INDEX_HEAD + SHA1_LEN || size > MAX_TABLE || (size - INDEX_HEAD - SHA1_LEN) % sizeof(place)) goto out;
    if (!(p = malloc(size)) || read_at(fd, p, size, 0)) goto out;
    sha1(p, size - SHA1_LEN, sum);
    if (memcmp(p, "GW2SHIX1", 8) || memcmp(p + 8, table, SHA1_LEN) || memcmp(p + size - SHA1_LEN, sum, SHA1_LEN)) goto out;
    size_t n = (size - INDEX_HEAD - SHA1_LEN) / sizeof(place);
    uint8_t *use = calloc(a->rows, 1);
    if (!use || !(*only = malloc((g.nwanted + 1) * sizeof **only))) {
        free(use);
        goto out;
    }
    a->todo = 0;
    for (size_t i = 0; i < g.nwanted; i++) {
        const uint8_t *hit = g.sent[i] ? NULL : bsearch(g.wanted[i], p + INDEX_HEAD, n, sizeof(place), by_sha);
        uint32_t row = hit ? le32(hit + SHA1_LEN) : 0;
        if (row && row < a->rows && !use[row]) use[row] = 1, (*only)[a->todo++] = row;
    }
    free(use);
    rc = 0;
out:
    free(p);
    close(fd);
    return rc;
}

static int index_write(const char *path, const uint8_t table[SHA1_LEN])
{
    size_t n = 0, size;
    if (g.nplaces) qsort(g.places, g.nplaces, sizeof(place), by_place);
    for (size_t i = 0; i < g.nplaces; i++)
        if (!n || memcmp(g.places[i].sha, g.places[n - 1].sha, SHA1_LEN)) g.places[n++] = g.places[i];
    size = INDEX_HEAD + n * sizeof(place) + SHA1_LEN;
    uint8_t *p = malloc(size);
    char *tmp = malloc(strlen(path) + 8);
    int fd = -1, rc = -1;
    if (!p || !tmp) goto out;
    memcpy(p, "GW2SHIX1", 8);
    memcpy(p + 8, table, SHA1_LEN);
    for (size_t i = 0; i < n; i++) {
        memcpy(p + INDEX_HEAD + i * sizeof(place), g.places[i].sha, SHA1_LEN);
        put32(p + INDEX_HEAD + i * sizeof(place) + SHA1_LEN, g.places[i].entry);
    }
    sha1(p, size - SHA1_LEN, p + size - SHA1_LEN);
    sprintf(tmp, "%s.XXXXXX", path);
    if ((fd = mkstemp(tmp)) < 0) goto out;
    size_t done = 0;
    for (ssize_t r; done < size && ((r = write(fd, p + done, size - done)) > 0 || (r < 0 && errno == EINTR));)
        done += r > 0 ? (size_t)r : 0;
    if (!close(fd) && done == size && !rename(tmp, path)) rc = 0;
    else unlink(tmp);
out:
    free(p);
    free(tmp);
    return rc;
}

static int scan_archive(const char *path, const char *index)
{
    archive a = {.fd = -1};
    uint8_t table[SHA1_LEN];
    uint32_t *only = NULL;
    int rc = open_archive(&a, path);
    if (!rc) {
        a.todo = a.rows ? a.rows - 1 : 0;
        if (index) sha1(a.table, (size_t)a.rows * ROW, table);
        g.keep = index && index_entries(index, &a, table, &only);
        a.only = only;
        read_entries(&a);
        if (a.failed) rc = -1;
        else if (g.keep && index_write(index, table)) fprintf(stderr, "gw2-shader-extract: couldn't write %s\n", index);
    }
    free(only);
    free(a.table);
    if (a.fd >= 0) close(a.fd);
    return rc;
}

int main(int argc, char **argv)
{
    const char *index = NULL, *recipes = NULL, *seed = NULL;
    static const uint8_t end[SHA1_LEN + 4];
    int i = 1;
    for (; i + 1 < argc; i += 2) {
        const char **option = !strcmp(argv[i], "--index") ? &index : !strcmp(argv[i], "--recipes") ? &recipes
            : !strcmp(argv[i], "--seed") ? &seed : NULL;
        if (!option) break;
        *option = argv[i + 1];
    }
    if (argc - i < 1 || argc - i > 2 || argv[i][0] == '-' || (index && argc - i != 2)) {
        fprintf(stderr, "usage: gw2-shader-extract [--recipes <db>] [--seed <file>] [--index <file>] <exe> [<archive>]  (SHA-1s on stdin)\n");
        return 2;
    }
    if (read_list(stdin) || (!g.nwanted && !recipes && !seed)) {
        fprintf(stderr, "gw2-shader-extract: stdin has to be SHA-1s, 40 hex digits a line\n");
        return 2;
    }
    if (recipes && read_recipes(recipes)) {
        fprintf(stderr, "gw2-shader-extract: %s can't be read as Mullion's recipes\n", recipes);
        return 1;
    }
    if (seed && read_seed(seed)) {
        fprintf(stderr, "gw2-shader-extract: %s can't be read as a seed\n", seed);
        return 1;
    }
    if (want_all()) {
        fprintf(stderr, "gw2-shader-extract: not enough memory\n");
        return 1;
    }
    runs_make();
    if (scan_exe(argv[i])) {
        fprintf(stderr, "gw2-shader-extract: %s can't be read as a Windows program\n", argv[i]);
        return 1;
    }
    size_t in_exe = g.nsent;
    if (argc - i == 2 && g.nsent < g.nwanted && scan_archive(argv[i + 1], index)) {
        fprintf(stderr, "gw2-shader-extract: %s can't be read as the game's archive\n", argv[i + 1]);
        return 1;
    }
    if (g.out_failed || fwrite(end, sizeof end, 1, stdout) != 1 || fflush(stdout)) {
        fprintf(stderr, "gw2-shader-extract: couldn't write to stdout\n");
        return 1;
    }
    fprintf(stderr, "gw2-shader-extract: %zu of %zu found, %zu in the program, %zu in the archive\n", g.nsent, g.nwanted,
            in_exe, g.nsent - in_exe);
    free(g.wanted);
    free(g.sent);
    free(g.places);
    return 0;
}
