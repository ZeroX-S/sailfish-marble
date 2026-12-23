#define _GNU_SOURCE
#define __user
#include <linux/msm_kgsl.h>

#include <fcntl.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(void)
{
    struct kgsl_devinfo info = {0};
    struct kgsl_device_getproperty property = {
        .type = KGSL_PROP_DEVICE_INFO,
        .value = &info,
        .sizebytes = sizeof(info),
    };

    int fd = open("/dev/kgsl-3d0", O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        perror("open /dev/kgsl-3d0");
        return 1;
    }
    int status = ioctl(fd, IOCTL_KGSL_DEVICE_GETPROPERTY, &property);
    if (status < 0)
        perror("KGSL_PROP_DEVICE_INFO");
    close(fd);
    if (status < 0)
        return 1;
    if (info.chip_id != 0x07030002 || !info.mmu_enabled || !info.gmem_sizebytes) {
        fprintf(stderr, "Unexpected KGSL device: chip=0x%08x mmu=%u gmem=%zu\n",
                info.chip_id, info.mmu_enabled, (size_t)info.gmem_sizebytes);
        return 1;
    }
    printf("marble_kgsl_device=ready|chip_id=0x%08x|mmu=%u|gmem=%zu\n",
           info.chip_id, info.mmu_enabled, (size_t)info.gmem_sizebytes);
    return 0;
}
