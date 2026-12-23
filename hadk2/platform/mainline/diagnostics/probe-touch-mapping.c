#define _GNU_SOURCE
#include <fcntl.h>
#include <linux/input.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

static int axes(const char *path)
{
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    char name[128] = {0};
    if (fd < 0 || ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name) < 0)
        return 1;
    if (strncasecmp(name, "goodix", 6) != 0) {
        close(fd);
        return 1;
    }
    const int codes[] = {ABS_MT_POSITION_X, ABS_MT_POSITION_Y};
    printf("marble_touch_axis_device=%s\n", name);
    for (int index = 0; index < 2; ++index) {
        struct input_absinfo axis;
        if (ioctl(fd, EVIOCGABS(codes[index]), &axis) < 0) {
            close(fd);
            return 1;
        }
        printf("marble_touch_axis|axis=%c|min=%d|max=%d|units_per_mm=%d|fuzz=%d\n",
               'x' + index, axis.minimum, axis.maximum, axis.resolution, axis.fuzz);
    }
    close(fd);
    return 0;
}

static int transfer(int fd, void *buffer, size_t length, int writing)
{
    unsigned char *data = buffer;
    while (length) {
        ssize_t count = writing ? write(fd, data, length) : read(fd, data, length);
        if (count <= 0)
            return 1;
        length -= (size_t)count;
        data += count;
    }
    return 0;
}

static int outputs(const char *path)
{
    struct sockaddr_un address = {.sun_family = AF_UNIX};
    if (strlen(path) >= sizeof(address.sun_path))
        return 1;
    strcpy(address.sun_path, path);
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    struct timeval timeout = {.tv_sec = 3};
    if (fd < 0 || setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)) < 0 ||
        connect(fd, (struct sockaddr *)&address, sizeof(address)) < 0)
        return 1;

    /* wl_display.get_registry(new_id=2), then wl_display.sync(new_id=3). */
    uint32_t registry[] = {1, (12 << 16) | 1, 2, 1, 12 << 16, 3};
    if (transfer(fd, registry, sizeof(registry), 1))
        return 1;

    uint32_t output = 0, version = 0, scale = 1;
    int32_t physical_width = 0, physical_height = 0, width = 0, height = 0, refresh = 0;
    for (;;) {
        uint32_t header[2], body[1024];
        if (transfer(fd, header, sizeof(header), 0))
            return 1;
        uint32_t sender = header[0], size = header[1] >> 16, opcode = header[1] & 65535;
        if (size < sizeof(header) || size - sizeof(header) > sizeof(body) || size % 4)
            return 1;
        uint32_t words = (size - sizeof(header)) / 4;
        if (transfer(fd, body, words * 4, 0) || (sender == 1 && opcode == 0))
            return 1;
        if (sender == 2 && opcode == 0 && words == 6 && body[1] == sizeof("wl_output") &&
            memcmp(&body[2], "wl_output", sizeof("wl_output")) == 0 && !output) {
            output = body[0];
            version = body[5] > 2 ? 2 : body[5];
        } else if (sender == 3 && opcode == 0) {
            if (!output || !version)
                return 1;
            uint32_t bind[] = {2, 36 << 16, output, sizeof("wl_output"), 0, 0, 0, version, 4,
                               1, 12 << 16, 5};
            memcpy(&bind[4], "wl_output", sizeof("wl_output"));
            if (transfer(fd, bind, sizeof(bind), 1))
                return 1;
        } else if (sender == 4 && opcode == 0 && words >= 5) {
            physical_width = (int32_t)body[2];
            physical_height = (int32_t)body[3];
        } else if (sender == 4 && opcode == 1 && words == 4 && (body[0] & 1)) {
            width = (int32_t)body[1];
            height = (int32_t)body[2];
            refresh = (int32_t)body[3];
        } else if (sender == 4 && opcode == 3 && words == 1) {
            scale = body[0];
        } else if (sender == 5 && opcode == 0) {
            close(fd);
            if (width <= 0 || height <= 0 || !scale)
                return 1;
            printf("marble_wayland_output|mode=%dx%d|physical_mm=%dx%d|scale=%u|refresh_mhz=%d\n",
                   width, height, physical_width, physical_height, scale, refresh);
            return 0;
        }
    }
}

int main(int argc, char **argv)
{
    if (argc == 3 && strcmp(argv[1], "--axes") == 0)
        return axes(argv[2]);
    if (argc == 3 && strcmp(argv[1], "--output") == 0)
        return outputs(argv[2]);
    fprintf(stderr, "Usage: %s --axes DEVICE | --output WAYLAND_SOCKET\n", argv[0]);
    return 2;
}
