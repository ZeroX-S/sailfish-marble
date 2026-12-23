// SPDX-License-Identifier: GPL-2.0-only
#include <fcntl.h>
#include <linux/mount.h>
#include <stdio.h>
#include <sys/syscall.h>
#include <unistd.h>

int main(void)
{
    const struct mount_attr attr = { .attr_set = MOUNT_ATTR_RDONLY };
    const char policy[] =
        "/apex/com.android.media.swcodec/etc/seccomp_policy/mediaswcodec.policy";
    if (syscall(SYS_mount_setattr, AT_FDCWD, policy, 0, &attr, sizeof(attr)) < 0) {
        perror("set software codec policy mount read-only");
        return 1;
    }
    return 0;
}
