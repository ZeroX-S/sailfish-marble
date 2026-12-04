#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <linux/android/binder.h>
#include <linux/android/binderfs.h>
#include <linux/capability.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>
#include <bluetooth/bluetooth.h>
#include <bluetooth/hci.h>

static int make_binder_nodes(const char *directory)
{
    static const char *const names[] = {"binder", "hwbinder", "vndbinder"};
    int dir = open(directory, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    if (dir < 0)
        return -1;
    int fd = openat(dir, "binder-control", O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    int result = -1;
    if (fd >= 0) {
        result = 0;
        for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); ++i) {
            struct stat st;
            if (fstatat(dir, names[i], &st, AT_SYMLINK_NOFOLLOW) == 0) {
                if (S_ISCHR(st.st_mode))
                    continue;
                errno = ENODEV;
                result = -1;
                break;
            }
            struct binderfs_device node = {0};
            strcpy(node.name, names[i]);
            if (errno != ENOENT || ioctl(fd, BINDER_CTL_ADD, &node) < 0) {
                result = -1;
                break;
            }
        }
    }
    int saved = errno;
    if (fd >= 0)
        close(fd);
    close(dir);
    errno = saved;
    return result;
}

static int verify_binder(const char *path)
{
    struct binder_version version = {0};
    int fd = open(path, O_RDWR | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0)
        return -1;
    if (ioctl(fd, BINDER_VERSION, &version) < 0) {
        int saved = errno;
        close(fd);
        errno = saved;
        return -1;
    }
    close(fd);
    if (version.protocol_version != BINDER_CURRENT_PROTOCOL_VERSION) {
        errno = EPROTONOSUPPORT;
        return -1;
    }
    return 0;
}

static int enter_android(const char *root, bool sensors)
{
    static const char *linker = "/system/bin/bootstrap/linker64";
    char *const sensor_argv[] = {(char *)linker, "/vendor/bin/sscrpcd", "sensorspd", NULL};
    char *const bt_argv[] = {(char *)linker,
        "/vendor/bin/hw/android.hardware.bluetooth@1.0-service-qti", NULL};
    char *const environment[] = {
        "PATH=/system/bin:/vendor/bin",
        "ANDROID_ROOT=/system",
        "ANDROID_DATA=/data",
        "LD_LIBRARY_PATH=/vendor/lib64:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64",
        "ADSP_LIBRARY_PATH=/vendor/lib/rfsa/adsp;/vendor/dsp;/vendor/dsp/ssc",
        NULL
    };
    struct __user_cap_header_struct header = {_LINUX_CAPABILITY_VERSION_3, 0};
    struct __user_cap_data_struct empty[_LINUX_CAPABILITY_U32S_3] = {{0}};
    if (chroot(root) < 0 || chdir("/") < 0 || setgroups(0, NULL) < 0)
        return -1;

    for (unsigned long capability = 0; ; ++capability) {
        if (prctl(PR_CAPBSET_READ, capability, 0UL, 0UL, 0UL) < 0) {
            if (errno == EINVAL)
                break;
            return -1;
        }
        if (prctl(PR_CAPBSET_DROP, capability, 0UL, 0UL, 0UL) < 0)
            return -1;
    }
    if (prctl(PR_SET_NO_NEW_PRIVS, 1UL, 0UL, 0UL, 0UL) < 0 ||
            syscall(SYS_capset, &header, empty) < 0)
        return -1;
    umask(0077);
    execve(linker, sensors ? sensor_argv : bt_argv, environment);
    return -1;
}

static int hci_ready(void)
{
    struct hci_dev_info controller = {.dev_id = 0};
    const bdaddr_t zero = {{0}};
    int fd = socket(AF_BLUETOOTH, SOCK_RAW | SOCK_CLOEXEC, BTPROTO_HCI);
    if (fd < 0)
        return -1;
    int result = ioctl(fd, HCIGETDEVINFO, &controller);
    close(fd);
    if (result < 0)
        return -1;
    return memcmp(&controller.bdaddr, &zero, sizeof(zero)) ? 0 : 1;
}

static volatile sig_atomic_t timeout_group;
static volatile sig_atomic_t timed_out;

static void timer_expired(int signal_number)
{
    (void)signal_number;
    timed_out = 1;
    (void)kill(-timeout_group, SIGKILL);
}

static int bounded_command(unsigned int seconds, char **argv)
{
    struct sigaction action = {.sa_handler = timer_expired};
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGALRM, &action, NULL) < 0)
        return 125;
    pid_t child = fork();
    if (child < 0)
        return 125;
    if (child == 0) {
        if (setpgid(0, 0) < 0)
            _exit(125);
        execv(argv[0], argv);
        _exit(126);
    }

    (void)setpgid(child, child);
    timeout_group = child;
    alarm(seconds);
    int status;
    pid_t result;
    do {
        result = waitpid(child, &status, 0);
    } while (result < 0 && errno == EINTR);
    alarm(0);
    if (timed_out)
        return 124;
    if (result < 0)
        return 125;
    return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
}

int main(int argc, char **argv)
{
    int result;
    if (argc == 3 && strcmp(argv[1], "binder-create") == 0)
        result = make_binder_nodes(argv[2]);
    else if (argc == 3 && strcmp(argv[1], "binder-verify") == 0)
        result = verify_binder(argv[2]);
    else if (argc == 3 && strcmp(argv[1], "bluetooth") == 0)
        result = enter_android(argv[2], false);
    else if (argc == 3 && strcmp(argv[1], "sensors") == 0)
        result = enter_android(argv[2], true);
    else if (argc == 2 && strcmp(argv[1], "hci-ready") == 0)
        return hci_ready() != 0;
    else if (argc >= 4 && strcmp(argv[1], "timeout") == 0) {
        char *end;
        unsigned long seconds = strtoul(argv[2], &end, 10);
        if (end == argv[2] || *end || seconds < 1 || seconds > 60)
            return 2;
        return bounded_command((unsigned int)seconds, argv + 3);
    } else
        return 2;
    if (result < 0)
        perror(argv[1]);
    return result < 0;
}
