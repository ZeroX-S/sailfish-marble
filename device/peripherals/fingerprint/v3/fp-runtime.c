#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <linux/android/binderfs.h>
#include <linux/magic.h>
#include <linux/capability.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/syscall.h>
#include <sys/resource.h>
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
        if ((!strcmp(argv[2], "/dev/qseecom") || !strcmp(argv[2], "/dev/smcinvoke") ||
             !strncmp(argv[2], "/dev/dma_heap/", 14)) && chmod(argv[3], 0660)) die("TEE node access");
        return 0;
    }
    if (argc == 4 && !strcmp(argv[1], "enter")) {
        const char *program;
        int qsee = !strcmp(argv[3], "qsee");
        int keymint = !strcmp(argv[3], "keymint");
        int init = !strcmp(argv[3], "keymint-init");
        if (qsee) program = "/vendor/bin/qseecomd";
        else if (keymint) program = "/vendor/bin/hw/android.hardware.security.keymint-service-qti";
        else if (init) program = "/keymint-init";
        else if (!strcmp(argv[3], "gatekeeper")) program = "/vendor/bin/hw/android.hardware.gatekeeper@1.0-service-qti";
        else if (!strcmp(argv[3], "fingerprint")) program = "/vendor/bin/hw/android.hardware.biometrics.fingerprint-service.xiaomi";
        else return 2;
        struct rlimit no_core = {0, 0};
        if (setrlimit(RLIMIT_CORE, &no_core) || chroot(argv[2]) || chdir("/")) die("enter jail");
        char socket_env[64] = "";
        if (qsee) {
            struct sockaddr_un address = {.sun_family = AF_UNIX, .sun_path = "/dev/socket/notify-topology"};
            int fd = socket(AF_UNIX, SOCK_STREAM, 0);
            if (fd < 0 || bind(fd, (struct sockaddr *)&address, sizeof(address)) ||
                chown(address.sun_path, 1000, 1026) || chmod(address.sun_path, 0660)) die("notify-topology");
            snprintf(socket_env, sizeof(socket_env), "ANDROID_SOCKET_notify-topology=%d", fd);
            /* The OTA daemon drops its own uid. Exclude mount, node creation and
             * ptrace in particular. Only a private SSD snapshot may be visible in its block tree. */
            for (int c = 0; c <= CAP_LAST_CAP; c++) {
                if (c == CAP_SETUID || c == CAP_SETGID || c == CAP_SETPCAP ||
                    c == CAP_SYS_RAWIO || c == CAP_BLOCK_SUSPEND) continue;
                if (prctl(PR_CAPBSET_DROP, c, 0, 0, 0) && errno != EINVAL) die("limit qseecomd capabilities");
            }
            gid_t groups[] = {1000, 1026};
            if (setgroups(2, groups)) die("qseecomd group");
        } else {
            int fp = !strcmp(argv[3], "fingerprint");
            if (fp && prctl(PR_SET_KEEPCAPS, 1, 0, 0, 0)) die("prepare fingerprint capabilities");
            const gid_t drmrpc = 1026;
            if (setgroups(keymint ? 1 : 0, keymint ? &drmrpc : NULL) ||
                setgid(1000) || setuid(1000)) die("HAL system identity");
            if (fp) {
                struct __user_cap_header_struct hdr = {_LINUX_CAPABILITY_VERSION_3, 0};
                unsigned nice = 1u << CAP_SYS_NICE;
                struct __user_cap_data_struct caps[2] = {{nice, nice, nice}, {0, 0, 0}};
                if (syscall(SYS_capset, &hdr, caps) || prctl(PR_CAP_AMBIENT, PR_CAP_AMBIENT_RAISE,
                    CAP_SYS_NICE, 0, 0)) die("fingerprint SYS_NICE");
            }
        }
        if (!strcmp(argv[3], "gatekeeper")) {
            const char *nodes[] = {"/dev/qseecom", "/dev/smcinvoke",
                "/dev/dma_heap/qcom,qseecom", "/dev/dma_heap/qcom,qseecom-ta", "/dev/ion"};
            for (size_t i = 0; i < sizeof(nodes)/sizeof(*nodes); i++) {
                int rc = access(nodes[i], R_OK | W_OK);
                fprintf(stderr, "Gatekeeper DAC %s errno=%d\n", nodes[i], rc ? errno : 0);
            }
        }
        if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)) die("no_new_privs");
        char *env[] = {"PATH=/system/bin", "ANDROID_ROOT=/system", "ANDROID_DATA=/data",
            "LD_LIBRARY_PATH=/vendor/lib64:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64",
            qsee ? socket_env : NULL, NULL};
        if (init) {
            char *args[] = {(char *)program, NULL};
            execve(program, args, env);
            die("exec KeyMint initializer");
        }
        char *args[] = {"/system/bin/bootstrap/linker64", (char *)program, NULL};
        execve(args[0], args, env);
        die("exec OTA service");
    }
    return 2;
}
