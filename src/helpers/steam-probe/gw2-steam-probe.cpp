// gw2-steam-probe: asks the Steam app already running on this Mac whether it can serve Guild Wars 2.
// No Wine, no Valve headers or files. gw2om.sh runs --preflight before a Steam account plays.
//
//   gw2-steam-probe --inspect
//   gw2-steam-probe --preflight [--allow-breakpad-crlf-exception]
//   gw2-steam-probe --ticket-test [--hold 5] [--allow-breakpad-crlf-exception]
//
// --inspect loads nothing. --preflight asks for no ticket. --ticket-test asks for one and cancels it.
// build.sh builds it with -DGW2_PROBE_PREFLIGHT_ONLY=1, so the one in the app has no ticket code.
//
// The process you start is only a supervisor. It never loads Steam code. It starts itself again as a
// worker, gives it 30 seconds for everything, and prints the words and numbers the worker sends back.
#include "steam_common.h"
#include <pthread.h>
#include <sys/resource.h>

#ifndef GW2_PROBE_PREFLIGHT_ONLY
#define GW2_PROBE_PREFLIGHT_ONLY 0
#endif

using namespace gw2;

#if defined(PROBE_TEST) && defined(PROBE_FAST)
[[maybe_unused]] static const int kSupervisorMs = 3000, kTicketMs = 700, kHoldMs = 300, kCleanupMs = 300, kMinTicketMs = 100;
#else
[[maybe_unused]] static const int kSupervisorMs = 30000, kTicketMs = 15000, kHoldMs = 5000, kCleanupMs = 3000, kMinTicketMs = 1000;
#endif
static const int kStatusFd = 3;

enum Mode : uint8_t { M_NONE, M_INSPECT, M_PREFLIGHT, M_TICKET, M_COUNT };
static const char *const kModes[M_COUNT] = {"none", "inspect", "preflight", "ticket_test"};

#define STAGES(X) X(start) X(trust) X(steam_process) X(load) X(connect) X(ticket) X(hold) X(cleanup) X(done)
enum Stage : uint8_t {
#define X(n) S_##n,
  STAGES(X)
#undef X
  S_COUNT
};
static const char *const kStages[S_COUNT] = {
#define X(n) #n,
    STAGES(X)
#undef X
};

// The only thing that crosses from the worker: numbers of fixed size. No text, no pointers.
struct Status {
  uint32_t magic;
  uint16_t version, size;
  uint8_t mode, stage, exit_code, reason, final, cleanup_failed;
  TrustResult trust;
  SessionResult session;
  uint8_t steam_running;
  uint8_t ticket_requested, handle_nonzero, length_valid, buffer_wiped, cancel_invoked;
  uint8_t callback_163, callback_user_match, callback_handle_match, hold_completed;
  uint32_t ticket_bytes, other_callbacks;
  int32_t callback_size, callback_result;
  uint32_t trust_ms, callback_ms, ticket_limit_ms, total_ms;
};
static const uint32_t kMagic = 0x47573250;

// ---------------------------------------------------------------- worker

struct Worker {
  Status s;
  int64_t started = now_ms();
  bool allow = false, hold = false;
  Trust trust;
  SteamSession steam;

  void send() {
    s.trust = trust.r;
    s.session = steam.r;
    s.total_ms = uint32_t(now_ms() - started);
    const uint8_t *p = reinterpret_cast<const uint8_t *>(&s);
    size_t left = sizeof s;
    while (left) {
      ssize_t n = write(kStatusFd, p, left);
      if (n < 0 && errno == EINTR) continue;
      if (n <= 0) _exit(1);  // the supervisor is gone, so nobody bounds me any more
      p += n;
      left -= size_t(n);
    }
  }
  void stage(Stage st) {
    s.stage = st;
    send();
  }
  void set(Verdict v) {
    s.exit_code = v.code;
    s.reason = v.reason;
  }

#if !GW2_PROBE_PREFLIGHT_ONLY
  static void wipe(void *p, size_t n) {
#ifdef __APPLE__
    memset_s(p, n, 0, n);
#endif
    volatile uint8_t *b = static_cast<volatile uint8_t *>(p);
    while (n--) *b++ = 0;
  }

  Verdict ticket() {
    enum { SLOT_GET_TICKET = 13, SLOT_CANCEL = 17, CB_TICKET = 163, CB_DISCONNECTED = 103, CB_IPC_FAILURE = 117 };
    static uint8_t buffer[4096];
    const int64_t begin = now_ms();
    // The supervisor's 30 seconds include hold and cleanup, so a slow start shortens the wait.
    const int64_t latest = started + kSupervisorMs - kCleanupMs - (hold ? kHoldMs : 0);
    const int64_t deadline = begin + kTicketMs < latest ? begin + kTicketMs : latest;
    if (deadline - begin < kMinTicketMs) return {EXIT_EXPIRED, R_no_time_left_for_ticket};
    s.ticket_limit_ms = uint32_t(deadline - begin);
    s.ticket_requested = T_YES;
    stage(S_ticket);

    memset(buffer, 0, sizeof buffer);
    uint32_t length = 0;
    uint32_t handle = vcall<uint32_t>(steam.user_if, SLOT_GET_TICKET, static_cast<void *>(buffer), int(sizeof buffer),
                                      &length, static_cast<const void *>(nullptr));
    wipe(buffer, sizeof buffer);
    s.buffer_wiped = T_YES;
    s.handle_nonzero = tri(handle != 0);
    s.length_valid = tri(length >= 1 && length <= sizeof buffer);
    s.ticket_bytes = length;

    Verdict v = {EXIT_EXPIRED, R_ticket_deadline};
    bool done = false;
    if (!handle || s.length_valid != T_YES) {
      v = {EXIT_BAD_REQUEST, R_ticket_result_invalid};
      done = true;
    }
    auto finish = [&](Verdict with) {
      v = with;
      done = true;
      return false;
    };
    while (!done && now_ms() < deadline) {
      int n = steam.pump(deadline, [&](const CallbackMsg &m) {
        if (m.id == CB_DISCONNECTED || m.id == CB_IPC_FAILURE) return finish({EXIT_REJECTED, R_disconnected});
        if (m.id != CB_TICKET) {
          s.other_callbacks++;
          return true;
        }
        s.callback_163 = T_YES;
        s.callback_size = m.size;
        s.callback_ms = uint32_t(now_ms() - begin);
        s.callback_user_match = tri(m.user == steam.user);
        if (!m.data || m.size != 8) return finish({EXIT_REJECTED, R_callback_malformed});
        uint32_t of;
        int32_t result;
        memcpy(&of, m.data, 4);
        memcpy(&result, m.data + 4, 4);
        s.callback_result = result;
        s.callback_handle_match = tri(of == handle);
        if (m.user != steam.user) return finish({EXIT_REJECTED, R_callback_user_mismatch});
        if (of != handle) return finish({EXIT_REJECTED, R_callback_handle_mismatch});
        if (result != 1) return finish({EXIT_REJECTED, R_callback_not_ok});
        if (now_ms() >= deadline) return finish({EXIT_EXPIRED, R_ticket_deadline});
        return finish(kPass);
      });
      if (!n) nap_ms(10);
    }

    if (v.ok() && hold) {
      stage(S_hold);
      const int64_t end = now_ms() + kHoldMs;
      bool lost = false;
      while (now_ms() < end && !lost) {
        int n = steam.pump(end, [&](const CallbackMsg &m) {
          s.other_callbacks++;
          lost = lost || m.id == CB_DISCONNECTED || m.id == CB_IPC_FAILURE;
          return true;
        });
        if (!n) nap_ms(10);
      }
      s.hold_completed = tri(!lost);
      if (lost) v = {EXIT_REJECTED, R_disconnected};
    }
    if (handle) {
      vcall<void>(steam.user_if, SLOT_CANCEL, handle);  // returns nothing: I can only report that I called it
      s.cancel_invoked = T_YES;
      handle = 0;
    }
    return v;
  }
#endif

  // The one thread that touches Steam code, from dlopen to the last release.
  void live() {
    stage(S_load);
    Verdict v = steam.open(trust);
    if (v.ok()) {
      stage(S_connect);
      v = steam.connect();
    }
    if (v.ok()) v = check_steam_running(trust.at);  // still the same trusted app after connecting
#if !GW2_PROBE_PREFLIGHT_ONLY
    if (v.ok() && s.mode == M_TICKET) v = ticket();
#endif
    set(v);
    stage(S_cleanup);
    if (!steam.close()) {
      s.cleanup_failed = 1;
      if (v.ok()) set({EXIT_CLEANUP, R_pipe_release_failed});
    }
  }

  int run(Mode mode) {
    memset(&s, 0, sizeof s);
    s.magic = kMagic;
    s.version = 1;
    s.size = sizeof s;
    s.mode = mode;
    set({EXIT_WATCHDOG, R_worker_abnormal});  // what stands if I never get to say anything else
    stage(S_trust);

    TrustOptions opt;
    opt.all_arch_diagnostic = mode == M_INSPECT;
    opt.allow_breakpad_crlf = allow;
    Verdict v = trust.evaluate(opt);
    s.trust_ms = uint32_t(now_ms() - started);
    if (v.ok() && mode != M_INSPECT) {
      stage(S_steam_process);
      v = check_steam_running(trust.at);
      s.steam_running = tri(v.ok());
      if (v.ok()) {
        SteamSession::set_app_context();
        pthread_attr_t attr;
        pthread_t owner;
        pthread_attr_init(&attr);
        pthread_attr_setstacksize(&attr, 8 << 20);
        auto body = [](void *self) -> void * {
          static_cast<Worker *>(self)->live();
          return nullptr;
        };
        if (pthread_create(&owner, &attr, body, this) || pthread_join(owner, nullptr)) set({EXIT_WATCHDOG, R_thread_failed});
      } else {
        set(v);
      }
    } else {
      set(v);
    }
    s.final = 1;
    stage(S_done);
    _exit(0);  // no exit handlers: Steam's could hang after the result is already sent
  }
};

static int worker_main(Mode mode, int argc, char **argv) {
  struct stat st;
  if (fstat(kStatusFd, &st) || !S_ISFIFO(st.st_mode)) return EXIT_USAGE;  // only the supervisor may start me
  fcntl(kStatusFd, F_SETFD, FD_CLOEXEC);
  signal(SIGPIPE, SIG_IGN);
  alarm(unsigned(kSupervisorMs / 1000 + 2));  // if the supervisor itself was killed
  if (chdir("/")) return EXIT_USAGE;
  static Worker w;
  for (int i = 2; i < argc; i++) {
    if (!strcmp(argv[i], "--allow")) w.allow = true;
    else if (!strcmp(argv[i], "--hold")) w.hold = true;
    else return EXIT_USAGE;
  }
  return w.run(mode);
}

// ---------------------------------------------------------------- supervisor

static volatile sig_atomic_t g_interrupted = 0;

static std::string self_path() {
#ifdef __APPLE__
  char buf[4096];
  uint32_t n = sizeof buf;
  return _NSGetExecutablePath(buf, &n) ? "" : canonical(buf);
#else
  return canonical("/proc/self/exe");
#endif
}

static std::vector<std::string> worker_environment() {
  std::vector<std::string> env = {"PATH=/usr/bin:/bin:/usr/sbin:/sbin", "LANG=en_US.UTF-8"};
  if (struct passwd *pw = getpwuid(getuid())) {
    env.push_back(std::string("HOME=") + pw->pw_dir);
    env.push_back(std::string("USER=") + pw->pw_name);
    env.push_back(std::string("LOGNAME=") + pw->pw_name);
  }
#ifdef __APPLE__
  char tmp[1024];
  size_t n = confstr(_CS_DARWIN_USER_TEMP_DIR, tmp, sizeof tmp);
  if (n && n <= sizeof tmp) env.push_back(std::string("TMPDIR=") + tmp);
#endif
#ifdef PROBE_TEST
  if (const char *r = getenv("PROBE_TEST_ROOT")) env.push_back(std::string("PROBE_TEST_ROOT=") + r);
#endif
  return env;
}

static pid_t start_worker(Mode mode, bool allow, bool hold, int write_fd) {
  std::string self = self_path();
  if (self.empty()) return -1;
  const char *name = mode == M_INSPECT ? "--worker-inspect" : "--worker-preflight";
#if !GW2_PROBE_PREFLIGHT_ONLY
  if (mode == M_TICKET) name = "--worker-ticket-test";
#endif
  std::vector<std::string> args = {self, name};
  if (allow) args.push_back("--allow");
  if (hold) args.push_back("--hold");
  std::vector<std::string> env = worker_environment();
  std::vector<char *> av, ev;
  for (std::string &a : args) av.push_back(&a[0]);
  for (std::string &e : env) ev.push_back(&e[0]);
  av.push_back(nullptr);
  ev.push_back(nullptr);

  posix_spawn_file_actions_t fa;
  posix_spawn_file_actions_init(&fa);
  posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0);
  posix_spawn_file_actions_addopen(&fa, 1, "/dev/null", O_WRONLY, 0);
  posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0);
  posix_spawn_file_actions_adddup2(&fa, write_fd, kStatusFd);
  posix_spawnattr_t attr;
  posix_spawnattr_init(&attr);
  sigset_t none, defaults;
  sigemptyset(&none);
  sigemptyset(&defaults);
  for (int sig : {SIGINT, SIGTERM, SIGHUP, SIGPIPE}) sigaddset(&defaults, sig);
  posix_spawnattr_setsigmask(&attr, &none);
  posix_spawnattr_setsigdefault(&attr, &defaults);
  posix_spawnattr_setpgroup(&attr, 0);  // its own group, so codesign goes down with it
  short flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF;
#ifdef __APPLE__
  flags |= POSIX_SPAWN_CLOEXEC_DEFAULT;
#endif
  posix_spawnattr_setflags(&attr, flags);
  pid_t pid = -1;
  if (posix_spawn(&pid, self.c_str(), &fa, &attr, av.data(), ev.data())) pid = -1;
  posix_spawnattr_destroy(&attr);
  posix_spawn_file_actions_destroy(&fa);
  return pid;
}

static bool status_is_sane(const Status &s, Mode mode) {
  return s.magic == kMagic && s.version == 1 && s.size == sizeof s && s.mode == mode && s.stage < S_COUNT &&
         s.reason < R_COUNT && strcmp(status_word(s.exit_code), "invalid") && s.final <= 1 && s.cleanup_failed <= 1;
}

static int supervise(Mode mode, bool allow, bool hold) {
  const int64_t begin = now_ms();
  int raw[2];
  if (pipe(raw)) return EXIT_WATCHDOG;
  int rfd = fcntl(raw[0], F_DUPFD_CLOEXEC, 10), wfd = fcntl(raw[1], F_DUPFD_CLOEXEC, 10);
  close(raw[0]);
  close(raw[1]);
  struct rlimit no_core = {0, 0};
  setrlimit(RLIMIT_CORE, &no_core);  // inherited by the worker
  struct sigaction sa;
  memset(&sa, 0, sizeof sa);
  sa.sa_handler = [](int) { g_interrupted = 1; };
  for (int sig : {SIGINT, SIGTERM, SIGHUP}) sigaction(sig, &sa, nullptr);

  pid_t pid = start_worker(mode, allow, hold, wfd);
  close(wfd);
  Status last, incoming;
  memset(&last, 0, sizeof last);
  size_t have = 0;
  bool any = false, sane = true, eof = false, reaped = false;
  int st = 0;
  Reason abnormal = R_none;
  if (pid < 0) abnormal = R_worker_abnormal;
  while (abnormal == R_none && !(eof && reaped)) {
    if (g_interrupted) abnormal = R_interrupted;
    else if (now_ms() - begin >= kSupervisorMs) abnormal = R_worker_timeout;
    if (abnormal != R_none) break;
    if (!eof) {
      pollfd p = {rfd, POLLIN, 0};
      if (poll(&p, 1, 20) > 0) {
        ssize_t n = read(rfd, reinterpret_cast<uint8_t *>(&incoming) + have, sizeof incoming - have);
        if (n > 0 && (have += size_t(n)) == sizeof incoming) {
          sane = sane && status_is_sane(incoming, mode);
          if (sane) last = incoming, any = true;
          have = 0;
        } else if (n == 0) {
          eof = true;
        }
      }
    } else {
      nap_ms(5);
    }
    if (!reaped) reaped = waitpid(pid, &st, WNOHANG) == pid;
  }
  if (pid > 0 && !reaped) {
    kill(-pid, SIGKILL);
    kill(pid, SIGKILL);
    for (int i = 0; i < 200 && waitpid(pid, &st, WNOHANG) != pid; i++) nap_ms(5);
  }
  close(rfd);
  if (abnormal == R_none) {
    if (!sane || have) abnormal = R_worker_status_invalid;
    else if (!any || !last.final || !WIFEXITED(st) || WEXITSTATUS(st)) abnormal = R_worker_abnormal;
  }

  int code = abnormal == R_none ? last.exit_code : int(EXIT_WATCHDOG);
  printf("mode=%s\n", kModes[mode]);
  printf("arch=%s\n",
#if defined(__aarch64__)
         "arm64"
#else
         "test_host"
#endif
  );
  if (any) {
    print_trust(stdout, last.trust);
    if (mode != M_INSPECT) {
      printf("steam_running_and_trusted=%s\n", tri_word(last.steam_running));
      print_session(stdout, last.session);
      printf("ticket_requested=%s\n", last.ticket_requested == T_YES ? "yes" : "no");
    }
    if (last.ticket_requested == T_YES) {
      printf("ticket.limit_ms=%u\n", last.ticket_limit_ms);
      printf("ticket.handle_nonzero=%s\n", tri_word(last.handle_nonzero));
      printf("ticket.length_valid=%s\n", tri_word(last.length_valid));
      printf("ticket.bytes=%u\n", last.ticket_bytes);
      printf("ticket.buffer_wiped=%s\n", tri_word(last.buffer_wiped));
      printf("callback.163_received=%s\n", tri_word(last.callback_163));
      if (last.callback_163 == T_YES)
        printf("callback.size=%d\ncallback.user_match=%s\ncallback.ticket_match=%s\ncallback.result=%d\ncallback.elapsed_ms=%u\n",
               last.callback_size, tri_word(last.callback_user_match), tri_word(last.callback_handle_match),
               last.callback_result, last.callback_ms);
      printf("callback.others=%u\n", last.other_callbacks);
      printf("hold_completed=%s\n", tri_word(last.hold_completed));
      printf("ticket.cancel_invoked=%s\n", tri_word(last.cancel_invoked));
    }
    printf("trust_ms=%u\n", last.trust_ms);
    printf("last_stage=%s\n", kStages[last.stage]);
  }
  bool dirty = last.cleanup_failed || (abnormal != R_none && last.stage >= S_load);
  printf("cleanup=%s\n", dirty ? "failed" : last.session.loaded == T_YES ? "ok" : "not_needed");
  printf("elapsed_ms=%d\n", int(now_ms() - begin));
  printf("reason=%s\n", reason_word(abnormal == R_none ? last.reason : uint8_t(abnormal)));
  printf("status=%s\nexit=%d\n", status_word(code), code);
  return code;
}

static int usage() {
  fprintf(stderr,
          "usage: gw2-steam-probe --inspect\n"
          "       gw2-steam-probe --preflight [--allow-breakpad-crlf-exception]\n"
#if !GW2_PROBE_PREFLIGHT_ONLY
          "       gw2-steam-probe --ticket-test [--hold 5] [--allow-breakpad-crlf-exception]\n"
#endif
  );
  return EXIT_USAGE;
}

int main(int argc, char **argv) {
  if (argc < 2) return usage();
  std::string first = argv[1];
  if (first == "--worker-inspect") return worker_main(M_INSPECT, argc, argv);
  if (first == "--worker-preflight") return worker_main(M_PREFLIGHT, argc, argv);
#if !GW2_PROBE_PREFLIGHT_ONLY
  if (first == "--worker-ticket-test") return worker_main(M_TICKET, argc, argv);
#endif
  Mode mode = first == "--inspect" ? M_INSPECT : first == "--preflight" ? M_PREFLIGHT : M_NONE;
#if !GW2_PROBE_PREFLIGHT_ONLY
  if (first == "--ticket-test") mode = M_TICKET;
#endif
  if (mode == M_NONE) return usage();
  bool allow = false, hold = false;
  for (int i = 2; i < argc; i++) {
    std::string a = argv[i];
    if (a == "--allow-breakpad-crlf-exception" && mode != M_INSPECT && !allow) allow = true;
#if !GW2_PROBE_PREFLIGHT_ONLY
    else if (a == "--hold" && mode == M_TICKET && !hold && i + 1 < argc && !strcmp(argv[i + 1], "5")) hold = true, i++;
#endif
    else return usage();
  }
  return supervise(mode, allow, hold);
}
