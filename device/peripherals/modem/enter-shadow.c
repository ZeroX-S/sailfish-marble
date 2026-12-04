// Enter the UIO-only filesystem. QRTR service publication may require NET_ADMIN.
#define _GNU_SOURCE
#include <errno.h>
#include <grp.h>
#include <linux/capability.h>
#include <stdio.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <unistd.h>

static int run(const char *root)
{
    if (chroot(root) || chdir("/") || setgroups(0, NULL)) return -1;
    for (unsigned long cap = 0; ; cap++) {
        if (prctl(PR_CAPBSET_READ, cap, 0UL, 0UL, 0UL) < 0) {
            if (errno == EINVAL) break;
            return -1;
        }
        if (cap != CAP_NET_ADMIN && prctl(PR_CAPBSET_DROP, cap, 0UL, 0UL, 0UL)) return -1;
    }
    struct __user_cap_header_struct header = {_LINUX_CAPABILITY_VERSION_3, 0};
    struct __user_cap_data_struct caps[2] = {{0}};
    caps[0].effective = caps[0].permitted = 1U << CAP_NET_ADMIN;
    if (syscall(SYS_capset, &header, caps) ||
        prctl(PR_SET_NO_NEW_PRIVS, 1UL, 0UL, 0UL, 0UL)) return -1;
    char *argv[] = {"/lib/ld-linux-aarch64.so.1", "--library-path", "/lib",
                    "/bin/rmtfs", "-v", "-o", "/efs", NULL};
    char *env[] = {NULL};
    return execve(argv[0], argv, env);
}

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    run(argv[1]);
    perror("enter RMTFS shadow");
    return 1;
}
