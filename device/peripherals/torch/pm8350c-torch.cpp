// Backend for the stock Sailfish flashlight provider and its resource policy.
#include <cerrno>
#include <fcntl.h>
#include <unistd.h>

namespace {
bool brightness(const char *path, const char *value, size_t size)
{
    int fd = open(path, O_WRONLY | O_CLOEXEC);
    if (fd < 0)
        return false;
    ssize_t written;
    do {
        written = write(fd, value, size);
    } while (written == -1 && errno == EINTR);
    int rc = close(fd);
    return written == static_cast<ssize_t>(size) && rc == 0;
}
}

bool marbleTorch(bool on)
{
    const char *left = "/sys/class/leds/led:torch_0/brightness";
    const char *right = "/sys/class/leds/led:torch_3/brightness";
    const char *sw = "/sys/class/leds/led:switch_0/brightness";
    if (on && brightness(left, "25\n", 3) && brightness(right, "25\n", 3)
           && brightness(sw, "1\n", 2))
        return true;

    // Drop the switch before clearing channel currents, including partial enables.
    bool switched = brightness(sw, "0\n", 2);
    bool clearedLeft = brightness(left, "0\n", 2);
    bool clearedRight = brightness(right, "0\n", 2);
    return !on && switched && clearedLeft && clearedRight;
}
