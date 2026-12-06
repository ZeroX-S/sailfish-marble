#ifndef MARBLE_CAMERA_LED_H
#define MARBLE_CAMERA_LED_H

/* Only the dispatcher writes the driver controls. Torch requests are renewed
 * by the active client; each hardware enable has its own kernel off timer. */
#include <stdint.h>
#include <string.h>
#include <time.h>

enum { TORCH_MS = 1280, PULSE_MS = 160, TORCH_REFRESH_MS = 1000 };
struct camera_led {
    const char *root;
    char mode;
    int64_t next;
};

static int64_t monotonic_ms(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (int64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

static int led_open(const struct camera_led *led, const char *name, int flags)
{
    char path[256];
    int length = snprintf(path, sizeof(path), "%s/%s", led->root, name);
    if (length <= 0 || (size_t)length >= sizeof(path)) return -1;
    return open(path, flags | O_CLOEXEC);
}

static bool led_write(const struct camera_led *led, const char *name, const char *value)
{
    /* O_TRUNC also gives the disposable fixture normal sysfs write semantics. */
    int fd = led_open(led, name, O_WRONLY | O_TRUNC);
    if (fd < 0) return false;
    size_t size = strlen(value);
    ssize_t written;
    do written = write(fd, value, size); while (written < 0 && errno == EINTR);
    int rc = close(fd);
    return written == (ssize_t)size && rc == 0;
}

static bool led_zero(const struct camera_led *led, const char *name)
{
    int fd = led_open(led, name, O_RDONLY);
    if (fd < 0) return false;
    char value[16];
    ssize_t n;
    do n = read(fd, value, sizeof(value) - 1); while (n < 0 && errno == EINTR);
    close(fd);
    if (n <= 0) return false;
    value[n] = '\0';
    return !strcmp(value, "0\n") || !strcmp(value, "0");
}

static const char *const led_switch = "led:switch_0/brightness";
static const char *const torch_left = "led:torch_0/brightness";
static const char *const torch_right = "led:torch_3/brightness";
static const char *const flash_left = "led:flash_0/brightness";
static const char *const flash_right = "led:flash_3/brightness";

static void led_off(struct camera_led *led)
{
    if (!led->mode) return;
    char mode = led->mode;
    bool sw = led_write(led, led_switch, "0\n");
    bool left = led_write(led, mode == 'F' ? flash_left : torch_left, "0\n");
    bool right = led_write(led, mode == 'F' ? flash_right : torch_right, "0\n");
    led->mode = 0;
    fprintf(stderr, "marble_camera_led=%s|mode=%c\n", sw && left && right ? "off" : "timer", mode);
}

static void led_on(struct camera_led *led, char mode)
{
    if (mode == 'O') {
        led_off(led);
        return;
    }
    if (led->mode && monotonic_ms() < led->next) return;
    if (led->mode) led_off(led);

    /* Qt requests the same RearFlashlight resource as the standalone app.
     * Also skip writes when an existing owner has the shared switch armed. */
    if (!led_zero(led, led_switch) || !led_zero(led, torch_left) ||
        !led_zero(led, torch_right) || !led_zero(led, flash_left) || !led_zero(led, flash_right)) {
        fprintf(stderr, "marble_camera_led=unavailable-or-busy\n");
        return;
    }
    led->mode = mode;
    int window = mode == 'F' ? PULSE_MS : TORCH_MS;
    char timer[16];
    snprintf(timer, sizeof(timer), "%d\n", window);
    const char *left = mode == 'F' ? flash_left : torch_left;
    const char *right = mode == 'F' ? flash_right : torch_right;
    const char *current = mode == 'F' ? "50\n" : "25\n";
    if ((mode == 'F' &&
         (!led_write(led, "led:flash_0/flash_timeout", "160000\n") ||
          !led_write(led, "led:flash_3/flash_timeout", "160000\n"))) ||
        !led_write(led, "led:switch_0/off_time", timer) ||
        !led_write(led, left, current) || !led_write(led, right, current) ||
        !led_write(led, led_switch, "1\n")) {
        led_off(led);
        return;
    }
    led->next = monotonic_ms() + (mode == 'F' ? PULSE_MS : TORCH_REFRESH_MS);
    fprintf(stderr, "marble_camera_led=on|mode=%c|limit_ms=%d\n", mode, window);
}

#endif
