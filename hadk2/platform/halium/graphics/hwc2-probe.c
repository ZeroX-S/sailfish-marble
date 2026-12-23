/* Exercise the stable C entry points exported by the installed libhybris. */
#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <poll.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

struct native_handle;
typedef const struct native_handle *buffer_handle;

extern void hybris_gralloc_initialize(int framebuffer);
extern void hybris_gralloc_deinitialize(void);
extern int hybris_gralloc_allocate(int width, int height, int format, int usage,
                                    buffer_handle *handle, uint32_t *stride);
extern int hybris_gralloc_lock(buffer_handle handle, int usage, int left, int top,
                                int width, int height, void **address);
extern int hybris_gralloc_unlock(buffer_handle handle);
extern int hybris_gralloc_release(buffer_handle handle, int was_allocated);

/* The selected libhwc2 ABI is documented in hybris/hwc2/hwc2_compatibility_layer.h. */
struct hwc2_compat_device;
struct hwc2_compat_display;
struct HWC2EventListener {
    void (*on_vsync)(struct HWC2EventListener *, int32_t, uint64_t, int64_t);
    void (*on_hotplug)(struct HWC2EventListener *, int32_t, uint64_t, bool, bool);
    void (*on_refresh)(struct HWC2EventListener *, int32_t, uint64_t);
};

struct HWC2DisplayConfig {
    uint32_t id;
    uint64_t display;
    int32_t width;
    int32_t height;
    int64_t vsync_period;
    float dpi_x;
    float dpi_y;
};

extern struct hwc2_compat_device *hwc2_compat_device_new(bool use_vr);
extern void hwc2_compat_device_register_callback(struct hwc2_compat_device *,
                                                 struct HWC2EventListener *, int);
extern void hwc2_compat_device_on_hotplug(struct hwc2_compat_device *, uint64_t, bool);
extern struct hwc2_compat_display *hwc2_compat_device_get_display_by_id(
    struct hwc2_compat_device *, uint64_t);
extern struct HWC2DisplayConfig *hwc2_compat_display_get_active_config(
    struct hwc2_compat_display *);

static int hotplug_pipe[2];

static int blocked(const char *gate, const char *reason, int status)
{
    fprintf(stderr, "marble_halium_%s=blocked|reason=%s|status=%d\n", gate, reason, status);
    return 1;
}

static int gralloc(void)
{
    const int size = 64;
    /* HAL_PIXEL_FORMAT_RGBA_8888, GRALLOC_USAGE_SW_READ/WRITE_OFTEN. */
    const int rgba = 1, read_often = 3, write_often = 0x30;
    const uint8_t sample[] = {0x11, 0x44, 0x77, 0xff};
    buffer_handle handle = NULL;
    uint32_t stride = 0;
    void *address = NULL;
    const char *failure = NULL;
    int status;

    hybris_gralloc_initialize(0);
    status = hybris_gralloc_allocate(size, size, rgba, read_often | write_often, &handle, &stride);
    if (status || !handle || stride < (uint32_t)size) {
        failure = "allocate";
    } else if ((status = hybris_gralloc_lock(handle, write_often, 0, 0, size, size, &address))) {
        failure = "lock-write";
    } else {
        if (address) {
            memcpy((uint8_t *)address + 4 * stride, sample, sizeof sample);
        }
        status = hybris_gralloc_unlock(handle);
        if (status || !address) {
            failure = "write-unlock";
        } else if ((status = hybris_gralloc_lock(handle, read_often, 0, 0, size, size, &address))) {
            failure = "lock-read";
        } else {
            bool matches = address && !memcmp((uint8_t *)address + 4 * stride, sample, sizeof sample);
            status = hybris_gralloc_unlock(handle);
            if (status || !matches) {
                failure = "readback";
            }
        }
    }
    if (handle) {
        int release = hybris_gralloc_release(handle, 1);
        if (!failure && release) {
            status = release;
            failure = "release";
        }
    }
    hybris_gralloc_deinitialize();
    if (failure) {
        return blocked("gralloc", failure, status);
    }
    printf("marble_halium_gralloc=ready|width=64|height=64|stride=%" PRIu32 "|readback=114477ff\n", stride);
    return 0;
}

static void on_hotplug(struct HWC2EventListener *listener, int32_t sequence,
                       uint64_t display, bool connected, bool primary)
{
    (void)listener;
    (void)sequence;
    if (connected && primary) {
        /* Never block the Binder callback thread on repeated connections. */
        ssize_t result = write(hotplug_pipe[1], &display, sizeof display);
        (void)result;
    }
}

static void on_vsync(struct HWC2EventListener *listener, int32_t sequence,
                     uint64_t display, int64_t timestamp)
{
    (void)listener;
    (void)sequence;
    (void)display;
    (void)timestamp;
}

static void on_refresh(struct HWC2EventListener *listener, int32_t sequence, uint64_t display)
{
    (void)listener;
    (void)sequence;
    (void)display;
}

static int hwc2(void)
{
    static struct HWC2EventListener listener = {on_vsync, on_hotplug, on_refresh};
    uint64_t id;

    if (pipe(hotplug_pipe) || fcntl(hotplug_pipe[1], F_SETFL, O_NONBLOCK) < 0) {
        return blocked("hwc2", "callback-pipe", errno);
    }
    struct hwc2_compat_device *device = hwc2_compat_device_new(false);
    if (!device) {
        return blocked("hwc2", "create-device", 0);
    }
    hwc2_compat_device_register_callback(device, &listener, 1);
    struct pollfd callback = {.fd = hotplug_pipe[0], .events = POLLIN};
    int status = poll(&callback, 1, 8000);
    if (status != 1 || !(callback.revents & POLLIN) ||
        read(callback.fd, &id, sizeof id) != sizeof id) {
        return blocked("hwc2", "primary-hotplug", status);
    }
    hwc2_compat_device_on_hotplug(device, id, true);
    struct hwc2_compat_display *display = hwc2_compat_device_get_display_by_id(device, id);
    if (!display) {
        return blocked("hwc2", "get-display", 0);
    }
    struct HWC2DisplayConfig *mode = hwc2_compat_display_get_active_config(display);
    if (!mode || mode->width != 1080 || mode->height != 2400 || mode->vsync_period <= 0) {
        if (mode) {
            fprintf(stderr, "HWC mode was %" PRId32 "x%" PRId32 ", vsync %" PRId64 " ns\n",
                    mode->width, mode->height, mode->vsync_period);
        }
        return blocked("hwc2", "active-panel-mode", 0);
    }
    printf("marble_halium_hwc2=ready|display=%" PRIu64 "|mode=1080x2400|vsync_ns=%" PRId64 "\n",
           id, mode->vsync_period);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 2 && !strcmp(argv[1], "gralloc")) {
        return gralloc();
    }
    if (argc == 2 && !strcmp(argv[1], "hwc2")) {
        return hwc2();
    }
    fprintf(stderr, "Usage: %s gralloc|hwc2\n", argv[0]);
    return 2;
}
