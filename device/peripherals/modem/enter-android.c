// Enter the private mount/PID namespace's Android root before dropping identity.
#define _GNU_SOURCE
#include <grp.h>
#include <linux/capability.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

struct program {
    const char *name, *path;
    uid_t uid;
    const char *arg1, *arg2;
};

static const struct program programs[] = {
    {"netmgr", "/vendor/bin/netmgrd", 1001, NULL, NULL},
    {"radio1", "/vendor/bin/hw/qcrilNrd", 1001, NULL, NULL},
    {"radio2", "/vendor/bin/hw/qcrilNrd", 1001, "-c", "2"},
    {"location", "/vendor/bin/loc_launcher", 1021, NULL, NULL},
    {"gnss", "/vendor/bin/hw/android.hardware.gnss-aidl-service-qti", 1021, NULL, NULL}
};

static int launch(const char *root, const struct program *p)
{
    const char *linker = "/system/bin/bootstrap/linker64";
    char *args[] = {(char *)linker, (char *)p->path, (char *)p->arg1, (char *)p->arg2, NULL};
    char *env[] = {"PATH=/vendor/bin:/system/bin", "ANDROID_ROOT=/system", "ANDROID_DATA=/data",
        "ANDROID_VENDOR_ROOT=/vendor", "ANDROID_RUNTIME_ROOT=/apex/com.android.runtime",
        "LD_LIBRARY_PATH=/vendor/lib64:/vendor/lib64/hw:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64", NULL};
    gid_t gps[] = {1000, 1001, 1021, 2901, 3003};
    gid_t radio[] = {1001, 2001, 3003, 9998, 1005, 1007, 3009, 3010, 2901};
    const bool ril = p->uid == 1001;
    // loc_launcher applies the supplementary groups from the stock izat.conf
    // to its children. Neither GNSS registration nor the GNSS HAL needs it.
    const uint64_t mask = ril ?
        (1ULL << CAP_NET_ADMIN) | (1ULL << CAP_NET_RAW) | (1ULL << CAP_BLOCK_SUSPEND) :
        (!strcmp(p->name, "location") ? (1ULL << CAP_SETGID) : 0);
    struct __user_cap_header_struct header = {_LINUX_CAPABILITY_VERSION_3, 0};
    struct __user_cap_data_struct caps[2] = {0};
    if (chroot(root) || chdir("/") || prctl(PR_SET_KEEPCAPS, 1L)) return -1;
    int groups = ril ? setgroups(sizeof(radio)/sizeof(*radio), radio) :
        setgroups(sizeof(gps)/sizeof(*gps), gps);
    if (groups || setgid(p->uid) || setuid(p->uid)) return -1;
    umask(0007);
    for (int i = 0; i < 2; ++i) {
        caps[i].effective = caps[i].permitted = caps[i].inheritable = (uint32_t)(mask >> (i * 32));
    }
    if (syscall(SYS_capset, &header, caps) || prctl(PR_SET_NO_NEW_PRIVS, 1L, 0L, 0L, 0L)) return -1;
    for (int i = 0; i < 64; ++i)
        if ((mask & (1ULL << i)) && prctl(PR_CAP_AMBIENT, PR_CAP_AMBIENT_RAISE, i, 0, 0)) return -1;
    return execve(linker, args, env);
}

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    for (size_t i = 0; i < sizeof(programs)/sizeof(*programs); ++i) {
        if (!strcmp(argv[2], programs[i].name)) {
            launch(argv[1], &programs[i]);
            perror(programs[i].path);
            return 1;
        }
    }
    return 2;
}
