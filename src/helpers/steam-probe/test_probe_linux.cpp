// Linux tests for gw2-steam-probe. One source, three jobs:
//   -DBUILD_FAKE_LIB   a fake steamclient library that checks how it is called
//   run as "codesign"  a fake codesign that answers the way the Mac's does
//   otherwise          the test runner
// Everything is made up here. No Valve file is needed or included.
#ifdef BUILD_FAKE_LIB
// ================================================================ the fake library
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <string>

static std::string root() { const char *r = getenv("PROBE_TEST_ROOT"); return r ? r : ""; }
static void note(const char *what) {
  FILE *f = fopen((root() + "/calls").c_str(), "a");
  if (f) fprintf(f, "%s\n", what), fclose(f);
}
static bool is(const char *name) {
  static char s[64];
  if (!s[0]) {
    FILE *f = fopen((root() + "/scenario").c_str(), "r");
    if (!f || !fgets(s, sizeof s, f)) strcpy(s, "ok");
    if (f) fclose(f);
  }
  return !strcmp(s, name);
}
static void on_owner() {  // one thread for everything, and never the main one
  static long owner = 0;
  long me = syscall(SYS_gettid);
  if (!owner) owner = me;
  if (me != owner) note("ERROR second thread");
  if (me == getpid()) note("ERROR main thread");
}
__attribute__((constructor)) static void loaded() {
  note("loaded");
  const char *a = getenv("SteamAppId"), *g = getenv("SteamGameId");
  if (!a || !g || strcmp(a, "1284210") || strcmp(g, "1284210")) note("ERROR app context");
  if (getenv("SteamOverlayGameId")) note("ERROR overlay context");
  if (getenv("LEAK_CANARY")) note("ERROR parent environment");
}
static int32_t P() { return is("same_ids") ? 1 : 19088743; }
static int32_t U() { return is("same_ids") ? 1 : 36999800; }
static const uint32_t H = 54880137;
static uint8_t *ticket_at;
static int polls;
static bool leased, asked, cancelled;

static void unexpected() { note("ERROR unexpected slot"); }
typedef void (*Fn)();
struct Iface { Fn *table; };
static bool logged_on(void *) { on_owner(); if (is("hang")) for (;;) pause(); return !is("signed_out"); }
static int32_t get_user(void *) { on_owner(); return is("wrong_order") ? P() : U(); }
static uint32_t get_ticket(void *, void *buf, int cap, uint32_t *len, const void *identity) {
  on_owner();
  note("ticket");
  if (asked) note("ERROR second ticket");
  if (cap != 4096 || identity || *len) note("ERROR ticket arguments");
  for (int i = 0; i < cap; i++) if (static_cast<uint8_t *>(buf)[i]) { note("ERROR buffer not zeroed"); break; }
  asked = true;
  if (is("no_ticket")) return 0;
  for (int i = 0; i < 1024; i++) static_cast<uint8_t *>(buf)[i] = uint8_t("SECRETTICKET"[i % 12]);
  ticket_at = static_cast<uint8_t *>(buf);
  *len = is("too_long") ? 5000 : is("zero_length") ? 0 : 1024;
  return H;
}
static void check_wiped() {
  if (!ticket_at) return;
  for (int i = 0; i < 4096; i++) if (ticket_at[i]) { note("ERROR ticket not wiped"); return; }
}
static void cancel(void *, uint32_t h) { on_owner(); check_wiped(); note(h == H ? "cancel" : "ERROR cancel handle"); cancelled = true; }
static uint32_t app_id(void *) { on_owner(); return is("wrong_app") ? 480 : 1284210; }
static void frame(void *) {
  on_owner();
  check_wiped();
  if (is("crash") && asked) abort();
  if (is("hang_after_ticket") && asked) for (;;) pause();
}
static bool overlay(void *) { on_owner(); return is("overlay_on"); }
static bool subscribed(void *, uint32_t app) { on_owner(); return app == 1284210 && !is("no_licence"); }

template <int N> static Iface *make(Fn (&t)[N]) {
  for (Fn &f : t) if (!f) f = unexpected;
  Iface *i = new Iface;
  i->table = t;
  return i;
}
static Iface *user_if() { static Fn t[40]; t[0] = Fn(get_user); t[1] = Fn(logged_on); t[13] = Fn(get_ticket); t[17] = Fn(cancel); return make(t); }
static Iface *utils_if() { static Fn t[40]; t[9] = Fn(app_id); t[14] = Fn(frame); t[17] = Fn(overlay); return make(t); }
static Iface *apps_if() { static Fn t[40]; t[6] = Fn(subscribed); return make(t); }

static int32_t create_pipe(void *) { on_owner(); if (is("no_pipe")) return 0; note("pipe"); return P(); }
static bool release_pipe(void *, int32_t p) { on_owner(); note(p == P() ? "release_pipe" : "ERROR release pipe"); return !is("dirty"); }
static int32_t connect_user(void *, int32_t p) { on_owner(); if (p != P()) note("ERROR connect"); if (is("no_user")) return 0; note("user"); return U(); }
static void release_user(void *, int32_t p, int32_t u) {
  on_owner();
  if (asked && !cancelled && !is("no_ticket")) note("ERROR released before cancel");
  note(p == P() && u == U() ? "release_user" : "ERROR release user");
}
static void *get_user_if(void *, int32_t u, int32_t p, const char *v) {
  on_owner();
  if (u != U() || p != P() || strcmp(v, "SteamUser023")) { note("ERROR slot 5 arguments"); return nullptr; }
  return is("no_user023") ? nullptr : user_if();
}
static void *get_utils(void *, int32_t p, const char *v) { on_owner(); return p == P() && !strcmp(v, "SteamUtils010") ? utils_if() : nullptr; }
static void *get_apps(void *, int32_t u, int32_t p, const char *v) {
  on_owner();
  return u == U() && p == P() && !strcmp(v, "STEAMAPPS_INTERFACE_VERSION009") ? apps_if() : nullptr;
}
static void *get_generic(void *, int32_t u, int32_t p, const char *v) {
  on_owner();
  if (p != P()) note("ERROR generic pipe");
  if (!strcmp(v, "SteamUtils010") && u == 0) return utils_if();
  if (!strcmp(v, "SteamUser023") && u == U()) return user_if();
  return nullptr;
}

#pragma pack(push, 4)
struct Msg { int32_t user, id; uint8_t *data; int32_t size; };
#pragma pack(pop)

extern "C" {
void *CreateInterface(const char *v, int *code) {
  on_owner();
  if (code) note("ERROR factory status pointer");
  if (!strcmp(v, "SteamClient023") && !is("no_023")) {
    static Fn t[40];
    t[0] = Fn(create_pipe); t[1] = Fn(release_pipe); t[2] = Fn(connect_user); t[4] = Fn(release_user);
    t[5] = Fn(get_user_if); t[9] = Fn(get_utils); t[12] = Fn(get_generic); t[15] = Fn(get_apps);
    return make(t);
  }
  if (!strcmp(v, "SteamClient017")) { static Fn t[40]; return make(t); }  // every slot is an ERROR
  return nullptr;
}
bool Steam_BGetCallback(int32_t p, void *out, int32_t *aux) {
  on_owner();
  check_wiped();
  if (p != P() || !aux || *aux) { note("ERROR callback arguments"); return false; }
  if (leased) { note("ERROR fetch over a lease"); return false; }
  if (!asked) return false;
  static uint8_t data[64];
  Msg m = {U(), 0, data, 0};
  *aux = 1;
  int n = ++polls;
  if (is("flood")) { m.id = 304; m.size = 12; }
  else if (n <= 2) { m.id = 304; m.size = 12; }  // something unrelated always comes first
  else if (n == 3 && is("disconnected")) { m.id = 103; m.size = 4; }
  else if (n == 3 && !is("timeout")) {
    uint32_t h = is("other_handle") ? H + 1 : H;
    int32_t r = is("refused") ? 2 : 1;
    memcpy(data, &h, 4);
    memcpy(data + 4, &r, 4);
    m.id = 163;
    m.size = is("bad_size") ? 12 : 8;
    if (is("null_payload")) m.data = nullptr;
    if (is("other_user")) m.user++;
  } else return false;
  memcpy(out, &m, sizeof m);
  leased = true;
  note("fetch");
  return true;
}
#ifndef FAKE_NO_FREE
bool Steam_FreeLastCallback(int32_t p) {
  on_owner();
  note(leased && p == P() ? "free" : "ERROR free");
  leased = false;
  return true;
}
#endif
bool Steam_GetAPICallResult(int32_t, uint64_t, void *, int, int, bool *) { note("ERROR call result"); return false; }
void Steam_ReleaseThreadLocalMemory(int) { on_owner(); if (leased) note("ERROR lease at exit"); note("release_tls"); }
}

#else
// ================================================================ the runner
#include "steam_common.h"
#include <algorithm>
#include <map>
#include <set>
using namespace gw2;

static const char *const kHeader = "// fixture header, not Valve's\n#define FIXTURE 1\n";

static void put(const std::string &path, const std::string &text) {
  FILE *f = fopen(path.c_str(), "wb");
  if (!f || fwrite(text.data(), 1, text.size(), f) != text.size() || fclose(f)) { perror(path.c_str()); exit(2); }
}
static std::string get(const std::string &path) {
  std::string s;
  if (FILE *f = fopen(path.c_str(), "rb")) {
    char b[4096];
    size_t n;
    while ((n = fread(b, 1, sizeof b, f)) > 0) s.append(b, n);
    fclose(f);
  }
  return s;
}
static bool has(const std::string &s, const std::string &x) { return s.find(x) != std::string::npos; }

// ---------------------------------------------------------------- fake codesign

static int fake_codesign(int argc, char **argv) {
  std::string self = argv[0], root = self.substr(0, self.rfind('/')), log, req, path = argv[argc - 1];
  bool verify = false, strict = false, all = false, code_only = false, arm = false;
  for (int i = 1; i < argc; i++) {
    std::string a = argv[i];
    log += a + "|";
    verify |= a == "--verify"; strict |= a == "--strict"; all |= a == "--all-architectures";
    code_only |= a == "--ignore-resources";
    if (a == "--architecture" && i + 1 < argc) arm = !strcmp(argv[i + 1], "arm64");
    if (starts_with(a, "-R=")) req = a.substr(3);
  }
  FILE *f = fopen((root + "/codesign.log").c_str(), "a");
  if (f) fprintf(f, "%s\n", log.c_str()), fclose(f);
  std::string base = path.substr(path.rfind('/') + 1), tree = get(root + "/tree");
  const char *id = base == "Breakpad" ? "com.googlecode.google-breakpad"
                   : base == "breakpadUtilities.dylib" ? "breakpadUtilities" : "com.valvesoftware.steam";
  if (!verify || !strict || all == arm ||
      req != std::string("anchor apple generic and identifier \"") + id + "\" and certificate leaf[subject.OU] = \"MXGJJ98X76\"") {
    fprintf(stderr, "%s: test-requirement: code failed to satisfy specified code requirement(s)\n", path.c_str());
    return 3;
  }
  if (all && base != "Steam.app") {
    fprintf(stderr, "%s: An internal error has occurred.\n", path.c_str());
    return 1;
  }
  if (base == "Steam.app" && tree == "app_bad") return 1;
  if (base == "libaudio.dylib" && tree == "sibling_bad") {
    fprintf(stderr, "%s: invalid signature (code or signature have been modified)\nIn architecture: arm64\n", path.c_str());
    return 1;
  }
  if (base == "Breakpad") {
    if (tree == "breakpad_binary_bad") {
      // Report only the header in the strict run, so nothing but the code identity check can catch it.
      if (code_only) return fprintf(stderr, "%s: invalid signature (code or signature have been modified)\n", path.c_str()), 1;
    }
    std::string folder = path.substr(0, path.rfind('/')), header = folder + "/Headers/Breakpad.h", text = get(header);
    if (code_only) return 0;
    if (text != kHeader) {
      fprintf(stderr, "--prepared:%s\n%s: a sealed resource is missing or invalid\n", path.c_str(), path.c_str());
      fprintf(stderr, "file modified: %s\n", header.c_str());
      if (tree == "second_resource") fprintf(stderr, "file modified: %s/Resources/Info.plist\n", folder.c_str());
      if (tree == "added_resource") fprintf(stderr, "file added: %s/Resources/extra\n", folder.c_str());
      if (tree == "new_format") fprintf(stderr, "something codesign never said before\n");
      if (tree == "other_arch") fprintf(stderr, "In architecture: x86_64\n");
      return 1;
    }
  }
  return 0;
}

// ---------------------------------------------------------------- fixtures

static void w32(std::string &s, uint32_t v) { for (int i = 0; i < 4; i++) s += char(v >> (8 * i)); }
static void b32(std::string &s, uint32_t v) { for (int i = 3; i >= 0; i--) s += char(v >> (8 * i)); }

static std::string macho(const std::vector<std::string> &deps, const std::vector<std::string> &names, const std::string &tail = "") {
  std::string trie(1, '\0');
  trie += char(names.size());
  size_t node = 2;
  for (const std::string &n : names) node += n.size() + 2 + 2;
  for (const std::string &n : names) {
    trie += "_" + n;
    trie += '\0';
    trie += char(0x80 | (node & 0x7f));
    trie += char(node >> 7);
    node += 4;
  }
  for (size_t i = 0; i < names.size(); i++) trie += std::string("\x02\x00\x10\x00", 4);
  std::string cmds;
  for (const std::string &d : deps) {
    uint32_t size = uint32_t((24 + d.size() + 8) & ~7u);
    std::string c;
    w32(c, 0xc); w32(c, size); w32(c, 24); w32(c, 0); w32(c, 0); w32(c, 0);
    c += d;
    c.resize(size, '\0');
    cmds += c;
  }
  uint32_t total = uint32_t(cmds.size() + 16);
  w32(cmds, 0x80000033); w32(cmds, 16); w32(cmds, 32 + total); w32(cmds, uint32_t(trie.size()));
  std::string h;
  w32(h, 0xfeedfacf); w32(h, 0x0100000c); w32(h, 0); w32(h, 6); w32(h, uint32_t(deps.size() + 1)); w32(h, total); w32(h, 0); w32(h, 0);
  return h + cmds + trie + tail;
}
static std::string fat(const std::string &arm) {
  std::string x86(64, 'x'), s;
  b32(s, 0xcafebabe); b32(s, 2);
  b32(s, 0x01000007); b32(s, 3); b32(s, 48); b32(s, 64); b32(s, 0);
  b32(s, 0x0100000c); b32(s, 0); b32(s, 112); b32(s, uint32_t(arm.size())); b32(s, 0);
  return s + x86 + arm;
}

static std::string g_here, g_root, g_dir;
static void sh(const std::string &c) { if (system(c.c_str())) { fprintf(stderr, "fixture step failed\n"); exit(2); } }

static std::vector<std::string> all_symbols(size_t n = SYM_REQUIRED) { return {kSymbols, kSymbols + n}; }
static const char kVersions[] = "SteamClient017\0SteamClient023";
static std::string client_macho(const std::vector<std::string> &names) {
  return fat(macho({"@loader_path/libtier0_s.dylib", "@loader_path/libvstdlib_s.dylib", "@loader_path/libaudio.dylib", "/usr/lib/libSystem.B.dylib"},
                   names, std::string(kVersions, sizeof kVersions)));
}

static void fresh(const std::string &scenario = "ok", const std::string &tree = "") {
  sh("rm -rf '" + g_root + "' && mkdir -p '" + g_dir + "/" BREAKPAD_A "Headers' '" + g_dir + "/" BREAKPAD_A "Resources' '" + g_dir +
     "/" BREAKPAD_A "_CodeSignature' '" + g_root + "/Applications/Steam.app' && chmod -R go-w '" + g_root + "'");
  for (const ObjectSpec &o : kObjects) put(g_dir + "/" + o.file, "x");
  sh("cp '" + g_here + "/libfake.so' '" + g_dir + "/steamclient.dylib'");
  sh("cp '" + g_here + "/test_probe_linux' '" + g_root + "/codesign'");
  put(g_dir + "/steamclient.dylib.macho", client_macho(all_symbols()));
  std::string sys = "/usr/lib/libSystem.B.dylib", t0 = "@loader_path/libtier0_s.dylib";
  put(g_dir + "/libtier0_s.dylib.macho", macho({"@loader_path/crashhandler.dylib", sys}, {"a"}));
  put(g_dir + "/libvstdlib_s.dylib.macho", macho({t0, sys}, {"a"}));
  put(g_dir + "/libaudio.dylib.macho", macho({t0, "/System/Library/Frameworks/CoreAudio.framework/CoreAudio"}, {"a"}));
  put(g_dir + "/crashhandler.dylib.macho", macho({"@loader_path/" BREAKPAD_A "Breakpad", sys}, {"a"}));
  put(g_dir + "/" BREAKPAD_A "Breakpad.macho", macho({"@loader_path/Resources/breakpadUtilities.dylib", sys}, {"a"}));
  put(g_dir + "/" BREAKPAD_A "Resources/breakpadUtilities.dylib.macho", macho({sys}, {"a"}));
  put(g_dir + "/" BREAKPAD_A "_CodeSignature/CodeResources", "seal");
  put(g_dir + "/" BREAKPAD_A "Headers/Breakpad.h", kHeader);
  put(g_root + "/scenario", scenario);
  put(g_root + "/tree", tree);
  put(g_root + "/steam_process", "running");
}
static std::string crlf() {
  std::string s;
  for (const char *p = kHeader; *p; p++) { if (*p == '\n') s += '\r'; s += *p; }
  return s;
}
static void header(const std::string &text) { put(g_dir + "/" BREAKPAD_A "Headers/Breakpad.h", text); }

// ---------------------------------------------------------------- checks

static int g_checks = 0, g_failed = 0, g_cases = 0;
static std::string g_case;
static bool g_case_ok = true;
static void check(bool ok, const std::string &what) {
  g_checks++;
  if (ok) return;
  g_failed++;
  g_case_ok = false;
  printf("  FAILED: %s\n", what.c_str());
}
static void end_case() {
  if (!g_case.empty()) printf("%s %s\n", g_case_ok ? "ok  " : "FAIL", g_case.c_str());
}
static void begin_case(const std::string &name) {
  end_case();
  g_case = name;
  g_case_ok = true;
  g_cases++;
}

struct Out { int exit; std::string text, calls; int ms; };
static size_t count(const std::string &s, const std::string &line) {
  size_t n = 0;
  for (size_t at = 0; (at = s.find(line + "\n", at)) != std::string::npos; at += line.size())
    if (!at || s[at - 1] == '\n') n++;
  return n;
}
static Out run(const std::string &args, const std::string &bin = "probe") {
  Out o;
  remove((g_root + "/calls").c_str());
  remove((g_root + "/codesign.log").c_str());
  int64_t t = now_ms();
  std::string cmd = "LEAK_CANARY=1 SteamAppId=1 DYLD_X=1 PROBE_TEST_ROOT='" + g_root + "' '" + g_here + "/" + bin + "' " + args + " 2>&1";
  FILE *p = popen(cmd.c_str(), "r");
  char b[4096];
  size_t n;
  while ((n = fread(b, 1, sizeof b, p)) > 0) o.text.append(b, n);
  int st = pclose(p);
  o.exit = WIFEXITED(st) ? WEXITSTATUS(st) : -1;
  o.ms = int(now_ms() - t);
  o.calls = get(g_root + "/calls");
  // True for every run, whatever it tests.
  check(!has(o.calls, "ERROR"), "the fake library saw a wrong call:\n" + o.calls);
  for (const char *secret : {"SECRETTICKET", "19088743", "36999800", "54880137", "54880138", "3456789", "0x"})
    check(!has(o.text, secret), std::string("output holds a secret: ") + secret);
  check(!has(o.text, g_root), "output holds a path");
  return o;
}
static void want(const Out &o, int code, const std::string &reason) {
  check(o.exit == code, "exit " + std::to_string(o.exit) + ", wanted " + std::to_string(code) + "\n" + o.text);
  check(has(o.text, "reason=" + reason + "\n"), "reason is not " + reason + "\n" + o.text);
}
static void released(const Out &o) {
  size_t tls = o.calls.find("release_tls\n"), user = o.calls.find("release_user\n"), pipe = o.calls.find("release_pipe\n");
  check(tls != std::string::npos && tls < user && user < pipe && pipe != std::string::npos, "release order\n" + o.calls);
  check(count(o.calls, "release_user") == 1 && count(o.calls, "release_pipe") == 1, "released once");
  check(count(o.calls, "fetch") == count(o.calls, "free"), "each fetch freed once");
}

int main(int argc, char **argv) {
  std::string name = argv[0];
  if (ends_with(name, "/codesign")) return fake_codesign(argc, argv);
  setvbuf(stdout, nullptr, _IOLBF, 0);
  g_here = canonical("/proc/self/exe");
  g_here.resize(g_here.rfind('/'));  // the build folder, so two builds can be tested at once
  char tmp[] = "/tmp/gw2-probe-test.XXXXXX";
  if (!mkdtemp(tmp)) return 2;
  g_root = canonical(tmp) + "/root";
  g_dir = g_root + "/home/Library/Application Support/Steam/Steam.AppBundle/Steam/Contents/MacOS";
  setenv("PROBE_TEST_ROOT", g_root.c_str(), 1);
  const std::string allow = " --allow-breakpad-crlf-exception";
  Out o;

  // -------- the real limits, one per process so they can run side by side
  const std::string real = argc > 1 ? argv[1] : "";
  if (real == "--real-ticket") {
    begin_case("real times: 15 s ticket limit");
    fresh("timeout");
    o = run("--ticket-test --hold 5", "probe_real_times");
    want(o, 22, "ticket_deadline");
    check(o.ms >= 15000 && o.ms < 17000 && has(o.text, "ticket.limit_ms=15000"), "took " + std::to_string(o.ms) + " ms");
  } else if (real == "--real-hold") {
    begin_case("real times: 5 s hold");
    fresh();
    o = run("--ticket-test --hold 5", "probe_real_times");
    want(o, 0, "none");
    check(o.ms >= 5000 && o.ms < 7000, "took " + std::to_string(o.ms) + " ms");
  } else if (real == "--real-watchdog") {
    begin_case("real times: 30 s supervisor limit");
    fresh("hang_after_ticket");
    o = run("--ticket-test", "probe_real_times");
    want(o, 24, "worker_timeout");
    check(o.ms >= 30000 && o.ms < 31500, "took " + std::to_string(o.ms) + " ms");
  }
  if (!real.empty()) {
    end_case();
    sh(std::string("rm -rf '") + tmp + "'");
    printf("%d cases, %d checks, %d failed\n", g_cases, g_checks, g_failed);
    return g_failed || !g_cases ? 1 : 0;
  }

  // -------- pieces
  begin_case("sha256 known answers and fixture hashes");
  check(sha256_hex(reinterpret_cast<const uint8_t *>("abc"), 3) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "abc");
  check(sha256_hex(nullptr, 0) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "empty");
  std::string million(1000000, 'a');
  check(sha256_hex(reinterpret_cast<const uint8_t *>(million.data()), million.size()) == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0", "million");
  check(sha256_hex(reinterpret_cast<const uint8_t *>(kHeader), strlen(kHeader)) == SEALED_SHA, "SEALED_SHA in the Makefile");
  check(sha256_hex(reinterpret_cast<const uint8_t *>(crlf().data()), crlf().size()) == SHIPPED_SHA, "SHIPPED_SHA in the Makefile");

  begin_case("mach-o parser: exports, thin and fat, damaged files");
  {
    std::string full = client_macho(all_symbols(SYM_COUNT));
    std::vector<uint8_t> v(full.begin(), full.end());
    MachO m = parse_macho(v);
    check(m.ok && m.deps.size() == 4, "fat file parses");
    for (const char *s : kSymbols) check(m.ok && macho_exports(m, s), s);
    check(!macho_exports(m, "Steam_") && !macho_exports(m, "Steam_BGetCallbackX") && !macho_exports(m, "Nope"), "no false hits");
    for (size_t n = 0; n < v.size(); n++) {  // every truncation, in its own allocation so ASan sees any overread
      std::vector<uint8_t> cut(v.begin(), v.begin() + long(n));
      MachO c = parse_macho(cut);
      if (c.ok) macho_exports(c, kSymbols[0]);
    }
    srand(1);
    for (int i = 0; i < 20000; i++) {
      std::vector<uint8_t> bad = v;
      for (int k = 0; k < 4; k++) bad[size_t(rand()) % bad.size()] = uint8_t(rand());
      MachO c = parse_macho(bad);
      if (c.ok) for (const char *s : kSymbols) macho_exports(c, s);
    }
  }

  // -------- inspect
  begin_case("inspect: clean install passes and loads nothing");
  fresh();
  o = run("--inspect");
  want(o, 0, "none");
  check(o.calls.empty(), "nothing was loaded");
  check(has(o.text, "breakpad_exception_eligible=false") && has(o.text, "strict_failures=0"), "no exception needed");
  check(has(o.text, "steamclient: present=yes dependencies_in_chain=yes arm64_strict=yes all_architectures=no"), "both signature checks recorded");
  check(has(o.text, "static_string.SteamClient023=yes") && has(o.text, "static_string.SteamClient024=no"), "version strings");
  check(has(o.text, "static_export.Steam_IsKnownInterface=no (optional)"), "optional symbols recorded");
  {
    std::string log = get(g_root + "/codesign.log");
    check(count(log, "x") == 0 && std::count(log.begin(), log.end(), '\n') == 1 + 7 * 2, "one app check, seven objects twice\n" + log);
  }

  begin_case("inspect: CRLF header is reported, eligible, still exit 10");
  fresh();
  header(crlf());
  o = run("--inspect");
  want(o, 10, "breakpad_exception_not_allowed");
  check(o.calls.empty(), "nothing was loaded");
  check(has(o.text, "breakpad.strict_failure=file modified: Versions/A/Headers/Breakpad.h"), "the real failure is named");
  check(has(o.text, "breakpad_exception_eligible=true") && has(o.text, "breakpad_exception_used=false"), "eligible, not used");
  check(has(o.text, "breakpad.header_is_shipped_file=yes") && has(o.text, "breakpad.header_lf_matches_seal=yes"), "both hashes");
  check(run("--inspect" + allow).exit == 64, "inspect takes no exception flag");

  begin_case("exception: refused without the flag, allowed with it");
  o = run("--preflight");
  want(o, 10, "breakpad_exception_not_allowed");
  check(o.calls.empty(), "nothing was loaded without the flag");
  o = run("--preflight" + allow);
  want(o, 0, "none");
  check(has(o.text, "breakpad_exception_used=true"), "the use is reported");
  released(o);

  begin_case("exception: mixed line endings also match the seal");
  { std::string h = crlf(); h.erase(h.find('\r'), 1); header(h); }
  o = run("--preflight" + allow);
  want(o, 0, "none");
  check(has(o.text, "breakpad.header_is_shipped_file=no") && has(o.text, "breakpad.header_lf_matches_seal=yes"), "by the LF rule");

  begin_case("exception: refused when the header text changed");
  header(crlf() + "// more\r\n");
  o = run("--preflight" + allow);
  want(o, 10, "library_signature");
  check(o.calls.empty() && has(o.text, "breakpad_exception_eligible=false"), "not eligible");

  for (const char *tree : {"breakpad_binary_bad", "second_resource", "added_resource", "new_format", "other_arch", "sibling_bad"}) {
    begin_case(std::string("exception: refused for ") + tree);
    fresh("ok", tree);
    header(crlf());
    o = run("--preflight" + allow);
    want(o, 10, "library_signature");
    check(o.calls.empty() && has(o.text, "breakpad_exception_eligible=false"), "not eligible, nothing loaded");
    if (!strcmp(tree, "breakpad_binary_bad")) check(has(o.text, "breakpad.arm64_code_identity=no"), "caught by the code check");
  }

  begin_case("trust: bad app, missing file, symlink, writable file, foreign dependency");
  fresh("ok", "app_bad");
  want(run("--preflight"), 10, "app_signature");
  fresh();
  remove((g_dir + "/crashhandler.dylib").c_str());
  want(run("--preflight"), 10, "library_missing");
  fresh();
  sh("mv '" + g_dir + "/libaudio.dylib' '" + g_root + "/a' && ln -s '" + g_root + "/a' '" + g_dir + "/libaudio.dylib'");
  want(run("--preflight"), 10, "library_missing");
  fresh();
  sh("mv '" + g_dir + "' '" + g_root + "/m' && ln -s '" + g_root + "/m' '" + g_dir + "'");
  want(run("--preflight"), 10, "library_dir_missing_or_not_canonical");
  fresh();
  sh("chmod o+w '" + g_dir + "/libaudio.dylib'");
  want(run("--preflight"), 10, "foreign_owner_or_world_writable");
  for (const char *dep : {"/opt/evil.dylib", "@rpath/x.dylib", "@loader_path/other.dylib", "/usr/lib/../../tmp/x.dylib"}) {
    fresh();
    put(g_dir + "/libaudio.dylib.macho", macho({dep}, {"a"}));
    o = run("--preflight");
    want(o, 10, "dependency_outside_chain");
    check(o.calls.empty(), "nothing was loaded");
  }

  begin_case("missing symbol: static export table");
  for (int i = 0; i < SYM_REQUIRED; i++) {
    fresh();
    std::vector<std::string> n = all_symbols();
    n.erase(n.begin() + i);
    put(g_dir + "/steamclient.dylib.macho", client_macho(n));
    o = run(i % 2 ? "--inspect" : "--preflight");
    want(o, 11, "static_export_missing");
    check(o.calls.empty() && has(o.text, std::string("static_export.") + kSymbols[i] + "=no"), kSymbols[i]);
  }
  begin_case("missing symbol: found only after loading");
  fresh();
  sh("cp '" + g_here + "/libfake_nofree.so' '" + g_dir + "/steamclient.dylib'");
  o = run("--preflight");
  want(o, 11, "dlsym_missing");
  check(has(o.text, "symbol.Steam_FreeLastCallback=no"), "the symbol is named");

  // -------- preflight
  begin_case("preflight: happy path asks for no ticket");
  fresh("overlay_on");
  o = run("--preflight");
  want(o, 0, "none");
  released(o);
  check(!has(o.calls, "ticket") && has(o.text, "ticket_requested=no"), "no ticket");
  check(has(o.text, "interface.slot5_order_proven=yes") && has(o.text, "overlay_enabled_hint=yes"), "order and hint");
  check(has(o.text, "factory.SteamClient017=yes") && has(o.text, "factory.SteamClient024=no"), "factories");
  begin_case("preflight: equal pipe and user values are called ambiguous");
  fresh("same_ids");
  o = run("--preflight");
  want(o, 0, "none");
  check(has(o.text, "interface.slot5_order_proven=ambiguous"), "not claimed as proof");

  begin_case("preflight: Steam closed or untrusted is never started or loaded");
  fresh();
  remove((g_root + "/steam_process").c_str());
  o = run("--preflight");
  want(o, 13, "steam_not_running");
  check(o.calls.empty(), "nothing was loaded");
  put(g_root + "/steam_process", "untrusted");
  o = run("--preflight");
  want(o, 10, "steam_process_untrusted");
  check(o.calls.empty(), "nothing was loaded");

  struct { const char *scenario; int code; const char *reason; } early[] = {
      {"no_023", 12, "client023_missing"}, {"no_pipe", 13, "pipe_failed"}, {"no_user", 13, "user_failed"},
      {"no_user023", 14, "interface_missing"}, {"wrong_order", 14, "user_handle_order"}, {"wrong_app", 15, "app_id"},
      {"signed_out", 16, "not_logged_on"}, {"no_licence", 17, "not_subscribed"}};
  for (auto &c : early) {
    begin_case(std::string("no ticket after ") + c.scenario);
    fresh(c.scenario);
    for (const char *mode : {"--preflight", "--ticket-test --hold 5"}) {
      o = run(mode);
      want(o, c.code, c.reason);
      check(!has(o.calls, "ticket"), "no ticket");
      check(count(o.calls, "pipe") == count(o.calls, "release_pipe") && count(o.calls, "user") == count(o.calls, "release_user"), "cleaned up\n" + o.calls);
    }
  }

  // -------- ticket
  begin_case("ticket: happy path, one request, one cancel");
  fresh();
  o = run("--ticket-test");
  want(o, 0, "none");
  released(o);
  check(count(o.calls, "ticket") == 1 && count(o.calls, "cancel") == 1, "one of each");
  check(has(o.text, "callback.size=8") && has(o.text, "callback.result=1") && has(o.text, "ticket.bytes=1024"), "sizes and result");
  check(has(o.text, "ticket.buffer_wiped=yes") && has(o.text, "callback.others=2"), "wiped, others counted");
  begin_case("ticket: with the CRLF exception and --hold 5");
  header(crlf());
  o = run("--ticket-test --hold 5" + allow);
  want(o, 0, "none");
  released(o);
  check(o.ms >= 300 && has(o.text, "hold_completed=yes") && has(o.text, "last_stage=done"), "held");

  struct { const char *scenario; int code; const char *reason; bool cancel; } late[] = {
      {"no_ticket", 20, "ticket_result_invalid", false}, {"zero_length", 20, "ticket_result_invalid", true},
      {"too_long", 20, "ticket_result_invalid", true}, {"other_handle", 21, "callback_handle_mismatch", true},
      {"other_user", 21, "callback_user_mismatch", true}, {"refused", 21, "callback_not_ok", true},
      {"bad_size", 21, "callback_malformed", true}, {"null_payload", 21, "callback_malformed", true},
      {"disconnected", 21, "disconnected", true}, {"timeout", 22, "ticket_deadline", true},
      {"flood", 22, "ticket_deadline", true}, {"dirty", 23, "pipe_release_failed", true}};
  for (auto &c : late) {
    begin_case(std::string("ticket: ") + c.scenario);
    fresh(c.scenario);
    o = run("--ticket-test --hold 5");
    want(o, c.code, c.reason);
    released(o);
    check(count(o.calls, "ticket") == 1 && count(o.calls, "cancel") == size_t(c.cancel), "requested once, cancelled if issued");
    check(has(o.text, c.code == 23 ? "cleanup=failed" : "cleanup=ok"), "cleanup reported");
  }

  begin_case("watchdog: a stuck call is killed on time");
  for (const char *s : {"hang", "hang_after_ticket"}) {
    fresh(s);
    o = run("--ticket-test");
    want(o, 24, "worker_timeout");
    check(o.ms >= 2900 && o.ms < 4500, "took " + std::to_string(o.ms) + " ms");
    check(has(o.text, "cleanup=failed"), "a kill is not a clean cancel");
  }
  sh("! pgrep -f '^" + g_here + "/probe --worker'");
  begin_case("crash in the library is contained");
  fresh("crash");
  o = run("--ticket-test");
  want(o, 24, "worker_abnormal");
  check(has(o.text, "last_stage=ticket") && has(o.text, "cleanup=failed"), "stage kept");

  // -------- command line and the launcher build
  begin_case("usage: everything else is refused");
  fresh();
  for (const char *a : {"", "--help", "--ticket-test --hold 6", "--ticket-test --hold", "--ticket-test --hold 5 --hold 5", "--preflight --hold 5",
                        "--inspect --preflight", "--worker-preflight", "--worker-ticket-test", "--worker-inspect 3</dev/null", "--preflight 480"}) {
    o = run(a);
    check(o.exit == 64 && o.calls.empty(), std::string("args: ") + a);
  }
  begin_case("preflight-only build has no ticket mode");
  o = run("--preflight", "probe_preflight");
  want(o, 0, "none");
  check(!has(o.calls, "ticket"), "no ticket");
  check(run("--ticket-test", "probe_preflight").exit == 64 && run("--worker-ticket-test", "probe_preflight").exit == 64, "mode refused");
  check(!has(run("", "probe_preflight").text, "ticket"), "not in the usage text");
  check(has(get(g_here + "/probe"), "--ticket-test") && !has(get(g_here + "/probe_preflight"), "--ticket-test") &&
            !has(get(g_here + "/probe_preflight"), "--worker-ticket"), "not in the binary");

  end_case();
  sh(std::string("rm -rf '") + tmp + "'");
  printf("%d cases, %d checks, %d failed\n", g_cases, g_checks, g_failed);
  return g_failed ? 1 : 0;
}
#endif
