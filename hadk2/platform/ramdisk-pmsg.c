#include <fcntl.h>
#include <stdint.h>
#include <string.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>

/* Android's packed pstore and logger headers on little-endian ARM64. */
struct __attribute__((packed)) pmsg_header {
    uint8_t magic;
    uint16_t length;
    uint16_t uid;
    uint16_t pid;
    uint8_t log_id;
    uint16_t tid;
    uint32_t seconds;
    uint32_t nanoseconds;
};

_Static_assert(sizeof(struct pmsg_header) == 18, "Unexpected Android pmsg header size");

int main(int argc, char **argv)
{
    static char tag[] = "SailfishMarble";
    uint8_t priority = 4; /* Android informational log entry. */
    struct timespec now;

    if (argc != 2 || strlen(argv[1]) > 768 || clock_gettime(CLOCK_REALTIME, &now) != 0)
        return 2;

    size_t text_length = strlen(argv[1]) + 1;
    struct pmsg_header header = {
        .magic = 'l',
        .length = sizeof(header) + sizeof(priority) + sizeof(tag) + text_length,
        .uid = (uint16_t)getuid(),
        .pid = (uint16_t)getpid(),
        .log_id = 0,
        .tid = (uint16_t)getpid(),
        .seconds = (uint32_t)now.tv_sec,
        .nanoseconds = (uint32_t)now.tv_nsec,
    };
    struct iovec data[] = {
        { &header, sizeof(header) },
        { &priority, sizeof(priority) },
        { tag, sizeof(tag) },
        { argv[1], text_length },
    };
    int fd = open("/dev/pmsg0", O_WRONLY | O_CLOEXEC);
    if (fd < 0)
        return 1;

    ssize_t written = writev(fd, data, sizeof(data) / sizeof(data[0]));
    close(fd);
    return written == header.length ? 0 : 1;
}
