// Android's TFTP daemon initializes its directories as root, then drops to AID_RFS.
#define _GNU_SOURCE
#include <errno.h>
#include <ftw.h>
#include <grp.h>
#include <linux/capability.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/stat.h>
#include <sys/prctl.h>
#include <unistd.h>

static void path_status(const char *path, const char *state, int error)
{
    fprintf(stderr, "marble_tftp_path status=%s errno=%d path=\"", state, error);
    for (const unsigned char *p = (const unsigned char *)path; *p; ++p) {
        if (*p < 0x20 || *p > 0x7e || *p == '\\' || *p == '"')
            fprintf(stderr, "\\x%02x", (unsigned int)*p);
        else
            fputc(*p, stderr);
    }
    fputs("\"\n", stderr);
}

static int audit_link(const char *path, const struct stat *info, int type, struct FTW *position)
{
    (void)info;
    (void)position;
    struct stat target;
    if (type == FTW_SL && stat(path, &target))
        path_status(path, "broken-symlink", errno);
    else if (type == FTW_NS || type == FTW_DNR)
        path_status(path, "unreadable-entry", 0);
    return 0;
}

static void audit_paths(void)
{
    const char *mpss = "/vendor/rfs/msm/mpss";
    const char *trees[] = {mpss, "/vendor/firmware_mnt/image/modem_pr", "/vendor/firmware"};
    const char *parents[] = {
        "readwrite", "readwrite/mcfg", "readonly/firmware/image",
        "readonly/firmware/image/modem_pr/mcfg/configs",
        "readonly/vendor/firmware", "shared", "hlos", "ramdumps"
    };
    for (size_t i = 0; i < sizeof(trees) / sizeof(*trees); ++i) {
        if (nftw(trees[i], audit_link, 16, FTW_PHYS))
            path_status(trees[i], "unreadable-tree", errno);
    }
    for (size_t i = 0; i < sizeof(parents) / sizeof(*parents); ++i) {
        char path[128];
        snprintf(path, sizeof(path), "%s/%s", mpss, parents[i]);
        struct stat s;
        if (stat(path, &s))
            path_status(path, "missing-parent", errno);
        else if (!S_ISDIR(s.st_mode))
            path_status(path, "not-directory", ENOTDIR);
        else
            path_status(path, "directory", 0);
    }
    const char *info = "/vendor/rfs/msm/mpss/shared/server_info.txt";
    struct stat st;
    if (stat(info, &st))
        path_status(info, "missing-file", errno);
    else
        path_status(info, S_ISREG(st.st_mode) ? "file" : "not-regular", 0);
}

static int enter(const char *root)
{
    const uint64_t keep = (1ULL << CAP_CHOWN) | (1ULL << CAP_DAC_OVERRIDE) |
        (1ULL << CAP_FOWNER) | (1ULL << CAP_SETGID) | (1ULL << CAP_SETUID) |
        (1ULL << CAP_NET_ADMIN);
    if (chroot(root) || chdir("/") || setgroups(0, NULL)) return -1;
    // Resolve Android's absolute symlink targets only after entering the jail.
    audit_paths();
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
