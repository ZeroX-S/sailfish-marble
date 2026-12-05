/* SPDX-License-Identifier: GPL-2.0-only */
/* Join the radio namespace first, then run the two audited vendor paths. */
#define _DEFAULT_SOURCE
#include <errno.h>
#include <grp.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

static int ims_socket(char *environment, size_t length)
{
    const struct sockaddr_un address = { .sun_family = AF_UNIX, .sun_path = "/dev/socket/ims_datad" };
    const int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0 || bind(fd, (const struct sockaddr *)&address, sizeof(address)) ||
            chown(address.sun_path, 1000, 1001) || chmod(address.sun_path, 0660))
        return -1;
    if (snprintf(environment, length, "ANDROID_SOCKET_ims_datad=%d", fd) >= (int)length) {
        errno = EOVERFLOW;
        return -1;
    }
    return fd;
}

int main(int argc, char *argv[])
{
    if (argc != 2 || (strcmp(argv[1], "data") && strcmp(argv[1], "rtp")))
        return 2;

    const bool data = !strcmp(argv[1], "data");
    char socket_env[64];
    const char *binary = data ? "/vendor/bin/imsdaemon" : "/vendor/bin/ims_rtp_daemon";
    const char *linker = "/system/bin/bootstrap/linker64";
    char *args[] = { (char *)linker, (char *)binary, NULL };
    char *env[] = {
        "PATH=/vendor/bin:/system/bin", "ANDROID_ROOT=/system", "ANDROID_DATA=/data",
        "ANDROID_VENDOR_ROOT=/vendor", "ANDROID_RUNTIME_ROOT=/apex/com.android.runtime",
        "LD_LIBRARY_PATH=/vendor/lib64:/vendor/lib64/hw:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64",
        data ? socket_env : NULL, NULL
    };
    gid_t data_groups[] = { 1001, 1010, 3003, 2901, 1007 };
    gid_t rtp_groups[] = { 1001, 2901, 3003, 1007 };
    umask(0007);
    if (chroot("/run/marble-p3-hal/android") || chdir("/") ||
            (data && ims_socket(socket_env, sizeof(socket_env)) < 0) ||
            setgroups(data ? sizeof(data_groups) / sizeof(*data_groups) :
                sizeof(rtp_groups) / sizeof(*rtp_groups), data ? data_groups : rtp_groups) ||
            setgid(1001) || setuid(1001) ||
            prctl(PR_SET_NO_NEW_PRIVS, 1L, 0L, 0L, 0L) < 0) {
        perror("IMS namespace or credentials");
        return 1;
    }
    execve(linker, args, env);
    perror(binary);
    return 1;
}
