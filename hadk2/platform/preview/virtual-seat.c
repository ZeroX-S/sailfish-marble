#include <linux/input-event-codes.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#include <libweston/libweston.h>
#include "backend.h"
#include "libweston-internal.h"

struct preview_seat {
    struct weston_seat seat;
    struct wl_listener destroy;
    struct wl_event_source *source;
    struct sockaddr_un address;
    struct weston_touch_device *touch;
    bool pressed;
    int socket;
};

static int input_ready(int fd, uint32_t mask, void *data)
{
    (void)mask;
    struct preview_seat *preview = data;
    char buffer[48];
    ssize_t length = recv(fd, buffer, sizeof(buffer) - 1, 0);
    if (length < 1)
        return 0;
    buffer[length] = '\0';

    int action, x, y;
    char unparsed;
    if (sscanf(buffer, "%d %d %d %c", &action, &x, &y, &unparsed) != 3 ||
        action < 0 || action > 2 || x < 0 || x >= 540 || y < 0 || y >= 1080)
        return 0;

    struct timespec timestamp;
    if (clock_gettime(CLOCK_MONOTONIC, &timestamp) != 0)
        return 0;

    if (preview->touch) {
        if (action == 1 && !preview->pressed) {
            notify_touch(preview->touch, &timestamp, 0, x, y, WL_TOUCH_DOWN);
            preview->pressed = true;
        } else if (action == 2 && preview->pressed) {
            notify_touch(preview->touch, &timestamp, 0, x, y, WL_TOUCH_MOTION);
        } else if (action == 0 && preview->pressed) {
            notify_touch(preview->touch, &timestamp, 0, 0, 0, WL_TOUCH_UP);
            preview->pressed = false;
        } else {
            return 0;
        }
        notify_touch_frame(preview->touch);
        return 0;
    }

    notify_motion_absolute(&preview->seat, &timestamp, x, y);
    if (action == 1 && !preview->pressed) {
        notify_button(&preview->seat, &timestamp, BTN_LEFT, WL_POINTER_BUTTON_STATE_PRESSED);
        preview->pressed = true;
    } else if (action == 0 && preview->pressed) {
        notify_button(&preview->seat, &timestamp, BTN_LEFT, WL_POINTER_BUTTON_STATE_RELEASED);
        preview->pressed = false;
    }
    notify_pointer_frame(&preview->seat);
    return 0;
}

static void destroy_seat(struct wl_listener *listener, void *data)
{
    (void)data;
    struct preview_seat *preview = wl_container_of(listener, preview, destroy);
    wl_list_remove(&preview->destroy.link);
    wl_event_source_remove(preview->source);
    close(preview->socket);
    unlink(preview->address.sun_path);
    if (preview->touch)
        weston_touch_device_destroy(preview->touch);
    weston_seat_release(&preview->seat);
    free(preview);
}

WL_EXPORT int wet_module_init(struct weston_compositor *compositor, int *argc, char *argv[])
{
    (void)argc;
    (void)argv;
    const char *runtime = getenv("XDG_RUNTIME_DIR");
    const char *touch = getenv("MARBLE_PREVIEW_TOUCH");
    if (runtime == NULL)
        return -1;

    struct preview_seat *preview = calloc(1, sizeof(*preview));
    if (preview == NULL)
        return -1;
    preview->address.sun_family = AF_UNIX;
    int length = snprintf(preview->address.sun_path, sizeof(preview->address.sun_path),
                          "%s/marble-preview-input.sock", runtime);
    if (length < 0 || (size_t)length >= sizeof(preview->address.sun_path))
        goto fail;
    preview->socket = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
    if (preview->socket < 0)
        goto fail;
    if (bind(preview->socket, (struct sockaddr *)&preview->address,
             offsetof(struct sockaddr_un, sun_path) + length + 1) != 0)
        goto close_socket;
    if (chmod(preview->address.sun_path, 0600) != 0)
        goto remove_socket;

    weston_seat_init(&preview->seat, compositor, "marble-preview");
    if (weston_seat_init_pointer(&preview->seat) < 0 ||
        weston_seat_init_keyboard(&preview->seat, NULL) < 0)
        goto release_seat;
    if (touch && strcmp(touch, "1") == 0) {
        if (weston_seat_init_touch(&preview->seat) < 0)
            goto release_seat;
        preview->touch = weston_touch_create_touch_device(preview->seat.touch_state,
                                                          "marble-preview-touch", NULL, NULL);
        if (!preview->touch)
            goto release_seat;
    }
    preview->source = wl_event_loop_add_fd(wl_display_get_event_loop(compositor->wl_display),
                                           preview->socket, WL_EVENT_READABLE, input_ready, preview);
    if (preview->source == NULL)
        goto release_seat;
    preview->destroy.notify = destroy_seat;
    if (!weston_compositor_add_destroy_listener_once(compositor, &preview->destroy, destroy_seat)) {
        wl_event_source_remove(preview->source);
        goto release_seat;
    }
    return 0;

release_seat:
    if (preview->touch)
        weston_touch_device_destroy(preview->touch);
    weston_seat_release(&preview->seat);
remove_socket:
    unlink(preview->address.sun_path);
close_socket:
    close(preview->socket);
fail:
    free(preview);
    return -1;
}
