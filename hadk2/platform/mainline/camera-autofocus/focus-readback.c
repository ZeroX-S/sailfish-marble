/* SPDX-License-Identifier: GPL-2.0-only */
#include <errno.h>
#include <fcntl.h>
#include <linux/i2c-dev.h>
#include <linux/i2c.h>
#include <linux/videodev2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

/* Read only. The caller must have a live main-camera preview and verify the
 * matching sysfs lens name before invoking this against its subdevice node.
 */
int main(int argc, char **argv)
{
    if ((argc != 2 && argc != 3) || strncmp(argv[1], "/dev/v4l-subdev", 15) || !argv[1][15])
        return 2;
    char *end;
    long number = strtol(argv[1] + 15, &end, 10);
    if (*end || number < 0 || number > 255)
        return 2;
    int expected = -1;
    if (argc == 3) {
        long value = strtol(argv[2], &end, 10);
        if (!*argv[2] || *end || value < 0 || value > 1023)
            return 2;
        expected = value;
    }
    char path[128], name[64] = {0};
    snprintf(path, sizeof path, "/sys/class/video4linux/v4l-subdev%ld/name", number);
    FILE *identity = fopen(path, "r");
    if (!identity || !fgets(name, sizeof name, identity))
        return 1;
    fclose(identity);
    if (strcmp(name, "dw9768 4-000c\n"))
        return 1;
    int lens = open(argv[1], O_RDWR | O_CLOEXEC);
    int bus = open("/dev/i2c-4", O_RDWR | O_CLOEXEC);
    if (lens < 0 || bus < 0) {
        perror("focus_readback_open");
        return 1;
    }
    struct v4l2_queryctrl query = {.id = V4L2_CID_FOCUS_ABSOLUTE};
    struct v4l2_control control = {.id = V4L2_CID_FOCUS_ABSOLUTE};
    if (ioctl(lens, VIDIOC_QUERYCTRL, &query) || query.minimum != 0 || query.maximum != 1023 ||
        ioctl(lens, VIDIOC_G_CTRL, &control))
        return 1;
    unsigned char reg = 3, data[2] = {0};
    struct i2c_msg messages[] = {
        {.addr = 0x0c, .len = 1, .buf = &reg},
        {.addr = 0x0c, .flags = I2C_M_RD, .len = 2, .buf = data},
    };
    struct i2c_rdwr_ioctl_data transfer = {.msgs = messages, .nmsgs = 2};
    int rc;
    do { rc = ioctl(bus, I2C_RDWR, &transfer); } while (rc < 0 && errno == EINTR);
    if (rc != 2) {
        perror("focus_readback_i2c");
        return 1;
    }
    int actual = ((data[0] & 3) << 8) | data[1];
    close(bus);
    close(lens);
    if (actual != control.value || (expected >= 0 && actual != expected)) {
        fprintf(stderr, "focus_readback=blocked|control=%d|hardware_dac=%d|expected=%d\n", control.value, actual, expected);
        return 1;
    }
    printf("focus_readback=ready|control=%d|hardware_dac=%d|expected=%d\n", control.value, actual, expected);
    return 0;
}
