/* Focus the kiosk's visible application through the QEMU-only Weston test seat. */
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <string.h>
#include <stdio.h>
int main(int argc, char **argv)
{
    const struct sockaddr_un address = {.sun_family=AF_UNIX, .sun_path="/run/display/marble-preview-input.sock"};
    int fd = socket(AF_UNIX, SOCK_DGRAM, 0);
    if (fd < 0 || connect(fd, (const struct sockaddr *)&address, sizeof(address))) return 1;
    const int shutter = argc == 2 && strcmp(argv[1], "--shutter") == 0;
    int x = shutter ? 240 : 40, y = shutter ? 554 : 280;
    if (argc == 3 && (sscanf(argv[1], "%d", &x) != 1 || sscanf(argv[2], "%d", &y) != 1)) return 2;
    char press[32], release[32];
    snprintf(press, sizeof(press), "1 %03d %03d", x, y);
    snprintf(release, sizeof(release), "0 %03d %03d", x, y);
    if (argc == 2 && !strcmp(argv[1], "--snap")) {
        if (write(fd, "camera-down", 11) != 11) return 1;
        usleep(120000);
        return write(fd, "camera-up", 9) != 9;
    }
    if (write(fd, press, strlen(press)) != (ssize_t)strlen(press)) return 1;
    usleep(120000);
    return write(fd, release, strlen(release)) != (ssize_t)strlen(release);
}
