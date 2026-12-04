// Android's TFTP daemon initializes its directories as root, then drops to AID_RFS.
#define _GNU_SOURCE
#include <errno.h>
#include <grp.h>
#include <linux/capability.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/prctl.h>
#include <unistd.h>

static int enter(const char *root)
{
    const uint64_t keep = (1ULL << CAP_CHOWN) | (1ULL << CAP_DAC_OVERRIDE) |
        (1ULL << CAP_FOWNER) | (1ULL << CAP_SETGID) | (1ULL << CAP_SETUID) |
        (1ULL << CAP_NET_ADMIN);
    if (chroot(root) || chdir("/") || setgroups(0, NULL)) return -1;
    for (unsigned long cap = 0; cap < 64; ++cap) {
        if (prctl(PR_CAPBSET_READ, cap, 0UL, 0UL, 0UL) < 0) {
            if (errno == EINVAL) break;
            return -1;
        }
        if (!(keep & (1ULL << cap)) && prctl(PR_CAPBSET_DROP, cap, 0UL, 0UL, 0UL))
            return -1;
    }
    if (prctl(PR_SET_NO_NEW_PRIVS, 1UL, 0UL, 0UL, 0UL)) return -1;
    char *args[] = {"/system/bin/bootstrap/linker64", "/vendor/bin/tftp_server", NULL};
    char *env[] = {
        "LD_LIBRARY_PATH=/vendor/lib64:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64",
        "LD_PRELOAD=/tftp-observe.so",
        NULL
    };
    return execve(args[0], args, env);
}

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    enter(argv[1]);
    perror("enter TFTP shadow");
    return 1;
}
