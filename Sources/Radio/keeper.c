// Runs Inlay with the argument "job" while nfcd, which owns the NFC chip, is out of the way. However that ends, iOS gets a fresh nfcd afterwards,
// and with it Apple Pay. So the one that uses the chip never has to clean up, and may crash.
#include <fcntl.h>
#include <libgen.h>
#include <notify.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
int proc_listallpids(void *, int);
int proc_name(int, void *, uint32_t);
extern char **environ;
#ifndef NFCD
#define NFCD "nfcd"
#endif

static pid_t nfcd(void) {
    static pid_t all[4096];
    char name[64];
    for (int i = proc_listallpids(all, sizeof all); i-- > 0;) if (proc_name(all[i], name, sizeof name) > 0 && !strcmp(name, NFCD)) return all[i];
    return 0;
}

int main(int argc, char **argv) {
    setsid();    // or it would end with the app
    signal(SIGHUP, SIG_IGN);
    signal(SIGCHLD, SIG_DFL);    // the app ignores it, and that is passed on
    // One at a time. The one that is running has heard about the new job by itself.
    if (argc < 3 || open(argv[0], O_RDONLY | O_EXLOCK | O_NONBLOCK | O_CLOEXEC) < 0) return 0;
    char path[1024];
    snprintf(path, sizeof path, "%s/Inlay", dirname(argv[0]));
    pid_t first = nfcd(), stopped = 0, worker;
    int status = 1;
    if (first) kill(first, SIGKILL);
    do {
        if (posix_spawn(&worker, path, NULL, NULL, (char *[]){path, "job", NULL}, environ)) break;
        while (!waitpid(worker, &status, WNOHANG)) {
            pid_t now = nfcd();    // launchd starts it again at once
            if (now && now != first && now != stopped) kill(stopped = now, SIGSTOP);
            usleep(stopped ? 100000 : 3000);
        }
    } while (!status && !access(argv[1], F_OK));    // a job that came while the last one was ending
    if (stopped) kill(stopped, SIGKILL);
    unlink(argv[1]);    // after a crash it would lie there for good
    notify_post(argv[2]);
    return 0;
}
