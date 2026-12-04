#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

/* Only these constants and validated return codes can reach the journal. */
static void numeric(const char *label, const char *p)
{
    char *end;
    errno = 0;
    long value = strtol(p, &end, 10);
    if (end != p && !errno && value >= INT_MIN && value <= INT_MAX &&
        (*end == 0 || *end == '.' || *end == ','))
        printf("%s=%ld\n", label, value);
}

static void record(const char *m)
{
    static const char open_error[] = "[gf_hal_open] exit. err=";
    static const char *const firmware[] = {
        "[gf_ca_open_session] Loading /vendor/firmware_mnt/image/gfmar failed: ret=",
        "[gf_ca_open_session] Loading /firmware/image/gfmar failed: ret="
    };
    if (!strcmp(m, "[gf_hal_open] enter")) puts("gf_hal_open entered");
    else if (!strcmp(m, "[gf_hal_open] exit")) puts("gf_hal_open=0");
    else if (!strncmp(m, open_error, sizeof(open_error)-1)) {
        const char *error = strstr(m, ", errno=");
        if (error) numeric("gf_hal_open", error + 8);
    } else if (!strcmp(m, "[gf_hal_device_open] exit")) puts("Goodix device and uinput initialized");
    else if (!strcmp(m, "[gf_ca_open_session] enter")) puts("Goodix CA session entered");
    else if (!strcmp(m, "[gf_ca_open_session] Loading gfmar Succeed.")) puts("QSEECom_start_app(gfmar)=0");
    else if (strstr(m, "HIDL return status not checked")) puts("unchecked HIDL transport status");
    else if (strstr(m, "Failed to register") || strstr(m, "Could not register")) puts("vendor HIDL registration failed");
    else if (!strcmp(m, "QSEECom_start_app failed") || strstr(m, "Loading keymaster app failed")) puts("QTI keymaster TA load failed");
    else if (strstr(m, "VINTF manifest")) puts("HIDL manifest lookup failed");
    else if (strstr(m, "SELinux")) puts("SELinux runtime error");
    else if (strstr(m, "qseecom listener services process entry")) puts("qseecomd entered");
    else if (strstr(m, "qseecom listener service threads starting")) puts("qseecomd starting listener threads");
    else if (strstr(m, "Register listener ioctl failed")) puts("QSEE listener registration ioctl failed");
    else if (strstr(m, "capset") && strstr(m, "fail")) puts("qseecomd capability setup failed");
    else if (strstr(m, "RPMB_INIT failed")) puts("qseecomd RPMB_INIT failed");
    else if (strstr(m, "SSD_INIT failed")) puts("qseecomd SSD_INIT failed");
    else if (strstr(m, "permission reset failed")) puts("qseecomd privilege transition failed");
    else if (strstr(m, "keymaster start fail")) puts("keymaster TA start failed");
    else if (strstr(m, "get key success")) puts("keymaster retrieval succeeded");
    else if (strstr(m, "dlopen failed") && strstr(m, "libsecureui.so")) puts("qseecomd optional libsecureui.so unavailable");
    else if (strstr(m, "CANNOT LINK EXECUTABLE") || strstr(m, "cannot locate symbol") ||
             strstr(m, "dlopen failed")) puts("vendor loader error");
    else {
        for (size_t i = 0; i < sizeof(firmware)/sizeof(firmware[0]); i++) {
            size_t n = strlen(firmware[i]);
            if (!strncmp(m, firmware[i], n)) {
                numeric(i ? "QSEECom_start_app(gfmar) fallback ret" : "QSEECom_start_app(gfmar) primary ret", m+n);
                const char *e = strstr(m+n, ", errno=");
                if (e) numeric("QSEECom_start_app errno", e+8);
            }
        }
    }
}

int main(int argc, char **argv)
{
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    if (argc != 2 || strlen(argv[1]) >= sizeof(addr.sun_path)) return 2;
    strcpy(addr.sun_path, argv[1]);
    int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0 || bind(fd, (struct sockaddr *)&addr, sizeof(addr)) || chmod(argv[1], 0666)) return 1;
    setvbuf(stdout, NULL, _IOLBF, 0);
    for (;;) {
        char buf[4096];
        ssize_t n = recv(fd, buf, sizeof(buf)-1, 0);
        if (n < 0) { if (errno == EINTR) continue; return 1; }
        if (n <= 13) continue;
        buf[n] = 0;
        const char *tag_end = memchr(buf+12, 0, n-12);
        if (tag_end) record(tag_end+1);
        explicit_bzero(buf, sizeof(buf));
    }
}
