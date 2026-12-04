#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <sys/mount.h>
#include <unistd.h>

int main(int argc, char **argv, char **envp)
{
    (void)argc;
    FILE *watchdog = fopen("/marble-initrd/watchdog.pid", "r");
    if (watchdog != NULL) {
        int pid;
        if (fscanf(watchdog, "%d", &pid) == 1 && pid > 1)
            kill(pid, SIGTERM);
        fclose(watchdog);
    }
    const char *mounts[] = {"/run", "/proc", "/sys", "/dev", NULL};
    for (size_t i = 0; mounts[i] != NULL; i++) {
        if (umount2(mounts[i], MNT_DETACH) < 0 && errno != EINVAL && errno != ENOENT)
            perror(mounts[i]);
    }
    argv[0] = "/init.android";
    execve(argv[0], argv, envp);
    perror(argv[0]);
    return 1;
}
