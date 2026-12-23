#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/wait.h>
#include <unistd.h>

static int verify_runtime(void)
{
    pid_t child = fork();
    if (child == 0) {
        alarm(8);
        if (chdir("/marble-sailfish") || chroot(".") || chdir("/"))
            _exit(127);
        execl("/bin/sh", "sh", "-c",
              ". /etc/sailfish-release; test \"$ID:$VERSION_ID\" = sailfishos:5.1.0.11",
              (char *)NULL);
        _exit(127);
    }
    if (child < 0)
        return 0;
    int status;
    return waitpid(child, &status, 0) == child && WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

static void record(const char *marker)
{
    int domain_recorded = setdomainname(marker, strlen(marker)) == 0;
    mknod("/dev/kmsg", S_IFCHR | 0600, makedev(1, 11));
    int fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);
    if (fd >= 0) {
        dprintf(fd, "<5>%s|domain_recorded=%d\n", marker, domain_recorded);
        close(fd);
    }
}

int main(int argc, char **argv, char **environ)
{
    (void)argc;
    record("marble-preinit-" WITNESS_ID "-started");
    if (verify_runtime())
        record("marble-preinit-" WITNESS_ID "-sailfish-5.1.0.11");
    execve("/init.android", argv, environ);
    perror("/init.android");
    return 1;
}
