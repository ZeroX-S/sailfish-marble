// SPDX-License-Identifier: GPL-2.0-only
#define _GNU_SOURCE
#include <errno.h>
#include <grp.h>
#include <linux/audit.h>
#include <linux/capability.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <unistd.h>

/* Enter Android's mount/PID namespaces before invoking this program. The
 * network namespace deliberately remains Sailfish's, so its ordinary ConnMan
 * and the Android Wi-Fi services operate on the same physical interface. */
static int restrict_sockets(void)
{
    struct sock_filter filter[] = {
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, arch)),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_AARCH64, 1, 0),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_io_uring_setup, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EPERM),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_io_uring_enter, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EPERM),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_socket, 2, 0),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_socketpair, 1, 0),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[0])),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AF_UNIX, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AF_NETLINK, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AF_INET, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AF_INET6, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AF_PACKET, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AF_QIPCRTR, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EAFNOSUPPORT),
    };
    struct sock_fprog program = {
        .len = sizeof(filter) / sizeof(filter[0]),
        .filter = filter,
    };
    if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) < 0)
        return -1;
    return prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &program);
}

static int wifi_credentials(int supplicant)
{
    /* OEM HAL: wifi,gps. Android supplicant: wifi,inet,keystore,log. */
    const gid_t hal_groups[] = {1010, 1021};
    const gid_t supplicant_groups[] = {1010, 3003, 1017, 1007};
    const gid_t *groups = supplicant ? supplicant_groups : hal_groups;
    size_t count = supplicant ? sizeof(supplicant_groups) / sizeof(gid_t)
                              : sizeof(hal_groups) / sizeof(gid_t);
    const unsigned mask = (1U << CAP_NET_ADMIN) | (1U << CAP_NET_RAW);
    struct __user_cap_header_struct header = {
        .version = _LINUX_CAPABILITY_VERSION_3,
        .pid = 0,
    };
    struct __user_cap_data_struct data[2] = {{0}, {0}};
    if (geteuid() != 0 || prctl(PR_SET_KEEPCAPS, 1, 0, 0, 0) < 0 ||
        setgroups(count, groups) < 0 || setgid(1010) < 0 || setuid(1010) < 0)
        return -1;
    data[0].effective = data[0].permitted = data[0].inheritable = mask;
    if (syscall(SYS_capset, &header, data) < 0 ||
        prctl(PR_CAP_AMBIENT, PR_CAP_AMBIENT_RAISE, CAP_NET_ADMIN, 0, 0) < 0 ||
        prctl(PR_CAP_AMBIENT, PR_CAP_AMBIENT_RAISE, CAP_NET_RAW, 0, 0) < 0)
        return -1;
    return 0;
}

int main(int argc, char **argv)
{
    if (argc != 2 || (strcmp(argv[1], "hal") && strcmp(argv[1], "supplicant"))) {
        fputs("Usage: run-android-wifi hal|supplicant\n", stderr);
        return 2;
    }
    int supplicant = !strcmp(argv[1], "supplicant");
    if (clearenv() || setenv("PATH", "/system/bin:/vendor/bin", 1) ||
        setenv("ANDROID_ROOT", "/system", 1) ||
        setenv("ANDROID_DATA", "/data", 1) ||
        setenv("LD_LIBRARY_PATH",
               "/vendor/lib64:/apex/com.android.vndk.v32/lib64:/system/lib64", 1) ||
        setenv("DBUS_SYSTEM_BUS_ADDRESS",
               "unix:path=/proc/self/fd/3/system_bus_socket", 1)) {
        perror("Wi-Fi environment");
        return 1;
    }
    if (wifi_credentials(supplicant) < 0 || restrict_sockets() < 0) {
        perror("Wi-Fi credentials and sockets");
        return 1;
    }
    fprintf(stderr, "marble_android_wifi_exec=starting|role=%s|uid=%u|capmask=00003000\n",
            argv[1], (unsigned)getuid());
    if (supplicant) {
        const char *path = "/dev/marble-wifi-control/wpa_supplicant";
        execl(path, path, "-u", "-O/data/vendor/wifi/wpa/sockets",
              "-g/data/vendor/wifi/wpa/sockets/marble-control-global", (char *)NULL);
    } else {
        const char *path = "/vendor/bin/hw/android.hardware.wifi@1.0-service";
        execl(path, path, (char *)NULL);
    }
    perror("exec Android Wi-Fi service");
    return 1;
}
