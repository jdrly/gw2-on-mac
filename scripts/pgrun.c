#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

/* The children I start before I give up on an EPERM from setpgid */
enum { GROUP_TRIES = 5 };

static long long now_ms(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000LL + t.tv_nsec / 1000000;
}

static void command(FILE *out, char **args)
{
    fputs("gw2om.sh", out);
    while (*args) fprintf(out, " %s", *args++);
}

static void diagnostics(FILE *log, char **args, pid_t pid, int limit)
{
    command(log, args);
    fprintf(log, " had not ended after %d s (the wrapper was pid %d, gw2om.sh's group %d). "
            "The processes after TERM and KILL to the group:\n", limit, getpid(), pid);
    fflush(log);
    if (fork() != 0) return;
    dup2(fileno(log), STDOUT_FILENO);
    dup2(fileno(log), STDERR_FILENO);
    close(STDIN_FILENO);
    open("/dev/null", O_RDONLY);
    for (int fd = getdtablesize() - 1; fd >= 3; fd--) close(fd);
    execl("/bin/sh", "sh", "-c",
          "ps -axww -o pid,ppid,pgid,stat,etime,command\n"
          "echo 'The open FIFOs and pipes:'\n"
          "lsof -n -u \"$(id -u)\" 2>/dev/null | awk 'NR == 1 || $5 == \"FIFO\" || $5 == \"PIPE\"'", (char *)NULL);
    _exit(127);
}

/* The errno of the child's setpgid, or 0. The child writes it to report, which is close-on-exec, so
 * an end of file there means that execv ran or that the child ended with an exit code of its own.
 * Also 0 at the deadline, when the caller ends the child. */
static int group_error(int report, long long deadline)
{
    struct pollfd end = {report, POLLIN, 0};
    int error = 0, n;
    do {
        long long left = deadline - now_ms();
        n = poll(&end, 1, left < 0 ? 0 : left > INT_MAX ? INT_MAX : (int)left);
    } while (n < 0 && errno == EINTR);
    return n > 0 && read(report, &error, sizeof error) == (ssize_t)sizeof error ? error : 0;
}

static void interrupt_write(int sig) { (void)sig; }

static int copy_bytes(int fd, const char *data, size_t len, long long deadline)
{
    while (len) {
        ssize_t n = write(fd, data, len);
        if (n < 0 && errno == EINTR && now_ms() < deadline) continue;
        if (n <= 0) return -1;
        data += n;
        len -= (size_t)n;
    }
    return 0;
}

int main(int argc, char **argv)
{
    (void)argc;
    const char *out = getenv("CHECK_OUT"), *seconds = getenv("CALL_LIMIT");
    char *program = getenv("GW2OM");
    if (!program || !out || !seconds || !strrchr(out, '/')) return 2;
    char *end;
    long limit_seconds = strtol(seconds, &end, 10);
    if (!*seconds || *end || limit_seconds < 0 || limit_seconds > INT_MAX) return 2;
    int limit = (int)limit_seconds;
    char timeout[PATH_MAX];
    const char *base = strrchr(out, '/') + 1;
    if (snprintf(timeout, sizeof timeout, "%.*stimeout.new", (int)(base - out), out) >= PATH_MAX) return 2;
    FILE *log = fopen(out, "a");
    if (!log) { perror(out); return 1; }
    fputs("$ ", log);
    command(log, argv + 1);
    if (access(timeout, F_OK) == 0) {
        fputs(" (not run: a call before it ran out of its limit)\n", log);
        return 124;
    }
    fputc('\n', log);
    if (fflush(log)) return 1;

    int pipes[2][2];
    if (pipe(pipes[0]) || pipe(pipes[1])) { perror("pipe"); return 1; }
    long long deadline;
    pid_t pid;
    int status;
    /* macOS sometimes refuses the child's setpgid with EPERM (#547), so I try again with a new child.
     * Only the child calls it: a call of mine at the same moment could race with it, and once
     * group_error returns 0 before the deadline the group is there. A refused child has written
     * nothing to pipes, so the next one gets the same two. */
    for (int tries = 1;; tries++) {
        int report[2];
        if (pipe(report)) { perror("pipe"); return 1; }
        fcntl(report[0], F_SETFD, FD_CLOEXEC);
        fcntl(report[1], F_SETFD, FD_CLOEXEC);
        deadline = now_ms() + 1000LL * limit;
        pid = fork();
        if (pid < 0) { perror("fork"); return 1; }
        if (!pid) {
            if (!setpgid(0, 0)) break;
            int error = errno;
            if (write(report[1], &error, sizeof error) < 0) perror("pgrun: write");
            _exit(126);
        }
        close(report[1]);
        int error = group_error(report[0], deadline);
        close(report[0]);
        if (!error) break;
        while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
        if (error == EPERM && tries < GROUP_TRIES) continue;
        FILE *outs[] = {stderr, log};
        for (int i = 0; i < 2; i++)
            fprintf(outs[i], "pgrun: setpgid: %s (try %d, gw2om.sh not run)\n", strerror(error), tries);
        return 126;
    }
    if (!pid) {
        signal(SIGINT, SIG_DFL);
        signal(SIGQUIT, SIG_DFL);
        fclose(log);
        for (int i = 0; i < 2; i++) {
            close(pipes[i][0]);
            if (dup2(pipes[i][1], i + 1) < 0) _exit(126);
            close(pipes[i][1]);
        }
        argv[0] = program;
        execv(program, argv);
        perror(program);
        _exit(127);
    }

    signal(SIGPIPE, SIG_IGN);
    struct sigaction action = {.sa_handler = interrupt_write};
    sigemptyset(&action.sa_mask);
    sigaction(SIGALRM, &action, NULL);
    struct itimerval timer = {{0, 100000}, {limit, 0}};
    setitimer(ITIMER_REAL, &timer, NULL);
    struct pollfd streams[2];
    for (int i = 0; i < 2; i++) {
        close(pipes[i][1]);
        streams[i] = (struct pollfd){pipes[i][0], POLLIN, 0};
    }
    int open_streams = 2, forward[] = {1, 2}, log_error = 0;
    long long left;
    while ((left = deadline - now_ms()) > 0) {
        if (!open_streams) {
            if (waitpid(pid, &status, WNOHANG) == pid) {
                if (log_error) return 1;
                return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
            }
            if (left > 5) left = 5;
        }
        if (poll(streams, 2, left > INT_MAX ? INT_MAX : (int)left) < 0) {
            if (errno == EINTR) continue;
            perror("poll");
            break;
        }
        for (int i = 0; i < 2; i++) {
            if (!streams[i].revents) continue;
            char buf[16384];
            ssize_t n = read(streams[i].fd, buf, sizeof buf);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) {
                close(streams[i].fd);
                streams[i].fd = -1;
                open_streams--;
                continue;
            }
            if (!log_error && copy_bytes(fileno(log), buf, n, deadline)) { perror(out); log_error = 1; }
            if (forward[i] && copy_bytes(forward[i], buf, n, deadline)) forward[i] = 0;
        }
    }

    timer = (struct itimerval){0};
    setitimer(ITIMER_REAL, &timer, NULL);
    kill(-pid, SIGTERM);
    kill(pid, SIGTERM);
    struct timespec grace = {2, 0};
    while (nanosleep(&grace, &grace) && errno == EINTR) {}
    kill(-pid, SIGKILL);
    kill(pid, SIGKILL);
    long long reap_until = now_ms() + 100;
    while (waitpid(pid, &status, WNOHANG) == 0 && now_ms() < reap_until) poll(NULL, 0, 1);
    FILE *record = fopen(timeout, "a");
    if (!record) { perror(timeout); return 124; }
    command(record, argv + 1);
    fprintf(record, " had not ended after %d s: checks/%s\n", limit, base);
    fclose(record);
    diagnostics(log, argv + 1, pid, limit);
    return 124;
}
