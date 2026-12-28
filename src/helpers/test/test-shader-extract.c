// gw2-shader-extract's tests. Every byte of the programs, archives and shaders here is made up by
// this file: a shader is a container with a counter's bytes in it.
#define main extractor_main
#include "../gw2-shader-extract.c"
#undef main
#include <sys/wait.h>

static int failures, checks;
static void check(const char *what, int ok)
{
    checks++;
    if (!ok) failures++, printf("FAIL %s\n", what);
}

typedef struct {
    uint8_t *p;
    size_t n, room;
} buf;
static void add(buf *b, const void *p, size_t n)
{
    if (b->n + n >= b->room && !(b->p = realloc(b->p, b->room = 2 * (b->n + n) + 64))) abort();
    if (n) memcpy(b->p + b->n, p, n);
    b->n += n;
}
static void add32(buf *b, uint32_t v)
{
    uint8_t t[4];
    put32(t, v);
    add(b, t, 4);
}
static uint32_t seed = 1;
static uint32_t rnd(void) { return seed = seed * 1103515245 + 12345, seed >> 8; }

// shader: a container with two chunks, <n> bytes of code in the second
static buf shader(const char *name, uint32_t n, uint32_t mark)
{
    buf b = {0};
    uint32_t second = 40 + 8 + 4;
    add(&b, "DXBC\1\1\1\1\2\2\2\2\3\3\3\3\4\4\4\4", 20);
    add32(&b, 1);
    add32(&b, second + 8 + n);
    add32(&b, 2);
    add32(&b, 40);
    add32(&b, second);
    add(&b, "ISGN", 4), add32(&b, 4), add32(&b, mark);
    add(&b, name, 4), add32(&b, n);
    for (uint32_t i = 0; i < n; i++) add(&b, &(uint8_t){(uint8_t)((i * mark) >> 3)}, 1);
    return b;
}

// --- A packer: the block codes as the format gives them, counting down from all ones

typedef struct {
    buf out;
    uint32_t word;
    int have;
} packer;
static void put(packer *k, uint32_t v, int n)
{
    while (n--) {
        k->word = k->word << 1 | (v >> n & 1);
        if (++k->have < 32) continue;
        if (k->out.n / 4 % 16384 == 16383) add32(&k->out, 0xdeadbeef);  // (the checksum's place)
        add32(&k->out, k->word);
        k->have = 0;
    }
}
static void codes_of(const uint8_t *len, int n, uint32_t *codes)
{
    uint32_t c = 0;
    for (int l = 1; l < 32; l++) {
        c = c << 1 | 1;
        for (int i = 0; i < n; i++)
            if (len[i] == l) codes[i] = c--;
    }
}
static uint8_t run_len[256];
static uint32_t run_code[256];
static void put_code(packer *k, const uint8_t *len, int n)
{
    put(k, (uint32_t)n, 16);
    while (n) {
        int same = 1;
        while (same < 8 && same < n && len[n - 1 - same] == len[n - 1]) same++;
        int run = (same - 1) << 5 | len[n - 1];
        put(k, run_code[run], run_len[run]);
        n -= same;
    }
}

// pack: <claim> is the size the header says. <end>: the words after which the data stops, or 0
static buf pack(buf in, uint32_t claim, size_t end)
{
    enum { SHORTEST = 3 };
    uint8_t lit[285], dist[34];
    uint32_t lc[285], dc[34];
    packer k = {0};
    // (runs of zeros and copies short, the rest long, so both ends of the code are used)
    for (int i = 0; i < 285; i++) lit[i] = i == 0 ? 2 : i > 255 ? 6 : 12;
    for (int i = 0; i < 34; i++) dist[i] = i < 6 ? 3 : 8;
    codes_of(lit, 285, lc);
    codes_of(dist, 34, dc);
    put(&k, 0x01020304, 32);
    put(&k, claim, 32);
    put(&k, 0, 4);
    put(&k, SHORTEST - 1, 4);
    size_t o = 0;
    for (uint32_t left = 0; o < in.n; left--) {
        if (!left) {
            put_code(&k, lit, 285);
            put_code(&k, dist, 34);
            put(&k, 0, 4);
            left = 4096;
        }
        size_t best = 0, from = 0;
        for (size_t d = 1; d <= o && d <= 400; d += d < 64 ? 1 : 7) {
            size_t n = 0;
            while (n < 255 + SHORTEST && o + n < in.n && in.p[o + n] == in.p[o + n - d]) n++;
            if (n > best) best = n, from = d;
        }
        if (best < SHORTEST) {
            put(&k, lc[in.p[o]], lit[in.p[o]]);
            o++;
            continue;
        }
        uint32_t v = (uint32_t)best - SHORTEST, d = (uint32_t)from - 1;
        int s = 28, extra = 0;
        if (v < 4) s = (int)v;
        else if (v < 255) {
            for (extra = 0; v >> extra >= 8; extra++) {}
            s = 4 * (extra + 1) + (int)(v >> extra) - 4;
        }
        put(&k, lc[256 + s], lit[256 + s]);
        put(&k, v, extra);
        for (extra = 0; d >> extra >= 4; extra++) {}
        s = d < 2 ? (int)d : 2 * (extra + 1) + (int)(d >> extra) - 2;
        put(&k, dc[s], dist[s]);
        put(&k, d, extra);
        o += best;
    }
    put(&k, 0, 31);
    if (end && end * 4 < k.out.n) k.out.n = end * 4;
    return k.out;
}

// --- The files

static char *program_path, dir[64], exe[80], dat[80], idx[80];
static void save(const char *path, buf b)
{
    FILE *f = fopen(path, "wb");
    if (!f || fwrite(b.p, 1, b.n, f) != b.n || fclose(f)) abort();
}
static buf load(const char *path)
{
    buf b = {0};
    uint8_t t[4096];
    FILE *f = fopen(path, "rb");
    if (!f) return b;
    for (size_t n; (n = fread(t, 1, sizeof t, f));) add(&b, t, n);
    fclose(f);
    return b;
}
static buf program(void)
{
    buf b = {0};
    uint8_t z[128] = "MZ";
    z[60] = 128;
    add(&b, z, sizeof z);
    add(&b, "PE\0\0", 4);
    add(&b, z + 2, 50);
    return b;
}
static buf material(void)
{
    buf b = {0};
    add(&b, "PF\1\0\0\0\14\0AMAT", 12);
    add(&b, "\0\0\0\0\0\0\0", 7);
    return b;
}

typedef struct {
    buf data, table;
    uint32_t rows;
} maker;
static void row(maker *m, uint64_t at, uint32_t n, int packed)
{
    add32(&m->table, (uint32_t)at), add32(&m->table, (uint32_t)(at >> 32));
    add32(&m->table, n), add32(&m->table, packed ? 8 : 0), add32(&m->table, 0), add32(&m->table, 0);
    m->rows++;
}
static uint32_t entry(maker *m, buf b, int packed)
{
    if (!m->rows) add(&m->data, (uint8_t[40]){0x97, 'A', 'N', 0x1a}, 40), row(m, 0, 0, 0);
    row(m, m->data.n, (uint32_t)b.n, packed);
    add(&m->data, b.p, b.n);
    return m->rows - 1;
}
static buf archive_of(const maker *m)
{
    buf b = {0};
    add(&b, m->data.p, m->data.n);
    put32(b.p + 24, (uint32_t)b.n);
    put32(b.p + 32, (uint32_t)m->table.n);
    size_t at = b.n;
    add(&b, m->table.p, m->table.n);
    memcpy(b.p + at, "Mft\x1a", 4);
    put32(b.p + at + 12, m->rows);
    return b;
}

// --- Runs of the extractor, the program itself, built with the same sanitizers

static buf asked, got;
static void ask(buf b)
{
    uint8_t h[SHA1_LEN];
    char hex[2 * SHA1_LEN + 2];
    sha1(b.p, b.n, h);
    for (int i = 0; i < SHA1_LEN; i++) sprintf(hex + 2 * i, "%02x", h[i]);
    strcat(hex, "\n");
    add(&asked, hex, strlen(hex));
}
static int run(char **argv)
{
    char in[80], out[80], err[80];
    int st;
    snprintf(in, sizeof in, "%s/in", dir), snprintf(out, sizeof out, "%s/out", dir), snprintf(err, sizeof err, "%s/err", dir);
    save(in, asked);
    fflush(stdout);
    pid_t p = fork();
    if (!p) {
        if (!freopen(in, "r", stdin) || !freopen(out, "w", stdout) || !freopen(err, "w", stderr)) _exit(99);
        execv(program_path, argv);
        _exit(99);
    }
    if (waitpid(p, &st, 0) != p) abort();
    free(got.p);
    got = load(out);
    if (!WIFEXITED(st) || WEXITSTATUS(st) > 2) {
        buf e = load(err);
        printf("%.*s\n", (int)e.n, (char *)e.p);
        return -1;
    }
    return WEXITSTATUS(st);
}
static int extract(int with_archive, int with_index)
{
    char *v[6] = {"x"};  // (the last one stays NULL)
    int n = 1;
    if (with_index) v[n++] = "--index", v[n++] = idx;
    v[n++] = exe;
    if (with_archive) v[n++] = dat;
    return run(v);
}
// records: how many the stream has, -1 without its end or with a record whose SHA-1 is wrong
static int records(void)
{
    uint8_t h[SHA1_LEN];
    int n = 0;
    for (size_t i = 0; i + 24 <= got.n; n++) {
        uint32_t len = le32(got.p + i + SHA1_LEN);
        if (!len) return i + 24 == got.n ? n : -1;
        if (len > got.n - i - 24) return -1;
        sha1(got.p + i + 24, len, h);
        if (memcmp(h, got.p + i, SHA1_LEN)) return -1;
        i += 24 + len;
    }
    return -1;
}
static int has(buf b) { return got.n && memmem(got.p, got.n, b.p, b.n) != NULL; }
static void nothing_asked(void) { asked.n = 0; }

// --- The tests

static void test_sha1(void)
{
    uint8_t h[SHA1_LEN];
    sha1((const uint8_t *)"abc", 3, h);
    check("SHA-1 of abc", !memcmp(h, "\xa9\x99\x3e\x36\x47\x06\x81\x6a\xba\x3e\x25\x71\x78\x50\xc2\x6c\x9c\xd0\xd8\x9d", 20));
    sha1((const uint8_t *)"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq", 56, h);
    check("SHA-1 of 56 bytes, which pads into a second block",
          !memcmp(h, "\x84\x98\x3e\x44\x1c\x3b\xd2\x6e\xba\xae\x4a\xa1\xf9\x51\x29\xe5\xe5\x46\x70\xf1", 20));
}

static void test_program(void)
{
    buf a = shader("SHEX", 300, 5), b = shader("SHDR", 90, 7), c = shader("SHEX", 80, 9), p = program();
    add(&p, a.p, a.n), add(&p, "DXBC", 4), add(&p, b.p, b.n), add(&p, c.p, c.n), add(&p, a.p, a.n);
    save(exe, p);
    nothing_asked(), ask(a), ask(b), ask(a);
    check("a program's shaders: the two asked for, each once, SHEX and SHDR", extract(0, 0) == 0 && records() == 2 && has(a) && has(b));
    nothing_asked(), ask(shader("SHEX", 10, 1));
    check("  one that isn't there: an empty stream with its end", extract(0, 0) == 0 && records() == 0);

    // (each asked for by the SHA-1 of its own broken bytes)
    struct { const char *what; size_t at; uint32_t v; } bad[] = {
        {"another version", 20, 2}, {"a length past the end", 24, 1000}, {"a length shorter than its header", 24, 31},
        {"too many chunks", 28, 0xffffffff}, {"a chunk past the end", 32, 0xfffffff0}, {"a chunk in the header", 32, 8},
        {"a chunk longer than the container", 44, 0x7fffffff}, {"no shader in it", 52, 0x41414141},
    };
    for (size_t i = 0; i < sizeof bad / sizeof *bad; i++) {
        buf m = shader("SHEX", 64, 3);
        put32(m.p + bad[i].at, bad[i].v);
        p = program(), add(&p, m.p, m.n), save(exe, p);
        nothing_asked(), ask(m);
        check(bad[i].what, extract(0, 0) == 0 && records() == 0);
    }
    p = program(), add(&p, a.p, a.n - 1), save(exe, p);
    nothing_asked(), ask(a);
    check("a container cut short by the file's end", extract(0, 0) == 0 && records() == 0);

    p = program(), put32(p.p + 60, 0xfffffffe), save(exe, p);
    check("a PE header past the end: refused, and no end of the stream", extract(0, 0) == 1 && records() == -1);
    p = program(), p.p[128] = 'N', save(exe, p);
    check("no PE header: refused", extract(0, 0) == 1);
    p = program(), p.n = 40, save(exe, p);
    check("a file shorter than a DOS header: refused", extract(0, 0) == 1);
    check("a folder: refused", run((char *[]){"x", dir, NULL}) == 1);
}

static void test_arguments(void)
{
    save(exe, program());
    nothing_asked();
    check("nothing asked for: refused", extract(0, 0) == 2);
    add(&asked, "abcd\n", 5);
    check("a SHA-1 too short: refused", extract(0, 0) == 2);
    nothing_asked(), add(&asked, "zz993e364706816aba3e25717850c26c9cd0d89d\n", 41);
    check("a SHA-1 that isn't hex: refused", extract(0, 0) == 2);
    nothing_asked(), add(&asked, "a9993e364706816aba3e25717850c26c9cd0d89d00\n", 43);
    check("a SHA-1 too long: refused", extract(0, 0) == 2);
    nothing_asked(), add(&asked, "a9993e364706816aba3e25717850c26c9cd0d89d\rx\n", 43);
    check("a SHA-1 with more after a carriage return: refused", extract(0, 0) == 2);
    nothing_asked(), add(&asked, "a9993e364706816aba3e25717850c26c9cd0d89d\r\n", 42);
    check("a list with Windows line ends: read", extract(0, 0) == 0 && records() == 0);
    check("no files: refused", run((char *[]){"x", NULL}) == 2);
    check("an index without an archive: refused", extract(0, 1) == 2);
}

// record: Mullion's record of a shader, as WriteSeed and the recipes' store have it (its SHA-256 made up)
static buf record(uint32_t stage, buf b)
{
    buf r = {0};
    uint8_t h[SHA1_LEN], sha256[32] = {7};
    sha1(b.p, b.n, h);
    add32(&r, stage), add32(&r, (uint32_t)b.n), add(&r, h, sizeof h), add(&r, sha256, sizeof sha256);
    return r;
}
static void sql(sqlite3 *db, const char *text, const buf *blob)
{
    sqlite3_stmt *st;
    if (sqlite3_prepare_v2(db, text, -1, &st, NULL) != SQLITE_OK) abort();
    if (blob) sqlite3_bind_blob(st, 1, blob->p, (int)blob->n, SQLITE_STATIC);
    int rc = sqlite3_step(st);
    if (rc != SQLITE_DONE && rc != SQLITE_ROW) abort();
    sqlite3_finalize(st);
}
static buf seed_of(buf shaders, uint32_t count)
{
    buf b = {0};
    uint8_t zeros[32] = {0};
    add(&b, "MULLD11S", 8), add32(&b, 1), add32(&b, 0);
    add32(&b, count), add32(&b, 0), add32(&b, (uint32_t)shaders.n);
    for (int i = 0; i < 3; i++) add32(&b, i == 2), add32(&b, (uint32_t)shaders.n), add32(&b, i == 2 ? 5 : 0);
    add32(&b, (uint32_t)shaders.n + 5), add(&b, zeros, sizeof zeros);
    add(&b, shaders.p, shaders.n), add(&b, "tail", 5);
    return b;
}

static void test_wanted_files(void)
{
    char db_path[96], seed_path[96];
    char *recipes[] = {"x", "--recipes", db_path, exe, NULL}, *seed[] = {"x", "--seed", seed_path, exe, NULL},
        *both[] = {"x", "--seed", seed_path, "--recipes", db_path, exe, NULL};
    buf a = shader("SHEX", 300, 5), b = shader("SHDR", 90, 7), c = shader("SHEX", 80, 9), d = shader("SHEX", 70, 11), p = program();
    snprintf(db_path, sizeof db_path, "%s/recipes_d3d11.db", dir), snprintf(seed_path, sizeof seed_path, "%s/seed", dir);
    add(&p, a.p, a.n), add(&p, b.p, b.n), add(&p, c.p, c.n), add(&p, d.p, d.n), save(exe, p);
    nothing_asked();
    check("--recipes without the file: refused, and none is made", run(recipes) == 1 && records() == -1 && access(db_path, F_OK));

    // (the tables as recipe_store_open makes them)
    sqlite3 *db;
    if (sqlite3_open(db_path, &db)) abort();
    sql(db, "PRAGMA journal_mode=WAL", NULL);
    sql(db, "CREATE TABLE shaders(key BLOB PRIMARY KEY, record BLOB NOT NULL) WITHOUT ROWID", NULL);
    sql(db, "PRAGMA user_version=1", NULL);
    check("--recipes with no shader yet: an empty stream with its end", run(recipes) == 0 && records() == 0);
    buf ra = record(1, a), rb = record(0, b), rc = record(3, c), cut = record(1, d);
    cut.n--;
    sql(db, "INSERT INTO shaders VALUES(x'01', ?1)", &ra);
    sql(db, "INSERT INTO shaders VALUES(x'02', ?1)", &rb);
    sql(db, "INSERT INTO shaders VALUES(x'03', ?1)", &rc);
    sql(db, "INSERT INTO shaders VALUES(x'04', ?1)", &cut);
    check("--recipes while Mullion has it open: a vertex and a pixel shader, no record of another stage or length",
          run(recipes) == 0 && records() == 2 && has(a) && has(b));
    sqlite3_close(db);
    check("  and once it is closed", run(recipes) == 0 && records() == 2);
    ask(a), ask(c);
    check("  with stdin's: each once", run(recipes) == 0 && records() == 3 && has(c));

    buf list = {0}, r5 = record(5, c);
    add(&list, r5.p, r5.n), add(&list, ra.p, ra.n), save(seed_path, seed_of(list, 2));
    nothing_asked();
    check("--seed: the shaders of its first table", run(seed) == 0 && records() == 2 && has(a) && has(c));
    check("  with --recipes: those of both, each once", run(both) == 0 && records() == 3 && has(a) && has(b) && has(c));
    save(seed_path, seed_of((buf){0}, 0));
    check("  one without shaders: an empty stream", run(seed) == 0 && records() == 0);
    struct { const char *what; size_t at; uint32_t v; } bad[] = {
        {"another magic", 0, 0}, {"another schema", 8, 2}, {"a feature", 12, 1}, {"more shaders than bytes", 16, 0x04444446},
        {"a table that doesn't come first", 20, 60}, {"a table past the payload", 24, 0xfffffff0}, {"another payload size", 64, 9},
        {"a stage no recipe has", 100, 2}, {"a shader without a length", 104, 0},
    };
    for (size_t i = 0; i < sizeof bad / sizeof *bad; i++) {
        buf s = seed_of(list, 2);
        put32(s.p + bad[i].at, bad[i].v), save(seed_path, s);
        check(bad[i].what, run(seed) == 1 && records() == -1);
    }
    buf s = seed_of(list, 2);
    s.n = 99, save(seed_path, s);
    check("a seed shorter than its header: refused", run(seed) == 1);

    if (sqlite3_open(db_path, &db)) abort();
    sql(db, "PRAGMA user_version=2", NULL);
    sqlite3_close(db);
    check("--recipes of a newer schema: refused", run(recipes) == 1 && records() == -1);
    save(db_path, p);
    check("--recipes that is no database: refused", run(recipes) == 1);
}

static void test_archive(void)
{
    buf a = shader("SHEX", 700, 5), b = shader("SHEX", 900, 11), c = shader("SHEX", 200, 13), d = shader("SHEX", 100, 17),
        e = shader("SHEX", 120, 19), noise = {0}, m, k, whole;
    maker t = {0};
    save(exe, program());
    m = material(), add(&m, a.p, a.n), add(&m, a.p, a.n);
    entry(&t, pack(m, (uint32_t)m.n, 0), 1);
    m = material(), add(&m, c.p, c.n);
    entry(&t, m, 0);
    // (random bytes, more than 64 KiB packed: many blocks, and a checksum's place in the middle)
    for (int i = 0; i < 90000; i++) add(&noise, &(uint8_t){(uint8_t)rnd()}, 1);
    m = material(), add(&m, noise.p, noise.n), add(&m, b.p, b.n);
    k = pack(m, (uint32_t)m.n, 0);
    check("  (the fixture is over 64 KiB packed)", k.n > 65536 + 4096);
    entry(&t, k, 1);
    m = material(), m.p[8] = 'M', add(&m, d.p, d.n);
    entry(&t, pack(m, (uint32_t)m.n, 0), 1);
    entry(&t, d, 0);
    whole = archive_of(&t), save(dat, whole);
    nothing_asked(), ask(a), ask(b), ask(c), ask(d), ask(e);
    check("an archive's materials, packed, not packed and over 64 KiB: their three shaders, none of another kind of entry",
          extract(1, 0) == 0 && records() == 3 && has(a) && has(b) && has(c));
    check("  without the archive: none of them", extract(0, 0) == 0 && records() == 0);

    // (600 zeros: copies of the longest length)
    m = material(), add(&m, b.p, b.n), add(&m, (uint8_t[600]){0}, 600), add(&m, noise.p, 500), k = pack(m, (uint32_t)m.n, 0);
    uint8_t *out = malloc(m.n);
    check("unpack gives the bytes that were packed", unpack(k.p, k.n, out, m.n) == m.n && !memcmp(out, m.p, m.n));
    check("  and no more than asked for", unpack(k.p, k.n, out, 12) == 12 && !memcmp(out, m.p, 12));
    size_t half = unpack(k.p, k.n / 2, out, m.n);
    check("  and from half of the data only bytes that were in it", half > 100 && half < m.n && !memcmp(out, m.p, half));
    // (a code without gaps, in which the zeros after the end would decode too)
    uint8_t all[256];
    uint32_t codes[256];
    packer full = {0};
    memset(all, 8, sizeof all), codes_of(all, 256, codes);
    put(&full, 0, 32), put(&full, 1000, 32), put(&full, 0, 8), put_code(&full, all, 256), put(&full, 0, 20);
    for (int i = 0; i < 100; i++) put(&full, codes[m.p[i]], 8);
    size_t there = 100 - (full.have + 7) / 8;  // (put() keeps the last bits back)
    check("  and nothing after the last whole byte of the data",
          unpack(full.out.p, full.out.n, out, m.n) == there && !memcmp(out, m.p, there));
    free(out);

    // Entries that stop decoding halfway
    t = (maker){0};
    m = material(), add(&m, a.p, a.n);
    entry(&t, pack(m, (uint32_t)m.n + 500, 0), 1);
    m = material(), add(&m, c.p, c.n), add(&m, noise.p, 3000), add(&m, e.p, e.n);
    k = pack(m, (uint32_t)m.n, 0);
    entry(&t, pack(m, (uint32_t)m.n, k.n / 8), 1);
    save(dat, archive_of(&t));
    check("an entry that decodes to less than it says, and one cut in half: the containers whole before that, not the one after",
          extract(1, 0) == 0 && records() == 2 && has(a) && has(c) && !has(e));

    // Rows that point nowhere, next to a good one
    t = (maker){0};
    m = material(), add(&m, a.p, a.n);
    entry(&t, pack(m, (uint32_t)m.n, 0), 1);
    row(&t, 0xfffffffffffffff0, 4096, 1), row(&t, 0, 0xffffffff, 1), row(&t, 40, 0, 1), row(&t, 1u << 30, 100, 0);
    k = pack(m, 0xffffffff, 0);
    entry(&t, k, 1);
    whole = archive_of(&t), save(dat, whole);
    check("entries past the archive's end, empty ones and one that says it is 4 GB: passed over", extract(1, 0) == 0 && records() == 1 && has(a));

    struct { const char *what; size_t at; uint32_t v; } bad[] = {
        {"another file than an archive: refused", 0, 0}, {"a table past the end: refused", 28, 1},
        {"a table longer than the archive: refused", 32, 0x0fffffff}, {"a table without its header: refused", t.data.n, 0},
        {"more rows than the table holds: refused", t.data.n + 12, 1000},
    };
    for (size_t i = 0; i < sizeof bad / sizeof *bad; i++) {
        buf w = {0};
        add(&w, whole.p, whole.n);
        put32(w.p + bad[i].at, bad[i].v), save(dat, w);
        check(bad[i].what, extract(1, 0) == 1 && records() == -1);
        free(w.p);
    }
}

static void test_index(void)
{
    buf a = shader("SHEX", 400, 21), b = shader("SHEX", 410, 23), m = material(), i1, i2;
    maker t = {0};
    save(exe, program());
    add(&m, a.p, a.n), add(&m, b.p, b.n);
    entry(&t, pack(m, (uint32_t)m.n, 0), 1);
    m = material(), add(&m, b.p, b.n);
    uint32_t last = entry(&t, pack(m, (uint32_t)m.n, 0), 1);
    buf whole = archive_of(&t);
    save(dat, whole);
    nothing_asked(), ask(a);
    check("--index: the shader asked for, and an index of both, each once", extract(1, 1) == 0 && records() == 1 && has(a));
    i1 = load(idx);
    check("  which has no shader in it", i1.n == INDEX_HEAD + 2 * sizeof(place) + SHA1_LEN && !memmem(i1.p, i1.n, "DXBC", 4));
    nothing_asked(), ask(b);
    check("  the next run with it: another shader", extract(1, 1) == 0 && records() == 1 && has(b));

    // An index that says a's place is the second entry, where it isn't: that is where the run looks
    nothing_asked(), ask(a);
    i2 = load(idx);
    for (int i = 0; i < 2; i++) put32(i2.p + INDEX_HEAD + i * sizeof(place) + SHA1_LEN, last);
    sha1(i2.p, i2.n - SHA1_LEN, i2.p + i2.n - SHA1_LEN);
    save(idx, i2);
    check("  only the entries it names are read", extract(1, 1) == 0 && records() == 0);
    i2.p[i2.n - 1] ^= 1, save(idx, i2);
    check("  a damaged one is made again", extract(1, 1) == 0 && records() == 1 && (i2 = load(idx)).n == i1.n && !memcmp(i1.p, i2.p, i1.n));
    i2.n = 30, save(idx, i2);
    check("  and one cut short", extract(1, 1) == 0 && records() == 1 && (i2 = load(idx)).n == i1.n && !memcmp(i1.p, i2.p, i1.n));
    whole.p[t.data.n + ROW + 16] ^= 1, save(dat, whole);
    check("  and one of another table", extract(1, 1) == 0 && records() == 1 && (i2 = load(idx)).n == i1.n && memcmp(i1.p, i2.p, i1.n));
    t = (maker){0}, entry(&t, shader("SHEX", 20, 3), 0), save(dat, archive_of(&t)), remove(idx);
    check("an archive without materials: an empty index, twice the same answer",
          extract(1, 1) == 0 && records() == 0 && load(idx).n == INDEX_HEAD + SHA1_LEN && extract(1, 1) == 0 && records() == 0);
    save(dat, whole), strcat(idx, "/no/such/folder");
    check("one that can't be written: the shader all the same", extract(1, 1) == 0 && records() == 1 && has(a));
}

// Damaged input, for the sanitizers: any answer is right that isn't a crash or a wrong shader
static void test_damage(void)
{
    buf a = shader("SHEX", 600, 29), m = material(), k;
    maker t = {0};
    uint8_t out[4096];
    size_t most = 0;
    add(&m, a.p, a.n);
    k = pack(m, (uint32_t)m.n, 0);
    for (int i = 0; i < 20000; i++) {
        buf w = {0};
        add(&w, k.p, i % 4 ? k.n : rnd() % k.n);
        for (int j = rnd() % 4; w.n > 4 && j >= 0; j--) w.p[4 + rnd() % (w.n - 4)] ^= 1 << rnd() % 8;
        uint8_t *exact = malloc(w.n + !w.n);  // (its end is the allocation's)
        if (w.n) memcpy(exact, w.p, w.n);
        size_t n = unpack(exact, w.n, out, sizeof out);
        scan(out, n, 0);
        most = n > most ? n : most;
        free(exact), free(w.p);
    }
    check("20,000 damaged packed entries", most > m.n);
    entry(&t, k, 1), entry(&t, m, 0);
    buf whole = archive_of(&t);
    nothing_asked(), ask(a);
    int ok = 1;
    for (int i = 0; i < 200; i++) {
        buf w = {0};
        add(&w, whole.p, whole.n);
        size_t from = i % 2 ? 0 : t.data.n, span = i % 2 ? 40 : t.table.n;
        for (int j = 0; j < 3; j++) w.p[from + rnd() % span] ^= 1 << rnd() % 8;
        save(dat, w);
        int rc = extract(1, 0);
        ok &= rc == 1 ? records() == -1 : rc == 0 && records() >= 0;
        free(w.p);
    }
    check("200 archives with a damaged header or table", ok);
}

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    program_path = argv[1];
    strcpy(dir, "/tmp/shader-extract.XXXXXX");
    if (!mkdtemp(dir)) return 1;
    snprintf(exe, sizeof exe, "%s/exe", dir), snprintf(dat, sizeof dat, "%s/dat", dir), snprintf(idx, sizeof idx, "%s/idx", dir);
    runs_make();
    memset(run_len, 0, sizeof run_len);
    for (int l = 1; l < 32; l++)  // (each symbol's length back from the decoder's table)
        for (uint64_t c = l > 1 ? runs.limit[l - 1] : 0; c < runs.limit[l]; c += (uint64_t)1 << (32 - l))
            run_len[runs.symbol[runs.at[l] + ((c - runs.first[l]) >> (32 - l))]] = (uint8_t)l;
    codes_of(run_len, 256, run_code);
    test_sha1();
    test_program();
    test_arguments();
    test_wanted_files();
    test_archive();
    test_index();
    nothing_asked(), g.wanted = calloc(1, SHA1_LEN), g.sent = calloc(1, 1), g.nwanted = 1;
    test_damage();
    char cmd[96];
    snprintf(cmd, sizeof cmd, "rm -rf '%s'", dir);
    if (system(cmd)) return 1;
    printf("%d checks, %d failed\n", checks, failures);
    _exit(fflush(stdout) || failures != 0);  // (the fixtures aren't freed)
}
