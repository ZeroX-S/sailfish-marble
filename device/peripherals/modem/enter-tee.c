// Supply Android init's inherited sockets, then run ssgtzd as AID_SYSTEM.
#define _GNU_SOURCE
#include <grp.h>
#include <stdio.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

static int control_socket(const char *directory, const char *name, char *environment, size_t len)
{
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    int n = snprintf(addr.sun_path, sizeof(addr.sun_path), "%s/%s", directory, name);
    if (n < 0 || (size_t)n >= sizeof(addr.sun_path)) return -1;

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0 || bind(fd, (struct sockaddr *)&addr, sizeof(addr)) ||
        chown(addr.sun_path, 1000, 3003) || chmod(addr.sun_path, 0660))
        return -1;
    snprintf(environment, len, "ANDROID_SOCKET_%s=%d", name, fd);
    return 0;
}

static int enter(const char *root, const char *sockets)
{
    char main_socket[64], opener_socket[64], qwes_socket[64];
    if (control_socket(sockets, "ssgtzd", main_socket, sizeof(main_socket)) ||
        control_socket(sockets, "ssgtzd_opener", opener_socket, sizeof(opener_socket)) ||
        control_socket(sockets, "qwes_ipc", qwes_socket, sizeof(qwes_socket)))
        return -1;
    if (chroot(root) || chdir("/") || setgroups(0, NULL) || setgid(1000) || setuid(1000) ||
        prctl(PR_SET_NO_NEW_PRIVS, 1L, 0L, 0L, 0L))
        return -1;
    umask(0077);
    char *args[] = {"/system/bin/bootstrap/linker64", "/vendor/bin/ssgtzd", NULL};
    char *env[] = {
        "PATH=/vendor/bin:/system/bin", "ANDROID_ROOT=/system", "ANDROID_DATA=/data",
        "ANDROID_VENDOR_ROOT=/vendor", "ANDROID_RUNTIME_ROOT=/apex/com.android.runtime",
        "LD_LIBRARY_PATH=/vendor/lib64:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64",
        main_socket, opener_socket, qwes_socket, NULL
    };
    return execve(args[0], args, env);
}

int main(int argc, char **argv)
{
    if (argc != 3 || getpid() != 1) return 2;
    enter(argv[1], argv[2]);
    perror("marble ssgtzd launcher");
    return 1;
}
