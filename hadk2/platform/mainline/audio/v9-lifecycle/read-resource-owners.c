/* SPDX-License-Identifier: GPL-2.0-only */
/* Metadata queries only; no line requests, value reads, or direction changes. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <linux/gpio.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(void)
{
    const unsigned int pins[] = {1, 52, 63, 88, 120};
    struct gpiochip_info chip = {0};
    char path[64];
    int descriptor = -1;
    unsigned int index;

    for (index = 0; index < 64; index++) {
        snprintf(path, sizeof(path), "/dev/gpiochip%u", index);
        descriptor = open(path, O_RDONLY | O_CLOEXEC);
        if (descriptor < 0)
            continue;
        if (!ioctl(descriptor, GPIO_GET_CHIPINFO_IOCTL, &chip) &&
            !strcmp(chip.label, "f100000.pinctrl") && chip.lines == 211)
            break;
        close(descriptor);
        descriptor = -1;
    }
    if (descriptor < 0)
        return 1;
    printf("chip=%s|label=%s|lines=%u\n", chip.name, chip.label, chip.lines);
    for (index = 0; index < sizeof(pins) / sizeof(pins[0]); index++) {
        struct gpio_v2_line_info info = {.offset = pins[index]};
        int output = pins[index] == 1 || pins[index] == 52 || pins[index] == 120;
        if (ioctl(descriptor, GPIO_V2_GET_LINEINFO_IOCTL, &info)) {
            close(descriptor);
            return 1;
        }
        printf("offset=%u|name=%s|consumer=%s|flags=%llx|used=%u|input=%u|output=%u|active_low=%u\n",
               info.offset, info.name, info.consumer, (unsigned long long)info.flags,
               !!(info.flags & GPIO_V2_LINE_FLAG_USED),
               !!(info.flags & GPIO_V2_LINE_FLAG_INPUT),
               !!(info.flags & GPIO_V2_LINE_FLAG_OUTPUT),
               !!(info.flags & GPIO_V2_LINE_FLAG_ACTIVE_LOW));
        if (!(info.flags & GPIO_V2_LINE_FLAG_USED) ||
            !(info.flags & (output ? GPIO_V2_LINE_FLAG_OUTPUT : GPIO_V2_LINE_FLAG_INPUT)) ||
            (info.flags & GPIO_V2_LINE_FLAG_ACTIVE_LOW)) {
            close(descriptor);
            return 1;
        }
    }
    close(descriptor);
    puts("V9_GPIO_owners=ready|ioctls=chipinfo,lineinfo-only|line_requests=0|GPIO_writes=0");
    return 0;
}
