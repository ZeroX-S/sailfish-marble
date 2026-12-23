/* Marble's DSI host is off until the compositor has resumed. The optional
 * framebuffer priming write in STM_WAIT_RESUME currently reaches it early.
 * Leave all actual fade writes, blanking, retries and handovers alone. */
static bool
mdy_marble_defer_prime(void)
{
    static const char panel[] = "xiaomi,marble-m16t-36-0d-0b";
    static const char compat[] = "/sys/class/backlight/ae94000.dsi.0/device/of_node/compatible";
    char id[sizeof panel], power[3];
    ssize_t length;
    int fd;

    if (mdy_stm_curr != MCE_DISPLAY_OFF ||
        mdy_stm_next != MCE_DISPLAY_ON ||
        mdy_stm_compositor_availability_changed ||
        !mdy_compositor_is_available() ||
        mdy_brightness_level_cached > 1 ||
        mdy_brightness_set_level_hook != mdy_brightness_set_level_default ||
        !mdy_brightness_level_output.path ||
        strcmp(mdy_brightness_level_output.path, "/sys/class/backlight/ae94000.dsi.0/brightness"))
        return false;

    fd = open(compat, O_RDONLY | O_CLOEXEC);
    if (fd == -1)
        return false;
    length = read(fd, id, sizeof id);
    close(fd);
    if (length != (ssize_t)sizeof id || memcmp(id, panel, sizeof id))
        return false;
    fd = open("/sys/class/backlight/ae94000.dsi.0/bl_power", O_RDONLY | O_CLOEXEC);
    if (fd == -1)
        return false;
    length = read(fd, power, sizeof power);
    close(fd);
    return length == 2 && power[0] == '4' && power[1] == '\n';
}

