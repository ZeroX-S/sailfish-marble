/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef MARBLE_BOOT_STATE_H
#define MARBLE_BOOT_STATE_H
#include <stdbool.h>
#include <string.h>

enum boot_unit { GRAPHICS_PREP, SENSOR_PREP, ANDROID, HWC_SESSION, USER_SESSION, DISPLAY, UNIT_COUNT };
static const char *const boot_units[UNIT_COUNT] = {
    "marble-halium-hwc2-prepare.service", "marble-halium-sensor-prepare.service",
    "droid-hal-init.service", "marble-halium-hwc2-session.service",
    "start-user-session.service", "display.service"
};
struct boot_snapshot { char active[UNIT_COUNT][24]; bool wayland_socket; };
struct boot_status { unsigned stage; bool done, failed, timed_out, slow; const char *unit; };
static struct boot_status boot_evaluate(const struct boot_snapshot *s, unsigned elapsed)
{
    struct boot_status r = {0};
    if (s->wayland_socket && !strcmp(s->active[DISPLAY], "active")) {
        r.stage = 5; r.done = true; return r;
    }
    for (unsigned i = 0; i < UNIT_COUNT; i++) {
        if (!strcmp(s->active[i], "failed")) {
            r.failed = true; r.unit = boot_units[i]; break;
        }
    }
    if (!strcmp(s->active[HWC_SESSION], "active")) r.stage = 4;
    else if (!strcmp(s->active[ANDROID], "active")) r.stage = 3;
    else if (!strcmp(s->active[SENSOR_PREP], "active")) r.stage = 2;
    else if (!strcmp(s->active[GRAPHICS_PREP], "active")) r.stage = 1;
    r.slow = elapsed >= 90;
    r.timed_out = !r.failed && elapsed >= 420;
    return r;
}
static const char *boot_stage_text(unsigned stage)
{
    static const char *const names[] = {
        "Preparing hardware", "Preparing sensors", "Starting system services",
        "Initializing display", "Loading the desktop", "Ready"
    };
    return names[stage < 6 ? stage : 0];
}
static const char *boot_stage_caption(unsigned stage)
{
    static const char *const names[] = {
        "正在准备设备", "正在准备传感器", "正在启动系统",
        "正在准备显示", "正在载入桌面", "准备就绪"
    };
    return names[stage < 6 ? stage : 0];
}
static const char *boot_error_caption(const char *unit)
{
    static const char *const names[] = {
        "显示设备准备失败", "传感器准备失败", "系统服务启动失败",
        "显示服务启动失败", "桌面会话启动失败", "桌面显示未就绪"
    };
    for(unsigned i=0;i<UNIT_COUNT;i++)if(unit&&!strcmp(unit,boot_units[i]))return names[i];
    return "系统未能完成启动";
}
static struct boot_status boot_wait_for_present(struct boot_status status,unsigned elapsed)
{
    if(status.done){
        status.done=false;status.stage=4;
        status.slow=elapsed>=90;status.timed_out=elapsed>=420;
    }
    return status;
}
#endif
