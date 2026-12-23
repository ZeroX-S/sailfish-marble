// SPDX-License-Identifier: GPL-2.0-only
#define _GNU_SOURCE
#include <grp.h>
#include <limits.h>
#include <sched.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <unistd.h>

#include "qrtr-socket-filter.h"

static int bind_state(const char *stage, const char *name, const char *destination)
{
    char path[PATH_MAX];
    int length = snprintf(path, sizeof(path), "%s/%s", stage, name);
    if (length < 0 || (size_t)length >= sizeof(path)) {
        errno = ENAMETOOLONG;
        return -1;
    }
    if (mount(path, destination, NULL, MS_BIND, NULL) < 0)
        return -1;
    return mount(NULL, destination, NULL, MS_BIND | MS_REMOUNT | MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL);
}

int main(int argc, char **argv)
{
    bool location = argc == 3 && strcmp(argv[2], "location") == 0;
    if (argc > 3 || (argc == 3 && !location))
        return 2;
    if (argc >= 2 &&
        (unshare(CLONE_NEWNS) < 0 ||
         mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL) < 0 ||
         bind_state(argv[1], "socket", "/dev/socket/location") < 0 ||
         bind_state(argv[1], "data", "/data/vendor/location") < 0)) {
        perror("mount private GNSS state");
        return 1;
    }

    /* The stock gnss_service runs as gps:system with gps, radio and vendor_qti_diag. */
    const gid_t groups[] = {1021, 1001, 2901};
    /* The stock loc_launcher runs as gps:gps. */
    size_t group_count = location ? 0 : sizeof(groups) / sizeof(groups[0]);
    if (setgroups(group_count, groups) < 0 ||
        setgid(location ? 1021 : 1000) < 0 || setuid(1021) < 0) {
        perror("set GNSS HAL credentials");
        return 1;
    }
    if (restrict_qrtr_client_sockets() < 0) {
        perror("restrict GNSS HAL sockets");
        return 1;
    }

    const char *path = location ? "/vendor/bin/loc_launcher" : "/vendor/bin/hw/android.hardware.gnss-aidl-service-qti";
    execl(path, path, (char *)NULL);
    perror(path);
    return 1;
}
