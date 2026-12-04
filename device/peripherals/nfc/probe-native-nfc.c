#define _DEFAULT_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define NFC_SET_PWR _IOW(0xe9, 0x01, unsigned int)
#define NFC_GET_IRQ_STATE _IO(0xe9, 0x06)
#define NFCC_GET_INFO _IOW(0xe9, 0x09, unsigned int)

struct nci_packet {
    uint8_t header[3];
    uint8_t payload[255];
};

static int receive_packet(int fd, struct nci_packet *packet)
{
    for (unsigned int attempt = 0; attempt < 150; ++attempt) {
        int ready = ioctl(fd, NFC_GET_IRQ_STATE);
        if (ready < 0)
            return -1;
        if (ready) {
            if (read(fd, packet->header, sizeof(packet->header)) != sizeof(packet->header)) {
                errno = EPROTO;
                return -1;
            }
            unsigned int length = packet->header[2];
            if (length && read(fd, packet->payload, length) != (ssize_t)length) {
                errno = EPROTO;
                return -1;
            }
            return 0;
        }
        usleep(10000);
    }
    errno = ETIMEDOUT;
    return -1;
}

static int send_command(int fd, const uint8_t *command, size_t length)
{
    for (unsigned int attempt = 0; attempt < 3; ++attempt) {
        ssize_t count = write(fd, command, length);
        if (count == (ssize_t)length)
            return 0;
        if (count >= 0) {
            errno = EPROTO;
            return -1;
        }
        if (errno != ENOTCONN && errno != EAGAIN)
            return -1;
        usleep(20000);
    }
    return -1;
}

static int initialize_controller(int fd)
{
    const uint8_t reset[] = {0x20, 0x00, 0x01, 0x00};
    const uint8_t init[] = {0x20, 0x01, 0x02, 0x00, 0x00};
    struct nci_packet packet;

    if (send_command(fd, reset, sizeof(reset)) < 0) {
        perror("write NCI CORE_RESET");
        return -1;
    }
    if (receive_packet(fd, &packet) < 0)
        return -1;
    if (packet.header[0] != 0x40 || packet.header[1] != 0 ||
        packet.header[2] != 1 || packet.payload[0] != 0) {
        errno = EPROTO;
        return -1;
    }

    if (receive_packet(fd, &packet) < 0)
        return -1;
    if (packet.header[0] != 0x60 || packet.header[1] != 0 ||
        packet.header[2] < 6 || (packet.payload[2] >> 4) != 2) {
        errno = EPROTO;
        return -1;
    }
    unsigned int version = packet.payload[2];
    unsigned int length = packet.header[2];
    unsigned int rom = packet.payload[length - 3];
    unsigned int major = packet.payload[length - 2];
    unsigned int minor = packet.payload[length - 1];

    if (send_command(fd, init, sizeof(init)) < 0 || receive_packet(fd, &packet) < 0)
        return -1;
    if (packet.header[0] != 0x40 || packet.header[1] != 1 ||
        packet.header[2] < 1 || packet.payload[0] != 0) {
        errno = EPROTO;
        return -1;
    }

    printf("marble_native_nfc=ready|nci=%u.%u|rom=%u|firmware=%u.%u|core_init=passed\n",
           version >> 4, version & 0xf, rom, major, minor);
    return 0;
}

static int command_status(int fd, const uint8_t *command, size_t length)
{
    struct nci_packet packet;

    if (send_command(fd, command, length) < 0 || receive_packet(fd, &packet) < 0)
        return -1;
    if (packet.header[0] != (uint8_t)(command[0] + 0x20) ||
        packet.header[1] != command[1] || packet.header[2] < 1) {
        errno = EPROTO;
        return -1;
    }
    return packet.payload[0];
}

static int probe_nfca_poll(int fd, bool set_power_state)
{
    const uint8_t screen_on[] = {0x20, 0x09, 0x01, 0x00};
    const uint8_t map_type2[] = {0x21, 0x00, 0x04, 0x01, 0x02, 0x01, 0x01};
    const uint8_t poll_a[] = {0x21, 0x03, 0x03, 0x01, 0x00, 0x01};

    if (set_power_state) {
        int status = command_status(fd, screen_on, sizeof(screen_on));
        printf("marble_native_nfc=screen-power|status=%d\n", status);
        if (status != 0)
            return 1;
    }
    int status = command_status(fd, map_type2, sizeof(map_type2));
    printf("marble_native_nfc=type2-map|status=%d\n", status);
    if (status != 0)
        return 1;
    status = command_status(fd, poll_a, sizeof(poll_a));
    printf("marble_native_nfc=rf-discovery|tech=nfc-a|status=%d\n", status);
    return status != 0;
}

int main(int argc, char **argv)
{
    bool poll_a = argc == 2 && strcmp(argv[1], "--poll-a") == 0;
    bool power_state = argc == 2 && strcmp(argv[1], "--poll-a-screen-on") == 0;
    if (argc != 1 && !poll_a && !power_state) {
        fprintf(stderr, "usage: %s [--poll-a|--poll-a-screen-on]\n", argv[0]);
        return 2;
    }

    int fd = open("/dev/nq-nci", O_RDWR | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW);
    if (fd < 0) {
        perror("open NXP NFC controller");
        return 1;
    }

    int info = ioctl(fd, NFCC_GET_INFO, 0);
    if (info >= 0)
        printf("marble_native_nfc=driver-probed|chip=0x%02x|rom=%u|firmware=%u.%u\n",
               info & 0xff, (info >> 8) & 0xff, (info >> 16) & 0xff, (info >> 24) & 0xff);

    int result = 0;
    if (ioctl(fd, NFC_SET_PWR, 0) < 0 || ioctl(fd, NFC_SET_PWR, 1) < 0) {
        perror("cycle NFC controller power");
        result = 1;
    } else {
        usleep(100000);
        if (initialize_controller(fd) < 0) {
            perror("initialize NFC controller");
            result = 1;
        } else if (poll_a || power_state) {
            result = probe_nfca_poll(fd, power_state);
        }
    }
    if (ioctl(fd, NFC_SET_PWR, 0) < 0) {
        perror("power off NFC controller");
        result = 1;
    }
    close(fd);
    return result;
}
