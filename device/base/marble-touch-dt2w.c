/* Xiaomi touch UAPI from kernel/xiaomi/sm8450/include/uapi/linux/xiaomi_touch.h. */
#define _POSIX_C_SOURCE 200809L

#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

enum { TOUCH_MODE_DOUBLETAP_GESTURE = 1 };

struct touch_mode_request {
    int32_t mode;
    int32_t value;
};

#define TOUCH_IOC_SET_CUR_VALUE _IOW('T', 0, struct touch_mode_request)
#define TOUCH_IOC_GET_CUR_VALUE _IOR('T', 1, struct touch_mode_request)

_Static_assert(sizeof(struct touch_mode_request) == 8, "Xiaomi touch ABI");

int main(int argc, char *argv[])
{
    const char *device = "/dev/xiaomi-touch";

    if (argc != 2 || (strcmp(argv[1], "enable") && strcmp(argv[1], "disable"))) {
        fprintf(stderr, "Usage: %s enable|disable\n", argv[0]);
        return 2;
    }

    const int32_t value = strcmp(argv[1], "enable") == 0;
    struct touch_mode_request request = { TOUCH_MODE_DOUBLETAP_GESTURE, value };
    int fd = open(device, O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        perror(device);
        return 1;
    }

    int result = 1;
    if (ioctl(fd, TOUCH_IOC_SET_CUR_VALUE, &request) != 0) {
        perror("TOUCH_IOC_SET_CUR_VALUE");
    } else if (ioctl(fd, TOUCH_IOC_GET_CUR_VALUE, &request) != 0) {
        perror("TOUCH_IOC_GET_CUR_VALUE");
    } else if (request.value != value) {
        fprintf(stderr, "%s: double-tap mode readback did not match request\n", device);
    } else {
        result = 0;
    }
    close(fd);
    return result;
}
