#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <sched.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef MARBLE_WATCHDOG_SECONDS
#define MARBLE_WATCHDOG_SECONDS 100
#endif

static void report(const char *stage)
{
    char marker[64];
    int length = snprintf(marker, sizeof(marker), "marble-loader-%s-%s", WITNESS_ID, stage);
    if (length < 1 || (size_t)length >= sizeof(marker))
        return;
    int domain_recorded = setdomainname(marker, length) == 0;
    int fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);
    if (fd >= 0) {
        dprintf(fd, "<5>%s|domain_recorded=%d\n", marker, domain_recorded);
        close(fd);
    }
}

#ifndef MARBLE_PREFLIGHT
static pid_t start_watchdog(void)
{
    pid_t child = fork();
    if (child == 0) {
        sleep(MARBLE_WATCHDOG_SECONDS);
        if (access("/marble-root/marble-net/session-kept", F_OK) != 0)
            reboot(RB_AUTOBOOT);
        _exit(0);
    }
    if (child > 0) {
        FILE *file = fopen("/marble-initrd/watchdog.pid", "w");
        if (file != NULL) {
            fprintf(file, "%ld\n", (long)child);
            fclose(file);
        }
    }
    return child;
}
#endif

static int extract_userspace(void)
{
    pid_t child = fork();
    if (child == 0) {
        alarm(30);
        if (chdir("/marble-root") == 0)
            execl("/marble-initrd/busybox", "busybox", "sh", "-o", "pipefail", "-c",
                  "/marble-initrd/busybox xz -dc /marble-initrd/userspace.cpio.xz | "
                  "/marble-initrd/busybox cpio -idm --quiet", (char *)NULL);
        _exit(127);
    }
    int status;
    return child > 0 && waitpid(child, &status, 0) == child && WIFEXITED(status) &&
           WEXITSTATUS(status) == 0;
}

#ifdef MARBLE_PREFLIGHT
enum preflight_status {
    PREFLIGHT_NAMESPACE = 10,
    PREFLIGHT_TMPFS,
    PREFLIGHT_EXTRACT,
    PREFLIGHT_ANDROID_BIND,
    PREFLIGHT_ROOT,
    PREFLIGHT_PROC,
    PREFLIGHT_SYSFS,
    PREFLIGHT_DEV,
    PREFLIGHT_VERSION,
};

static void check_early_userspace(char **envp)
{
    pid_t child = fork();
    if (child == 0) {
        alarm(45);
        if (unshare(CLONE_NEWNS) != 0 ||
            mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL) != 0)
            _exit(PREFLIGHT_NAMESPACE);
        if (mount("tmpfs", "/marble-root", "tmpfs", 0, "mode=0755,size=96m") != 0)
            _exit(PREFLIGHT_TMPFS);
        if (!extract_userspace())
            _exit(PREFLIGHT_EXTRACT);
        if (mount("/", "/marble-root/android", NULL, MS_BIND, NULL) != 0)
            _exit(PREFLIGHT_ANDROID_BIND);
        if (chroot("/marble-root") != 0 || chdir("/") != 0)
            _exit(PREFLIGHT_ROOT);
        if (mount("proc", "/proc", "proc", 0, NULL) != 0)
            _exit(PREFLIGHT_PROC);
        if (mount("sysfs", "/sys", "sysfs", 0, NULL) != 0)
            _exit(PREFLIGHT_SYSFS);
        if (mount("tmpfs", "/dev", "tmpfs", 0, "mode=0755,size=10m") != 0 ||
            mknod("/dev/null", S_IFCHR | 0666, makedev(1, 3)) != 0)
            _exit(PREFLIGHT_DEV);
        const char *usb_probe = "/android/marble-initrd/usb-witness";
        if (access(usb_probe, R_OK) == 0) {
            char *mode = access("/android/marble-initrd/usb-ecm-witness", R_OK) == 0
                         ? "ecm" : "preflight";
            char *const usb_args[] = {"/android/marble-initrd/busybox", "sh",
                                      "/android/marble-initrd/usb-witness", mode, NULL};
            execve(usb_args[0], usb_args, envp);
            _exit(32);
        }
        char *const args[] = {"/usr/lib/systemd/systemd", "--version", NULL};
        execve(args[0], args, envp);
        _exit(PREFLIGHT_VERSION);
    }

    const char *result = "interrupted";
    int status;
    if (child > 0 && waitpid(child, &status, 0) == child && WIFEXITED(status)) {
        switch (WEXITSTATUS(status)) {
        case 0: result = "passed"; break;
        case PREFLIGHT_NAMESPACE: result = "namespace"; break;
        case PREFLIGHT_TMPFS: result = "tmpfs"; break;
        case PREFLIGHT_EXTRACT: result = "extract"; break;
        case PREFLIGHT_ANDROID_BIND: result = "android-bind"; break;
        case PREFLIGHT_ROOT: result = "chroot"; break;
        case PREFLIGHT_PROC: result = "proc"; break;
        case PREFLIGHT_SYSFS: result = "sysfs"; break;
        case PREFLIGHT_DEV: result = "dev"; break;
        case 30: result = "usb-udc"; break;
        case 31: result = "usb-configfs"; break;
        case 32: result = "usb-gadget"; break;
        case 33: result = "usb-bind"; break;
        case 34: result = "usb-host"; break;
        case 35: result = "usb-ecm"; break;
        default: result = "version"; break;
        }
    }
    char stage[40];
    snprintf(stage, sizeof(stage), "preflight-%s", result);
    report(stage);
}
#endif

int main(int argc, char **argv, char **envp)
{
    (void)argc;
    mknod("/dev/kmsg", S_IFCHR | 0600, makedev(1, 11));
    report("entered");
#ifdef MARBLE_PREFLIGHT
    check_early_userspace(envp);
#else
    pid_t watchdog = start_watchdog();
    int original = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (original >= 0 &&
        mount("tmpfs", "/marble-root", "tmpfs", 0, "mode=0755,size=96m") == 0 &&
        extract_userspace() &&
        mount("/", "/marble-root/android", NULL, MS_BIND, NULL) == 0) {
        report("prepared");
        if (chroot("/marble-root") == 0) {
            if (chdir("/") == 0) {
                char *const init_args[] = {"/init", NULL};
                execve(init_args[0], init_args, envp);
            }
            if (fchdir(original) < 0 || chroot(".") < 0 || chdir("/") < 0)
                return 1;
        }
    }
    report("fallback");
    if (watchdog > 0)
        kill(watchdog, SIGTERM);
#endif
    execve("/init.android", argv, envp);
    return 1;
}
