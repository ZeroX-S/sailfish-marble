// Run inside the QEMU shadow chroot with a harmless UIO stand-in.
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>

static int only_uio(void)
{
    DIR *dev = opendir("/dev");
    if (!dev)
        return 0;
    struct dirent *entry;
    unsigned devices = 0;
    while ((entry = readdir(dev)) != NULL) {
        if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, ".."))
            continue;
        if (strcmp(entry->d_name, "qcom_rmtfs_uio1")) {
            closedir(dev);
            return 0;
        }
        ++devices;
    }
    closedir(dev);
    return devices == 1;
}

int main(void)
{
    struct stat st;
    struct statvfs fs;
    const char *const readonly[] = {"/", "/efs", "/proc", "/sys"};
    for (unsigned i = 0; i < sizeof(readonly) / sizeof(*readonly); ++i) {
        if (statvfs(readonly[i], &fs) || !(fs.f_flag & ST_RDONLY)) {
            fprintf(stderr, "expected read-only mount: %s\n", readonly[i]);
            return 1;
        }
    }

    if (getpid() != 1 || !only_uio() || !stat("/etc/sailfish-release", &st) ||
        !stat("/proc/1/root/etc/sailfish-release", &st) ||
        !stat("/proc/1/root/dev/sda", &st) || stat("/proc/1/status", &st) ||
        stat("/dev/qcom_rmtfs_uio1", &st) || !S_ISCHR(st.st_mode) ||
        access("/efs/modem_fs1", R_OK))
        return 2;

    int fd = open("/dev/qcom_rmtfs_uio1", O_RDWR);
    if (fd < 0)
        return 3;
    close(fd);
    fd = open("/efs/modem_fs1", O_WRONLY);
    if (fd >= 0 || (errno != EROFS && errno != EACCES))
        return 4;
    puts("P3_QEMU_JAIL_PASS /dev=only-UIO /efs=ro /proc=private,ro /sys=ro");
    return 0;
}
