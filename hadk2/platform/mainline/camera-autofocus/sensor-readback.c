/* SPDX-License-Identifier: GPL-2.0-only */
#include <errno.h>
#include <fcntl.h>
#include <linux/i2c-dev.h>
#include <linux/i2c.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

/* Read-only diagnostics for the verified Marble main sensor. */
int main(void)
{
    char name[256] = {0};
    FILE *identity = fopen("/sys/bus/i2c/devices/4-0010/name", "r");
    if (!identity || !fgets(name, sizeof name, identity)) return 1;
    fclose(identity);
    if (strcmp(name, "ov64b40\n")) return 1;
    int bus = open("/dev/i2c-4", O_RDWR | O_CLOEXEC);
    if (bus < 0) return 1;
    const unsigned short registers[] = {0x0100, 0x3019, 0x4308, 0x4300, 0x4301,
        0x4302, 0x4303, 0x4304, 0x4305, 0x4306, 0x4307};
    for (unsigned int i = 0; i < sizeof registers / sizeof *registers; i++) {
        unsigned char address[2] = {registers[i] >> 8, registers[i] & 255}, value = 0;
        struct i2c_msg messages[] = {
            {.addr = 0x10, .len = 2, .buf = address},
            {.addr = 0x10, .flags = I2C_M_RD, .len = 1, .buf = &value},
        };
        struct i2c_rdwr_ioctl_data transfer = {.msgs = messages, .nmsgs = 2};
        int result;
        do { result = ioctl(bus, I2C_RDWR, &transfer); } while (result < 0 && errno == EINTR);
        if (result != 2) { perror("sensor_readback_i2c"); close(bus); return 1; }
        printf("main_sensor_register=0x%04x|value=0x%02x\n", registers[i], value);
    }
    close(bus);
    return 0;
}
