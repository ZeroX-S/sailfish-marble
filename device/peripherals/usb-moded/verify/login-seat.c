// QEMU has no VT. Register a real local login1 desktop session on seat0.
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

typedef struct sd_bus sd_bus;
typedef struct sd_bus_message sd_bus_message;
typedef struct {
    const char *name;
    const char *message;
    int need_free;
} sd_bus_error;

int sd_bus_open_system(sd_bus **bus);
int sd_bus_call_method(sd_bus *bus, const char *destination, const char *path,
                       const char *interface, const char *member, sd_bus_error *error,
                       sd_bus_message **reply, const char *types, ...);
int sd_bus_message_read(sd_bus_message *message, const char *types, ...);

int main(void)
{
    sd_bus *bus;
    sd_bus_message *reply;
    sd_bus_error error = {0};
    const char *session;
    if (sd_bus_open_system(&bus) < 0)
        return 1;
    if (sd_bus_call_method(bus, "org.freedesktop.login1", "/org/freedesktop/login1",
                           "org.freedesktop.login1.Manager", "CreateSession", &error,
                           &reply, "uusssssussbssa(sv)", (uint32_t)100000,
                           (uint32_t)getpid(), "marble-usb-qemu", "wayland", "user",
                           "", "seat0", (uint32_t)0, "", "", 0, "", "", 0) < 0) {
        fprintf(stderr, "CreateSession: %s\n", error.message);
        return 1;
    }
    if (sd_bus_message_read(reply, "s", &session) < 0)
        return 1;
    printf("QEMU login1 seat0 session %s\n", session);
    fflush(stdout);
    for (;;)
        pause();
}
