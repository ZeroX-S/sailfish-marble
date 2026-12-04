#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <linux/android/binderfs.h>
#include <linux/magic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <unistd.h>

static void die(const char *what) { perror(what); exit(1); }

int main(int argc, char **argv)
{
    if (argc == 4 && !strcmp(argv[1], "device")) {
        struct stat st;
        if (lstat(argv[2], &st) || !S_ISCHR(st.st_mode)) die("expected character device");
        if (mknod(argv[3], S_IFCHR | 0600, st.st_rdev) || chown(argv[3], 1000, 1000)) die(argv[3]);
        return 0;
    }
    if (argc == 3 && !strcmp(argv[1], "enter")) {
        if (chroot(argv[2]) || chdir("/") || setgroups(0, NULL) || setgid(1000) || setuid(1000) ||
            prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)) die("enter fingerprint jail");
        char *env[] = {"PATH=/system/bin", "ANDROID_ROOT=/system", "ANDROID_DATA=/data",
            "LD_LIBRARY_PATH=/vendor/lib64:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64", NULL};
        char *args[] = {"/system/bin/bootstrap/linker64",
            "/vendor/bin/hw/android.hardware.biometrics.fingerprint-service.xiaomi", NULL};
        execve(args[0], args, env);
        die("exec fingerprint service");
    }
    return 2;
}
