/* SPDX-License-Identifier: GPL-2.0-only */
#include <fcntl.h>
#include <linux/videodev2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

/* Bounded regression helper; never installed as an application. */
int main(int argc, char **argv)
{
    if (argc != 3 || strncmp(argv[1], "/dev/v4l-subdev", 15) || !argv[1][15])
        return 2;
    char *end;
    long node = strtol(argv[1] + 15, &end, 10);
    if (*end || node < 0 || node > 255)
        return 2;
    char path[128], name[64] = {0};
    snprintf(path, sizeof path, "/sys/class/video4linux/v4l-subdev%ld/name", node);
    FILE *identity = fopen(path, "r");
    if (!identity || !fgets(name, sizeof name, identity))
        return 1;
    fclose(identity);
    if (strcmp(name, "ov64b40 4-0010\n"))
        return 1;
    int fd = open(argv[1], O_RDWR | O_CLOEXEC);
    struct v4l2_queryctrl query = {.id = V4L2_CID_TEST_PATTERN};
    struct v4l2_control control = {.id = V4L2_CID_TEST_PATTERN};
    if (fd < 0 || ioctl(fd, VIDIOC_QUERYCTRL, &query) || query.minimum != 0 || query.maximum != 1)
        return 1;
    if (strcmp(argv[2], "get")) {
        if (strcmp(argv[2], "0") && strcmp(argv[2], "1"))
            return 2;
        control.value = argv[2][0] - '0';
        if (ioctl(fd, VIDIOC_S_CTRL, &control)) {
            perror("main_sensor_pattern_set");
            return 1;
        }
    }
    if (ioctl(fd, VIDIOC_G_CTRL, &control))
        return 1;
    close(fd);
    printf("main_sensor_pattern=%d\n", control.value);
    return 0;
}
