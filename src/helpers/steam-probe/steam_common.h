// What gw2-steam-probe.cpp and its tests share: the static trust checks and the native Steam session.
// No Valve headers, no Valve files.
//
// Rules this file keeps:
//  - evaluate_trust() never calls dlopen.
//  - Nothing here prints a path, a handle, a Steam ID or a raw library error.
//  - Nothing here can request a ticket. That code is only in gw2-steam-probe.cpp.
#pragma once
#ifndef __STDC_WANT_LIB_EXT1__
#define __STDC_WANT_LIB_EXT1__ 1
#endif
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pwd.h>
#include <signal.h>
#include <spawn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <string>
#include <vector>
#ifdef __APPLE__
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>
#include <libproc.h>
#include <mach-o/dyld.h>
#include <sys/proc_info.h>
#endif

#if defined(__APPLE__) && defined(PROBE_TEST)
#error "PROBE_TEST replaces the trust checks with fixtures. It must never be in a Mac build."
#endif

namespace gw2 {

static const uint32_t kAppId = 1284210;
#define GW2_APP_ID_TEXT "1284210"
#define GW2_TEAM "MXGJJ98X76"

#ifndef SEALED_SHA
#define SEALED_SHA "32f36cb177477b3ef278371edabb6e7d0f4dace07cb8ac42e2e6db1391ad8b4c"
#endif
#ifndef SHIPPED_SHA
#define SHIPPED_SHA "9baee4ea190a060853cb8ade6055341cbdae7947531aa835fa10548a6e8f1128"
#endif

// ---------------------------------------------------------------- results

enum ExitCode : uint8_t {
  EXIT_PASS = 0,
  EXIT_UNTRUSTED = 10,
  EXIT_EXPORT = 11,
  EXIT_FACTORY = 12,
  EXIT_NO_CLIENT = 13,
  EXIT_INTERFACE = 14,
  EXIT_WRONG_APP = 15,
  EXIT_LOGIN = 16,
  EXIT_NO_LICENCE = 17,
  EXIT_BAD_REQUEST = 20,
  EXIT_REJECTED = 21,
  EXIT_EXPIRED = 22,
  EXIT_CLEANUP = 23,
  EXIT_WATCHDOG = 24,
  EXIT_USAGE = 64
};

static inline const char *status_word(int code) {
  switch (code) {
    case EXIT_PASS: return "pass";
    case EXIT_UNTRUSTED: return "untrusted_or_missing_install";
    case EXIT_EXPORT: return "required_export_missing";
    case EXIT_FACTORY: return "factory_mismatch";
    case EXIT_NO_CLIENT: return "no_running_client_or_connection";
    case EXIT_INTERFACE: return "interface_mismatch";
    case EXIT_WRONG_APP: return "wrong_app_id";
    case EXIT_LOGIN: return "login_unavailable";
    case EXIT_NO_LICENCE: return "no_entitlement";
    case EXIT_BAD_REQUEST: return "invalid_request_result";
    case EXIT_REJECTED: return "rejected_or_mismatched_completion";
    case EXIT_EXPIRED: return "expired";
    case EXIT_CLEANUP: return "cleanup_failed";
    case EXIT_WATCHDOG: return "watchdog_or_abnormal_exit";
    case EXIT_USAGE: return "usage";
  }
  return "invalid";
}

#define GW2_REASONS(X)                                                                        \
  X(none) X(app_missing_or_not_canonical) X(app_signature) X(library_dir_missing_or_not_canonical) \
  X(foreign_owner_or_world_writable) X(library_missing) X(dependency_outside_chain)            \
  X(library_signature) X(breakpad_exception_not_allowed) X(changed_during_check)               \
  X(static_export_missing) X(steam_not_running) X(steam_process_untrusted) X(dlopen_failed)    \
  X(unexpected_image) X(dlsym_missing) X(client023_missing) X(pipe_failed) X(user_failed)      \
  X(interface_missing) X(user_handle_order) X(app_id) X(not_logged_on) X(not_subscribed)       \
  X(ticket_result_invalid) X(callback_malformed) X(callback_user_mismatch)                     \
  X(callback_handle_mismatch) X(callback_not_ok) X(disconnected) X(ticket_deadline)            \
  X(no_time_left_for_ticket) X(pipe_release_failed) X(worker_timeout) X(worker_abnormal)       \
  X(worker_status_invalid) X(interrupted) X(thread_failed)
enum Reason : uint8_t {
#define X(n) R_##n,
  GW2_REASONS(X)
#undef X
  R_COUNT
};
static inline const char *reason_word(unsigned r) {
  static const char *const names[] = {
#define X(n) #n,
      GW2_REASONS(X)
#undef X
  };
  return r < R_COUNT ? names[r] : "invalid";
}

struct Verdict {
  ExitCode code;
  Reason reason;
  bool ok() const { return code == EXIT_PASS; }
};
static const Verdict kPass = {EXIT_PASS, R_none};

// 0 means the check did not run, so a zeroed record can never read as a pass.
enum Tri : uint8_t { NOT_CHECKED = 0, T_YES = 1, T_NO = 2 };
static inline Tri tri(bool b) { return b ? T_YES : T_NO; }
static inline const char *tri_word(uint8_t t) { return t == T_YES ? "yes" : t == T_NO ? "no" : "not_checked"; }

// ---------------------------------------------------------------- small helpers

static inline int64_t now_ms() {
  timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return int64_t(t.tv_sec) * 1000 + t.tv_nsec / 1000000;
}
static inline void nap_ms(int ms) {
  timespec t = {ms / 1000, (ms % 1000) * 1000000L};
  nanosleep(&t, nullptr);
}
static inline bool starts_with(const std::string &s, const char *p) { return s.compare(0, strlen(p), p) == 0; }
static inline bool ends_with(const std::string &s, const char *p) {
  size_t n = strlen(p);
  return s.size() >= n && s.compare(s.size() - n, n, p) == 0;
}

static inline bool read_file(const std::string &path, std::vector<uint8_t> &out, size_t limit) {
  int fd = open(path.c_str(), O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
  if (fd < 0) return false;
  struct stat st;
  bool ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_size >= 0 && size_t(st.st_size) <= limit;
  if (ok) {
    out.resize(size_t(st.st_size));
    size_t at = 0;
    while (at < out.size()) {
      ssize_t n = read(fd, out.data() + at, out.size() - at);
      if (n < 0 && errno == EINTR) continue;
      if (n <= 0) break;
      at += size_t(n);
    }
    ok = at == out.size();
  }
  close(fd);
  return ok;
}

// My own SHA-256, so the Linux tests run the same code as the Mac.
static inline std::string sha256_hex(const uint8_t *data, size_t len) {
  static const uint32_t k[64] = {
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
      0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
      0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
      0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
      0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
      0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};
  uint32_t h[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
  std::vector<uint8_t> m(data, data + len);
  m.push_back(0x80);
  while (m.size() % 64 != 56) m.push_back(0);
  for (int i = 7; i >= 0; i--) m.push_back(uint8_t((uint64_t(len) * 8) >> (i * 8)));
  auto rot = [](uint32_t v, int n) { return (v >> n) | (v << (32 - n)); };
  for (size_t at = 0; at < m.size(); at += 64) {
    uint32_t w[64];
    for (int i = 0; i < 16; i++)
      w[i] = uint32_t(m[at + i * 4]) << 24 | uint32_t(m[at + i * 4 + 1]) << 16 | uint32_t(m[at + i * 4 + 2]) << 8 | m[at + i * 4 + 3];
    for (int i = 16; i < 64; i++)
      w[i] = w[i - 16] + (rot(w[i - 15], 7) ^ rot(w[i - 15], 18) ^ (w[i - 15] >> 3)) + w[i - 7] +
             (rot(w[i - 2], 17) ^ rot(w[i - 2], 19) ^ (w[i - 2] >> 10));
    uint32_t a[8];
    memcpy(a, h, sizeof a);
    for (int i = 0; i < 64; i++) {
      uint32_t t1 = a[7] + (rot(a[4], 6) ^ rot(a[4], 11) ^ rot(a[4], 25)) + ((a[4] & a[5]) ^ (~a[4] & a[6])) + k[i] + w[i];
      uint32_t t2 = (rot(a[0], 2) ^ rot(a[0], 13) ^ rot(a[0], 22)) + ((a[0] & a[1]) ^ (a[0] & a[2]) ^ (a[1] & a[2]));
      memmove(a + 1, a, 7 * sizeof *a);
      a[4] += t1;
      a[0] = t1 + t2;
    }
    for (int i = 0; i < 8; i++) h[i] += a[i];
  }
  char out[65];
  for (int i = 0; i < 8; i++) snprintf(out + i * 8, 9, "%08x", h[i]);
  return out;
}

static inline std::vector<uint8_t> crlf_to_lf(const std::vector<uint8_t> &in) {
  std::vector<uint8_t> out;
  out.reserve(in.size());
  for (size_t i = 0; i < in.size(); i++)
    if (!(in[i] == '\r' && i + 1 < in.size() && in[i + 1] == '\n')) out.push_back(in[i]);
  return out;
}

// ---------------------------------------------------------------- arm64 Mach-O, read only

struct MachO {
  bool ok = false;
  std::vector<std::string> deps;
  const uint8_t *slice = nullptr;
  size_t slice_len = 0;
  const uint8_t *trie = nullptr;
  size_t trie_len = 0;
};

static inline uint32_t le32(const uint8_t *p) { return p[0] | uint32_t(p[1]) << 8 | uint32_t(p[2]) << 16 | uint32_t(p[3]) << 24; }
static inline uint32_t be32(const uint8_t *p) { return p[3] | uint32_t(p[2]) << 8 | uint32_t(p[1]) << 16 | uint32_t(p[0]) << 24; }

static inline MachO parse_macho(const std::vector<uint8_t> &f) {
  const uint32_t kArm64 = 0x0100000c;
  MachO m;
  const uint8_t *p = f.data();
  size_t n = f.size();
  if (n < 32) return m;
  if (be32(p) == 0xcafebabe) {
    uint32_t count = be32(p + 4);
    bool found = false;
    if (count > 16) return m;
    for (uint32_t i = 0; i < count && !found; i++) {
      size_t at = 8 + size_t(i) * 20;
      if (at + 20 > n) return m;
      if (be32(p + at) != kArm64 || (be32(p + at + 4) & 0x00ffffff) != 0) continue;  // plain arm64, not arm64e
      size_t off = be32(p + at + 8), len = be32(p + at + 12);
      if (off > n || len > n - off) return m;
      p += off;
      n = len;
      found = true;
    }
    if (!found || n < 32) return m;
  }
  if (le32(p) != 0xfeedfacf || le32(p + 4) != kArm64) return m;
  uint32_t ncmds = le32(p + 16);
  size_t at = 32;
  auto take_trie = [&](uint32_t off, uint32_t len) {
    if (off > n || len > n - off) return false;
    m.trie = p + off;
    m.trie_len = len;
    return true;
  };
  for (uint32_t i = 0; i < ncmds; i++) {
    if (at + 8 > n) return m;
    uint32_t cmd = le32(p + at), size = le32(p + at + 4);
    if (size < 8 || size > n - at) return m;
    switch (cmd & 0x7fffffff) {
      case 0x0c: case 0x18: case 0x1f: case 0x20: case 0x23: {  // load, weak, re-export, lazy, upward
        if (size < 24) return m;
        uint32_t off = le32(p + at + 8);
        if (off >= size) return m;
        const char *s = reinterpret_cast<const char *>(p + at + off);
        size_t len = strnlen(s, size - off);
        if (len == size - off) return m;
        m.deps.emplace_back(s, len);
        break;
      }
      case 0x27: return m;  // LC_DYLD_ENVIRONMENT has no place in this chain
      case 0x22:            // LC_DYLD_INFO
        if (size < 48 || !take_trie(le32(p + at + 40), le32(p + at + 44))) return m;
        break;
      case 0x33:  // LC_DYLD_EXPORTS_TRIE
        if (size < 16 || !take_trie(le32(p + at + 8), le32(p + at + 12))) return m;
        break;
    }
    at += size;
  }
  m.slice = p;
  m.slice_len = n;
  m.ok = true;
  return m;
}

static inline bool uleb(const uint8_t *t, size_t n, size_t &at, uint64_t &v) {
  v = 0;
  for (int shift = 0; shift < 63; shift += 7) {
    if (at >= n) return false;
    uint8_t b = t[at++];
    v |= uint64_t(b & 0x7f) << shift;
    if (!(b & 0x80)) return true;
  }
  return false;
}

static inline bool macho_exports(const MachO &m, const char *c_name) {
  std::string name = std::string("_") + c_name;
  size_t node = 0, used = 0;
  for (size_t hops = 0; hops <= name.size() + 1; hops++) {
    size_t at = node;
    uint64_t term;
    if (!uleb(m.trie, m.trie_len, at, term) || term > m.trie_len - at) return false;
    if (used == name.size()) return term != 0;
    at += size_t(term);
    if (at >= m.trie_len) return false;
    uint8_t children = m.trie[at++];
    bool moved = false;
    for (uint8_t c = 0; c < children; c++) {
      const char *edge = reinterpret_cast<const char *>(m.trie + at);
      size_t len = strnlen(edge, m.trie_len - at);
      if (len == m.trie_len - at) return false;
      at += len + 1;
      uint64_t next;
      if (!uleb(m.trie, m.trie_len, at, next)) return false;
      if (!moved && len && name.compare(used, len, edge, len) == 0) {
        if (next >= m.trie_len) return false;
        node = size_t(next);
        used += len;
        moved = true;
        break;
      }
    }
    if (!moved) return false;
  }
  return false;
}

// ---------------------------------------------------------------- places

// Every place comes from the system or is fixed here. Nothing is taken from HOME or the command line.
struct Places {
  std::string app, dir, codesign;
};
static inline Places places() {
  Places p;
#ifdef PROBE_TEST
  const char *r = getenv("PROBE_TEST_ROOT");
  std::string root = r ? r : "/nonexistent";
  p.app = root + "/Applications/Steam.app";
  p.dir = root + "/home/Library/Application Support/Steam/Steam.AppBundle/Steam/Contents/MacOS";
  p.codesign = root + "/codesign";
#else
  p.app = "/Applications/Steam.app";
  struct passwd *pw = getpwuid(getuid());
  std::string home = pw && pw->pw_dir ? pw->pw_dir : "/nonexistent";
  p.dir = home + "/Library/Application Support/Steam/Steam.AppBundle/Steam/Contents/MacOS";
  p.codesign = "/usr/bin/codesign";
#endif
  return p;
}
static inline std::string static_object(const std::string &path) {
#ifdef PROBE_TEST
  return path + ".macho";  // on Linux the loadable fake is an ELF file, so the Mach-O copy sits beside it
#else
  return path;
#endif
}

enum Object { O_CLIENT, O_TIER0, O_VSTDLIB, O_AUDIO, O_CRASH, O_BPUTIL, O_BREAKPAD, O_COUNT };
#define BREAKPAD_A "Frameworks/Breakpad.framework/Versions/A/"
struct ObjectSpec {
  const char *label, *file, *identifier;
};
// The identifiers are the ones in Valve's own signatures. breakpadUtilities has its own.
static const ObjectSpec kObjects[O_COUNT] = {
    {"steamclient", "steamclient.dylib", "com.valvesoftware.steam"},
    {"libtier0_s", "libtier0_s.dylib", "com.valvesoftware.steam"},
    {"libvstdlib_s", "libvstdlib_s.dylib", "com.valvesoftware.steam"},
    {"libaudio", "libaudio.dylib", "com.valvesoftware.steam"},
    {"crashhandler", "crashhandler.dylib", "com.valvesoftware.steam"},
    {"breakpadUtilities", BREAKPAD_A "Resources/breakpadUtilities.dylib", "breakpadUtilities"},
    {"Breakpad", BREAKPAD_A "Breakpad", "com.googlecode.google-breakpad"},
};

enum { SYM_REQUIRED = 5, SYM_COUNT = 7 };
static const char *const kSymbols[SYM_COUNT] = {
    "CreateInterface", "Steam_BGetCallback", "Steam_FreeLastCallback", "Steam_GetAPICallResult",
    "Steam_ReleaseThreadLocalMemory", "Steam_IsKnownInterface", "Steam_NotifyMissingInterface"};
static const char *const kFactories[3] = {"SteamClient017", "SteamClient023", "SteamClient024"};

// ---------------------------------------------------------------- codesign

struct RunResult {
  int exit = -1;  // -1: did not run, was killed or crashed
  bool truncated = false;
  std::string out;
};

static inline RunResult run_capture(const std::vector<std::string> &args, int timeout_ms) {
  RunResult r;
  int fds[2];
  if (pipe(fds)) return r;
  fcntl(fds[0], F_SETFD, FD_CLOEXEC);
  fcntl(fds[1], F_SETFD, FD_CLOEXEC);
  posix_spawn_file_actions_t fa;
  posix_spawn_file_actions_init(&fa);
  posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0);
  posix_spawn_file_actions_adddup2(&fa, fds[1], 1);
  posix_spawn_file_actions_adddup2(&fa, fds[1], 2);
  std::vector<char *> argv;
  for (const std::string &a : args) argv.push_back(const_cast<char *>(a.c_str()));
  argv.push_back(nullptr);
  char lang[] = "LC_ALL=C", path[] = "PATH=/usr/bin:/bin";
  char *env[] = {lang, path, nullptr};
  pid_t pid = -1;
  int err = posix_spawn(&pid, argv[0], &fa, nullptr, argv.data(), env);
  posix_spawn_file_actions_destroy(&fa);
  close(fds[1]);
  if (err) {
    close(fds[0]);
    return r;
  }
  int64_t end = now_ms() + timeout_ms;
  bool eof = false;
  while (!eof && now_ms() < end) {
    pollfd p = {fds[0], POLLIN, 0};
    if (poll(&p, 1, 50) <= 0) continue;
    char buf[4096];
    ssize_t n = read(fds[0], buf, sizeof buf);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) eof = true;
    else if (r.out.size() + size_t(n) <= 65536) r.out.append(buf, size_t(n));
    else r.truncated = true;
  }
  close(fds[0]);
  int st = 0;
  pid_t w;
  while (!(w = waitpid(pid, &st, WNOHANG)) && now_ms() < end) nap_ms(2);
  if (w != pid) {
    kill(pid, SIGKILL);
    while (waitpid(pid, &st, 0) < 0 && errno == EINTR) {}
    return r;
  }
  if (WIFEXITED(st)) r.exit = WEXITSTATUS(st);
  return r;
}

static inline std::string requirement(const char *identifier) {
  return std::string("-R=anchor apple generic and identifier \"") + identifier +
         "\" and certificate leaf[subject.OU] = \"" GW2_TEAM "\"";
}

enum Slice { SLICE_ARM64, SLICE_ALL };
static inline RunResult codesign_verify(const Places &p, const std::string &path, const char *identifier, Slice slice,
                                        bool code_only) {
  std::vector<std::string> a = {p.codesign, "--verify", "--strict", "--verbose=4"};
  if (code_only) a.push_back("--ignore-resources");
  if (slice == SLICE_ARM64) {
    a.push_back("--architecture");
    a.push_back("arm64");
  } else {
    a.push_back("--all-architectures");
  }
  a.push_back(requirement(identifier));
  a.push_back(path);
  return run_capture(a, 10000);
}

// Reads codesign's own report of the framework failure. Any line I do not know makes the exception
// ineligible, so a changed codesign format closes the door and does not open it.
struct SealReport {
  int header = 0, other = 0, unknown = 0;
  bool sealed_failure = false;
  bool only_header() const { return sealed_failure && header > 0 && !other && !unknown; }
};
static inline std::string canonical(const std::string &path) {
  char *r = realpath(path.c_str(), nullptr);
  std::string s = r ? r : "";
  free(r);
  return s;
}
static inline SealReport read_seal_report(const RunResult &r, const std::string &header) {
  SealReport s;
  if (r.truncated) s.unknown++;
  size_t at = 0;
  while (at < r.out.size()) {
    size_t nl = r.out.find('\n', at);
    if (nl == std::string::npos) nl = r.out.size();
    std::string line = r.out.substr(at, nl - at);
    at = nl + 1;
    if (line.empty() || starts_with(line, "--prepared:") || starts_with(line, "--validated:") ||
        line == "In architecture: arm64")
      continue;
    if (starts_with(line, "file modified: ")) {
      if (canonical(line.substr(15)) == header) s.header++;
      else s.other++;
    } else if (starts_with(line, "file added: ") || starts_with(line, "file missing: ")) {
      s.other++;
    } else if (ends_with(line, ": a sealed resource is missing or invalid")) {
      s.sealed_failure = true;
    } else {
      s.unknown++;
    }
  }
  return s;
}

// ---------------------------------------------------------------- trust

struct ObjectResult {
  uint8_t present, closure, arm64_strict, all_architectures;
};
struct TrustResult {
  uint8_t app_canonical, app_strict_all;
  uint8_t dir_canonical, owner_ok, group_writable;
  ObjectResult object[O_COUNT];
  uint8_t strict_failures;
  uint8_t bp_only_header, bp_raw_is_shipped, bp_lf_is_sealed, bp_code_identity, bp_eligible, bp_used;
  uint8_t bp_header_lines, bp_other_lines, bp_unknown_lines;
  uint8_t static_export[SYM_COUNT], static_version[3];
};

struct FileMark {
  std::string path;
  struct stat st;
};
static inline bool same_file(const struct stat &a, const struct stat &b) {
#ifdef __APPLE__
  const timespec am = a.st_mtimespec, bm = b.st_mtimespec, ac = a.st_ctimespec, bc = b.st_ctimespec;
#else
  const timespec am = a.st_mtim, bm = b.st_mtim, ac = a.st_ctim, bc = b.st_ctim;
#endif
  return a.st_dev == b.st_dev && a.st_ino == b.st_ino && a.st_size == b.st_size && a.st_mode == b.st_mode &&
         a.st_uid == b.st_uid && am.tv_sec == bm.tv_sec && am.tv_nsec == bm.tv_nsec && ac.tv_sec == bc.tv_sec &&
         ac.tv_nsec == bc.tv_nsec;
}
struct TrustOptions {
  bool all_arch_diagnostic = false;  // recorded only, never a pass or a fail
  bool allow_breakpad_crlf = false;
};

struct Trust {
  Places at = places();
  TrustResult r;
  std::vector<FileMark> marks;
  Trust() { memset(&r, 0, sizeof r); }

  std::string path(int object) const { return at.dir + "/" + kObjects[object].file; }

  // True while every checked file is still the one I checked.
  bool unchanged() const {
    if (marks.empty()) return false;
    for (const FileMark &m : marks) {
      struct stat st;
      if (lstat(m.path.c_str(), &st) || !same_file(m.st, st)) return false;
    }
    return true;
  }

  Verdict evaluate(const TrustOptions &opt) {
    Verdict first = kPass;
    auto fail = [&](ExitCode c, Reason why) {
      if (first.ok()) first = {c, why};
    };

    r.app_canonical = tri(canonical(at.app) == at.app);
    if (r.app_canonical == T_YES) {
      r.app_strict_all = tri(codesign_verify(at, at.app, "com.valvesoftware.steam", SLICE_ALL, false).exit == 0);
      if (r.app_strict_all != T_YES) fail(EXIT_UNTRUSTED, R_app_signature);
    } else {
      fail(EXIT_UNTRUSTED, R_app_missing_or_not_canonical);
    }

    r.dir_canonical = tri(canonical(at.dir) == at.dir);
    if (r.dir_canonical != T_YES) {
      fail(EXIT_UNTRUSTED, R_library_dir_missing_or_not_canonical);
      return first;
    }
    check_owners();
    if (r.owner_ok != T_YES) fail(EXIT_UNTRUSTED, R_foreign_owner_or_world_writable);

    const std::string header = at.dir + "/" BREAKPAD_A "Headers/Breakpad.h";
    mark(header);
    mark(at.dir + "/" BREAKPAD_A "_CodeSignature/CodeResources");

    bool chain_ok = true;
    RunResult breakpad;
    for (int i = 0; i < O_COUNT; i++) {
      ObjectResult &o = r.object[i];
      std::string file = path(i);
      struct stat st;
      o.present = tri(!lstat(file.c_str(), &st) && S_ISREG(st.st_mode) && canonical(file) == file);
      if (o.present != T_YES) {
        chain_ok = false;
        fail(EXIT_UNTRUSTED, R_library_missing);
        continue;
      }
      mark(file);
      o.closure = tri(check_object(i));
      if (o.closure != T_YES) {
        chain_ok = false;
        fail(EXIT_UNTRUSTED, R_dependency_outside_chain);
      }
      RunResult cs = codesign_verify(at, file, kObjects[i].identifier, SLICE_ARM64, false);
      o.arm64_strict = tri(cs.exit == 0);
      if (o.arm64_strict != T_YES) r.strict_failures++;
      if (i == O_BREAKPAD) breakpad = cs;
      if (opt.all_arch_diagnostic)
        o.all_architectures = tri(codesign_verify(at, file, kObjects[i].identifier, SLICE_ALL, false).exit == 0);
    }

    if (r.object[O_BREAKPAD].arm64_strict == T_NO) {
      SealReport s = read_seal_report(breakpad, header);
      r.bp_only_header = tri(s.only_header());
      r.bp_header_lines = uint8_t(s.header > 255 ? 255 : s.header);
      r.bp_other_lines = uint8_t(s.other > 255 ? 255 : s.other);
      r.bp_unknown_lines = uint8_t(s.unknown > 255 ? 255 : s.unknown);
      std::vector<uint8_t> raw;
      bool have = read_file(header, raw, 1 << 20);
      std::vector<uint8_t> lf = crlf_to_lf(raw);
      r.bp_raw_is_shipped = tri(have && sha256_hex(raw.data(), raw.size()) == SHIPPED_SHA);
      r.bp_lf_is_sealed = tri(have && sha256_hex(lf.data(), lf.size()) == SEALED_SHA);
      r.bp_code_identity =
          tri(codesign_verify(at, path(O_BREAKPAD), kObjects[O_BREAKPAD].identifier, SLICE_ARM64, true).exit == 0);
      // First, everything else must have passed. first.ok() still holds the result of all other checks here.
      r.bp_eligible = tri(first.ok() && chain_ok && r.strict_failures == 1 && r.bp_only_header == T_YES &&
                          (r.bp_raw_is_shipped == T_YES || r.bp_lf_is_sealed == T_YES) && r.bp_code_identity == T_YES);
    }
    if (r.strict_failures) {
      if (r.bp_eligible != T_YES) fail(EXIT_UNTRUSTED, R_library_signature);
      else if (!opt.allow_breakpad_crlf) fail(EXIT_UNTRUSTED, R_breakpad_exception_not_allowed);
      else r.bp_used = T_YES;
    }

    for (int i = 0; i < SYM_REQUIRED; i++)
      if (r.static_export[i] != T_YES) fail(EXIT_EXPORT, R_static_export_missing);
    if (!unchanged()) fail(EXIT_UNTRUSTED, R_changed_during_check);
    return first;
  }

 private:
  void mark(const std::string &path) {
    FileMark m;
    m.path = path;
    if (lstat(path.c_str(), &m.st)) memset(&m.st, 0, sizeof m.st);
    marks.push_back(m);
  }

  // From the Steam folder down to each file: owned by me, not writable by everyone.
  void check_owners() {
    bool ok = true, group = false;
    auto one = [&](const std::string &path) {
      struct stat st;
      if (lstat(path.c_str(), &st)) return;  // a missing file is reported by its own check
      if (st.st_uid != getuid()) ok = false;
      if (S_ISLNK(st.st_mode)) return;  // refused by the canonical path checks; its mode means nothing
      if (st.st_mode & S_IWOTH) ok = false;
      if (st.st_mode & S_IWGRP) group = true;
    };
    std::string root = at.dir.substr(0, at.dir.find("/Steam.AppBundle"));
    std::vector<std::string> leaves = {at.dir + "/" BREAKPAD_A "Headers/Breakpad.h"};
    for (int i = 0; i < O_COUNT; i++) leaves.push_back(path(i));
    for (std::string p : leaves)
      while (p.size() >= root.size()) {
        one(p);
        if (p.size() == root.size()) break;
        p.resize(p.rfind('/'));
      }
    r.owner_ok = tri(ok);
    r.group_writable = tri(group);
  }

  bool check_object(int index) {
    std::vector<uint8_t> bytes;
    if (!read_file(static_object(path(index)), bytes, size_t(512) << 20)) return false;
    MachO m = parse_macho(bytes);
    if (!m.ok) return false;
    if (index == O_CLIENT) {
      for (int i = 0; i < SYM_COUNT; i++) r.static_export[i] = tri(macho_exports(m, kSymbols[i]));
      for (int i = 0; i < 3; i++)
        r.static_version[i] = tri(memmem(m.slice, m.slice_len, kFactories[i], strlen(kFactories[i]) + 1) != nullptr);
    }
    std::string file = path(index), folder = file.substr(0, file.rfind('/') + 1);
    for (const std::string &d : m.deps) {
      if (d.find("/../") != std::string::npos) return false;
      if (starts_with(d, "/usr/lib/") || starts_with(d, "/System/Library/")) continue;
      if (!starts_with(d, "@loader_path/")) return false;
      std::string target = folder + d.substr(13);
      bool known = false;
      for (int i = 0; i < O_COUNT; i++) known = known || target == path(i);
      if (!known) return false;
    }
    return true;
  }
};

static inline void print_trust(FILE *f, const TrustResult &t) {
  auto line = [&](const char *k, uint8_t v) { fprintf(f, "%s=%s\n", k, tri_word(v)); };
  line("app.canonical", t.app_canonical);
  line("app.strict_all_architectures", t.app_strict_all);
  line("libraries.canonical", t.dir_canonical);
  line("libraries.owner_ok", t.owner_ok);
  line("libraries.group_writable", t.group_writable);
  for (int i = 0; i < O_COUNT; i++) {
    const ObjectResult &o = t.object[i];
    if (o.present == NOT_CHECKED) continue;
    fprintf(f, "%s: present=%s dependencies_in_chain=%s arm64_strict=%s all_architectures=%s\n", kObjects[i].label,
            tri_word(o.present), tri_word(o.closure), tri_word(o.arm64_strict), tri_word(o.all_architectures));
  }
  fprintf(f, "strict_failures=%u\n", t.strict_failures);
  if (t.object[O_BREAKPAD].arm64_strict == T_NO) {
    fprintf(f, "breakpad.strict_failure=%s\n",
            t.bp_only_header == T_YES ? "file modified: Versions/A/Headers/Breakpad.h" : "other");
    fprintf(f, "breakpad.report_lines=header:%u,other:%u,unknown:%u\n", t.bp_header_lines, t.bp_other_lines,
            t.bp_unknown_lines);
    line("breakpad.header_only_failure", t.bp_only_header);
    line("breakpad.header_is_shipped_file", t.bp_raw_is_shipped);
    line("breakpad.header_lf_matches_seal", t.bp_lf_is_sealed);
    line("breakpad.arm64_code_identity", t.bp_code_identity);
  }
  fprintf(f, "breakpad_exception_eligible=%s\n", t.bp_eligible == T_YES ? "true" : "false");
  fprintf(f, "breakpad_exception_used=%s\n", t.bp_used == T_YES ? "true" : "false");
  for (int i = 0; i < SYM_COUNT; i++)
    fprintf(f, "static_export.%s=%s%s\n", kSymbols[i], tri_word(t.static_export[i]), i < SYM_REQUIRED ? "" : " (optional)");
  for (int i = 0; i < 3; i++) fprintf(f, "static_string.%s=%s\n", kFactories[i], tri_word(t.static_version[i]));
}

// ---------------------------------------------------------------- the running Steam

#ifdef __APPLE__
struct ProcInfo {
  pid_t pid, parent;
  std::string path;
};
static inline std::vector<ProcInfo> my_processes() {
  std::vector<ProcInfo> out;
  std::vector<pid_t> pids(8192);
  int bytes = proc_listpids(PROC_UID_ONLY, getuid(), pids.data(), int(pids.size() * sizeof(pid_t)));
  for (int i = 0; i < bytes / int(sizeof(pid_t)); i++) {
    char path[PROC_PIDPATHINFO_MAXSIZE];
    if (pids[i] <= 0 || proc_pidpath(pids[i], path, sizeof path) <= 0) continue;
    struct proc_bsdinfo info;
    pid_t parent = proc_pidinfo(pids[i], PROC_PIDTBSDINFO, 0, &info, sizeof info) == int(sizeof info) ? pid_t(info.pbi_ppid) : 0;
    out.push_back({pids[i], parent, path});
  }
  return out;
}
static inline bool process_is_valves(pid_t pid) {
  bool ok = false;
  CFNumberRef number = CFNumberCreate(nullptr, kCFNumberIntType, &pid);
  const void *k[] = {kSecGuestAttributePid}, *v[] = {number};
  CFDictionaryRef attrs =
      CFDictionaryCreate(nullptr, k, v, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
  SecCodeRef code = nullptr;
  SecRequirementRef req = nullptr;
  if (SecCodeCopyGuestWithAttributes(nullptr, attrs, kSecCSDefaultFlags, &code) == errSecSuccess &&
      SecRequirementCreateWithString(CFSTR("anchor apple generic and identifier \"com.valvesoftware.steam\" and "
                                           "certificate leaf[subject.OU] = \"" GW2_TEAM "\""),
                                     kSecCSDefaultFlags, &req) == errSecSuccess)
    ok = SecCodeCheckValidity(code, kSecCSDefaultFlags, req) == errSecSuccess;
  if (req) CFRelease(req);
  if (code) CFRelease(code);
  CFRelease(attrs);
  CFRelease(number);
  return ok;
}
#endif

// Looks only. This never starts Steam.
static inline Verdict check_steam_running(const Places &at) {
#ifdef __APPLE__
  bool found = false;
  for (const ProcInfo &p : my_processes()) {
    if (p.path != at.app + "/Contents/MacOS/steam_osx" && p.path != at.dir + "/steam_osx") continue;
    found = true;
    if (process_is_valves(p.pid)) return kPass;
  }
  return found ? Verdict{EXIT_UNTRUSTED, R_steam_process_untrusted} : Verdict{EXIT_NO_CLIENT, R_steam_not_running};
#else
  (void)at;
#ifdef PROBE_TEST
  std::vector<uint8_t> s;
  std::string root = getenv("PROBE_TEST_ROOT") ? getenv("PROBE_TEST_ROOT") : "";
  if (read_file(root + "/steam_process", s, 64)) {
    std::string word(s.begin(), s.end());
    if (word == "running") return kPass;
    if (word == "untrusted") return {EXIT_UNTRUSTED, R_steam_process_untrusted};
  }
#endif
  return {EXIT_NO_CLIENT, R_steam_not_running};
#endif
}

// ---------------------------------------------------------------- the native client

#pragma pack(push, 4)
struct CallbackMsg {
  int32_t user, id;
  uint8_t *data;
  int32_t size;
};
#pragma pack(pop)
static_assert(sizeof(CallbackMsg) == 20 && offsetof(CallbackMsg, data) == 8 && offsetof(CallbackMsg, size) == 16,
              "macOS packs callback messages to 4 bytes");

typedef void *(*FnCreateInterface)(const char *, int *);
typedef bool (*FnGetCallback)(int32_t, CallbackMsg *, int32_t *);  // three arguments
typedef bool (*FnFreeCallback)(int32_t);
typedef void (*FnReleaseTls)(int);

template <class R, class... A>
static inline R vcall(void *object, int slot, A... a) {
  void **table = *static_cast<void ***>(object);
  return reinterpret_cast<R (*)(void *, A...)>(table[slot])(object, a...);
}

enum ClientSlot { CL_CREATE_PIPE = 0, CL_RELEASE_PIPE = 1, CL_CONNECT = 2, CL_RELEASE_USER = 4, CL_USER = 5, CL_UTILS = 9, CL_GENERIC = 12, CL_APPS = 15 };
enum UtilsSlot { UT_APP_ID = 9, UT_RUN_FRAME = 14, UT_OVERLAY = 17 };
enum UserSlot { US_HANDLE = 0, US_LOGGED_ON = 1 };
enum AppsSlot { AP_SUBSCRIBED = 6 };

struct SessionResult {
  uint8_t loaded, symbol[SYM_COUNT], images_ok, factory[3];
  uint8_t pipe, user, handles_distinct;
  uint8_t user023, user023_generic, user023_handle_match, utils010, utils010_generic, apps009;
  uint8_t app_id_match, logged_on, subscribed, overlay_enabled;
  uint8_t user_released, pipe_released;
};

// Everything here runs on one thread, the owner thread, from open() to close().
struct SteamSession {
  SessionResult r;
  void *lib = nullptr, *client = nullptr, *user_if = nullptr, *utils = nullptr, *apps = nullptr;
  FnCreateInterface create = nullptr;
  FnGetCallback get_callback = nullptr;
  FnFreeCallback free_callback = nullptr;
  FnReleaseTls release_tls = nullptr;
  int32_t pipe = 0, user = 0;
  SteamSession() { memset(&r, 0, sizeof r); }

  // This process only.
  static void set_app_context() {
    setenv("SteamAppId", GW2_APP_ID_TEXT, 1);
    setenv("SteamGameId", GW2_APP_ID_TEXT, 1);
  }

  Verdict open(const Trust &trust) {
    if (!trust.unchanged()) return {EXIT_UNTRUSTED, R_changed_during_check};
    const std::string path = trust.path(O_CLIENT);
#ifdef __APPLE__
    uint32_t before = _dyld_image_count();
    std::vector<std::string> known;
    for (uint32_t i = 0; i < before; i++)
      if (const char *n = _dyld_get_image_name(i)) known.push_back(n);
#endif
    lib = dlopen(path.c_str(), RTLD_NOW | RTLD_LOCAL);
    r.loaded = tri(lib != nullptr);
    if (!lib) return {EXIT_EXPORT, R_dlopen_failed};

    bool images = trust.unchanged();
#ifdef __APPLE__
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
      const char *n = _dyld_get_image_name(i);
      if (!n || starts_with(n, "/usr/lib/") || starts_with(n, "/System/")) continue;
      bool ok = false;
      for (const std::string &k : known) ok = ok || k == n;
      std::string real = ok ? "" : canonical(n);
      for (int o = 0; !ok && o < O_COUNT; o++) ok = trust.r.object[o].present == T_YES && real == trust.path(o);
      images = images && ok;
    }
#endif
    void *fn[SYM_COUNT];
    bool all = true;
    for (int i = 0; i < SYM_COUNT; i++) {
      fn[i] = dlsym(lib, kSymbols[i]);
      r.symbol[i] = tri(fn[i] != nullptr);
      if (i < SYM_REQUIRED) all = all && fn[i];
      Dl_info info;
      if (fn[i] && (!dladdr(fn[i], &info) || !info.dli_fname || canonical(info.dli_fname) != path)) images = false;
    }
    r.images_ok = tri(images);
    if (!images) return {EXIT_UNTRUSTED, R_unexpected_image};
    if (!all) return {EXIT_EXPORT, R_dlsym_missing};
    create = reinterpret_cast<FnCreateInterface>(fn[0]);
    get_callback = reinterpret_cast<FnGetCallback>(fn[1]);
    free_callback = reinterpret_cast<FnFreeCallback>(fn[2]);
    release_tls = reinterpret_cast<FnReleaseTls>(fn[4]);

    // 017 and 024 are only looked at. No method is ever called on them.
    r.factory[0] = tri(create(kFactories[0], nullptr) != nullptr);
    void *exact = create(kFactories[1], nullptr);
    r.factory[1] = tri(exact != nullptr);
    r.factory[2] = tri(create(kFactories[2], nullptr) != nullptr);
    if (!exact) return {EXIT_FACTORY, R_client023_missing};
    client = exact;
    return kPass;
  }

  Verdict connect() {
    pipe = vcall<int32_t>(client, CL_CREATE_PIPE);
    r.pipe = tri(pipe != 0);
    if (!pipe) return {EXIT_NO_CLIENT, R_pipe_failed};
    user = vcall<int32_t>(client, CL_CONNECT, pipe);
    r.user = tri(user != 0);
    if (!user) return {EXIT_NO_CLIENT, R_user_failed};

    // Slot 5 takes user, then pipe. I do not try the other order: the wrong one is a wrong call into
    // Steam. GetHSteamUser on the result proves the order, but only when the two values differ.
    r.handles_distinct = tri(pipe != user);
    user_if = vcall<void *>(client, CL_USER, user, pipe, "SteamUser023");
    r.user023 = tri(user_if != nullptr);
    utils = vcall<void *>(client, CL_UTILS, pipe, "SteamUtils010");
    r.utils010 = tri(utils != nullptr);
    apps = vcall<void *>(client, CL_APPS, user, pipe, "STEAMAPPS_INTERFACE_VERSION009");
    r.apps009 = tri(apps != nullptr);
    r.user023_generic = tri(vcall<void *>(client, CL_GENERIC, user, pipe, "SteamUser023") != nullptr);
    r.utils010_generic = tri(vcall<void *>(client, CL_GENERIC, int32_t(0), pipe, "SteamUtils010") != nullptr);
    if (!user_if || !utils || !apps || r.user023_generic != T_YES || r.utils010_generic != T_YES)
      return {EXIT_INTERFACE, R_interface_missing};
    r.user023_handle_match = tri(vcall<int32_t>(user_if, US_HANDLE) == user);
    if (r.user023_handle_match != T_YES) return {EXIT_INTERFACE, R_user_handle_order};

    r.app_id_match = tri(vcall<uint32_t>(utils, UT_APP_ID) == kAppId);
    if (r.app_id_match != T_YES) return {EXIT_WRONG_APP, R_app_id};
    r.logged_on = tri(vcall<bool>(user_if, US_LOGGED_ON));
    if (r.logged_on != T_YES) return {EXIT_LOGIN, R_not_logged_on};
    r.subscribed = tri(vcall<bool>(apps, AP_SUBSCRIBED, kAppId));
    if (r.subscribed != T_YES) return {EXIT_NO_LICENCE, R_not_subscribed};
    r.overlay_enabled = tri(overlay_enabled());
    return kPass;
  }

  bool overlay_enabled() { return vcall<bool>(utils, UT_OVERLAY); }

  // One frame, then at most 64 callbacks. The handler gets a leased message and returns false to stop.
  // Each fetched message is freed exactly once, before the next fetch, whatever the handler says.
  template <class F>
  int pump(int64_t deadline, F handler) {
    vcall<void>(utils, UT_RUN_FRAME);
    int n = 0;
    while (n < 64 && now_ms() < deadline) {
      CallbackMsg m;
      memset(&m, 0, sizeof m);
      int32_t aux = 0;
      if (!get_callback(pipe, &m, &aux)) break;
      n++;
      bool more = handler(m);
      free_callback(pipe);
      if (!more) break;
    }
    return n;
  }

  // Thread memory, then user, then pipe. The library stays loaded until the process ends.
  bool close() {
    bool ok = true;
    if (release_tls && client) release_tls(0);
    if (user) {
      vcall<void>(client, CL_RELEASE_USER, pipe, user);
      r.user_released = T_YES;
      user = 0;
    }
    if (pipe) {
      ok = vcall<bool>(client, CL_RELEASE_PIPE, pipe);
      r.pipe_released = tri(ok);
      pipe = 0;
    }
    return ok;
  }
};

static inline void print_session(FILE *f, const SessionResult &s) {
  auto line = [&](const char *k, uint8_t v) { fprintf(f, "%s=%s\n", k, tri_word(v)); };
  line("client.loaded", s.loaded);
  if (s.loaded == NOT_CHECKED) return;
  for (int i = 0; i < SYM_COUNT; i++)
    fprintf(f, "symbol.%s=%s%s\n", kSymbols[i], tri_word(s.symbol[i]), i < SYM_REQUIRED ? "" : " (optional)");
  line("client.images_as_checked", s.images_ok);
  for (int i = 0; i < 3; i++) fprintf(f, "factory.%s=%s\n", kFactories[i], tri_word(s.factory[i]));
  line("session.pipe", s.pipe);
  line("session.user", s.user);
  line("session.pipe_and_user_values_differ", s.handles_distinct);
  line("interface.SteamUser023", s.user023);
  line("interface.SteamUser023_generic", s.user023_generic);
  line("interface.SteamUser023_reports_same_user", s.user023_handle_match);
  fprintf(f, "interface.slot5_order_proven=%s\n",
          s.user023_handle_match == T_YES && s.handles_distinct == T_YES ? "yes" : s.user023_handle_match == T_YES ? "ambiguous" : "no");
  line("interface.SteamUtils010", s.utils010);
  line("interface.SteamUtils010_generic", s.utils010_generic);
  line("interface.SteamApps009", s.apps009);
  line("app_id_is_1284210", s.app_id_match);
  line("logged_on", s.logged_on);
  line("subscribed", s.subscribed);
  line("overlay_enabled_hint", s.overlay_enabled);
  line("cleanup.user_released", s.user_released);
  line("cleanup.pipe_released", s.pipe_released);
}

}  // namespace gw2
