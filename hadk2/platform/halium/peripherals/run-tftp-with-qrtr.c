// SPDX-License-Identifier: GPL-2.0-only
#define _GNU_SOURCE
#include <grp.h>
#include <limits.h>
#include <sched.h>
#include <stdio.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

#include "qrtr-socket-filter.h"

static int bind_staged(const char *stage, const char *name, const char *target, int readonly)
{
    char source[PATH_MAX];
    int size = snprintf(source, sizeof(source), "%s/%s", stage, name);
    if (size < 0 || (size_t)size >= sizeof(source)) {
        errno = ENAMETOOLONG;
        return -1;
    }
    if (mount(source, target, NULL, MS_BIND, NULL) < 0)
        return -1;
    if (!readonly)
        return 0;
    return mount(NULL, target, NULL, MS_BIND | MS_REMOUNT | MS_RDONLY | MS_NOSUID | MS_NODEV, NULL);
}

int main(int argc, char **argv)
{
    if (argc != 2)
        return 2;
    if (unshare(CLONE_NEWNS) < 0 ||
        mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL) < 0 ||
        bind_staged(argv[1], "firmware_mnt", "/vendor/firmware_mnt", 1) < 0 ||
        mount("tmpfs", "/mnt", "tmpfs", MS_NOSUID | MS_NODEV | MS_NOEXEC, "mode=0755,size=1m") < 0 ||
        mkdir("/mnt/vendor", 0755) < 0 || mkdir("/mnt/vendor/persist", 0755) < 0 ||
        bind_staged(argv[1], "persist", "/mnt/vendor/persist", 0) < 0 ||
        bind_staged(argv[1], "data", "/data", 0) < 0) {
        perror("mount scoped TFTP firmware and state");
        return 1;
    }

    /* Use Android's vendor_rfs identity for writable radio files. */
    if (setgroups(0, NULL) < 0 || setgid(2903) < 0 || setuid(2903) < 0 ||
        restrict_qrtr_client_sockets() < 0) {
        perror("set TFTP credentials and socket filter");
        return 1;
    }

    const char *path = "/vendor/bin/tftp_server";
    execl(path, path, (char *)NULL);
    perror(path);
    return 1;
}
