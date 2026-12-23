// SPDX-License-Identifier: GPL-2.0-only
#define _GNU_SOURCE
#include <grp.h>
#include <linux/capability.h>
#include <stdint.h>
#include <sched.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <unistd.h>

#include "qrtr-socket-filter.h"

static int bind_readonly(const char *source, const char *target, unsigned long flags)
{
    if (mount(source, target, NULL, MS_BIND, NULL) < 0)
        return -1;
    return mount(NULL, target, NULL, MS_BIND | MS_REMOUNT | MS_RDONLY | MS_NOSUID | MS_NODEV | flags, NULL);
}

static int retain_radio_net_admin(void)
{
    const uint32_t mask = 1U << CAP_NET_ADMIN;
    const struct __user_cap_header_struct header = {_LINUX_CAPABILITY_VERSION_3, 0};
    const struct __user_cap_data_struct caps[2] = {{
        .effective = mask, .permitted = mask, .inheritable = mask,
    }};

    if (syscall(SYS_capset, &header, caps) < 0)
        return -1;
    return prctl(PR_CAP_AMBIENT, PR_CAP_AMBIENT_RAISE, CAP_NET_ADMIN, 0, 0);
}

static int check_xfrm_listener(void)
{
    /* The stock libnetmgr client binds this group mask before dispatching DSI requests. */
    const struct sockaddr_nl address = {.nl_family = AF_NETLINK, .nl_groups = 1U << 30};
    const int fd = socket(AF_NETLINK, SOCK_RAW | SOCK_CLOEXEC, NETLINK_XFRM);
    if (fd < 0)
        return -1;
    const int result = bind(fd, (const struct sockaddr *)&address, sizeof(address));
    const int error = errno;
    close(fd);
    errno = error;
    return result;
}

int main(int argc, char **argv)
{
    const gid_t groups[] = {1001, 2001, 3003, 9998, 1005, 1007, 3009, 3010, 2901};
    const char *policy_path = "/vendor/etc/seccomp_policy/qcrilnr@2.0.policy";
    const char *minijail_path = "/apex/com.android.vndk.v32/lib64/libminijail.so";
    if (argc < 6 || argc > 12)
        return 2;
    const char *netmgr = NULL;
    const char *qmux = NULL;
    int next = 6;
    if (argc >= 8 && strcmp(argv[6], "--netmgr-socket") == 0) {
        netmgr = argv[7];
        next = 8;
    }
    const bool xfrm = argc > next && strcmp(argv[next], "--xfrm") == 0;
    next += xfrm;
    if (xfrm && !netmgr)
        return 2;
    if (argc >= next + 2 && strcmp(argv[next], "--qmux-socket") == 0) {
        qmux = argv[next + 1];
        next += 2;
    }
    const int secondary = argc > next && strcmp(argv[next], "2") == 0;
    if (argc != next + secondary)
        return 2;
    if (unshare(CLONE_NEWNS) < 0 ||
        mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL) < 0 ||
        bind_readonly(argv[1], policy_path, MS_NOEXEC) < 0 ||
        bind_readonly(argv[2], minijail_path, 0) < 0 ||
        mount(argv[3], "/dev/socket/qcrild", NULL, MS_BIND, NULL) < 0 ||
        mount(argv[4], "/data/vendor/radio", NULL, MS_BIND, NULL) < 0 ||
        bind_readonly(argv[5], "/data/vendor/modem_config", MS_NOEXEC) < 0) {
        perror("mount verified QCRIL prerequisites");
        return 1;
    }
    if (netmgr && mount(netmgr, "/dev/socket/netmgr", NULL, MS_BIND, NULL) < 0) {
        perror("mount the original data manager socket directory");
        return 1;
    }
    if (qmux && mount(qmux, "/dev/socket/qmux_radio", NULL, MS_BIND, NULL) < 0) {
        perror("mount shared QtiBus socket directory");
        return 1;
    }
    if ((xfrm && prctl(PR_SET_KEEPCAPS, 1, 0, 0, 0) < 0) ||
        setgroups(sizeof(groups) / sizeof(groups[0]), groups) < 0 ||
        setgid(1001) < 0 || setuid(1001) < 0) {
        perror("set radio HAL credentials");
        return 1;
    }
    if (xfrm && retain_radio_net_admin() < 0) {
        perror("retain CAP_NET_ADMIN for QCRIL XFRM multicast");
        return 1;
    }
    if (restrict_local_hardware_sockets_with_xfrm(true, xfrm) < 0) {
        perror("restrict radio HAL sockets");
        return 1;
    }

    if (xfrm && check_xfrm_listener() < 0) {
        perror("open and bind the QCRIL XFRM listener");
        return 1;
    }
    if (xfrm)
        fprintf(stderr, "marble_halium_qcril_xfrm=ready|slot=%d|uid=%u\n",
                secondary ? 2 : 1, (unsigned int)getuid());

    const char *path = "/vendor/bin/hw/qcrilNrd";
    if (secondary)
        execl(path, path, "-c", "2", (char *)NULL);
    else
        execl(path, path, (char *)NULL);
    perror(path);
    return 1;
}
