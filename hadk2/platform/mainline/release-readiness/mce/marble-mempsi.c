/* SPDX-License-Identifier: LGPL-2.1-only
 * Optional post-memnotify/backward-compatible MCE provider for Marble. */
#include <stdint.h>
#include "marble-memory.h"
#include <fcntl.h>
#include <gmodule.h>
#include <glib-unix.h>
#include <unistd.h>
#include <sys/vfs.h>
#include <linux/magic.h>

static struct pressure_state state = { MEMNOTIFY_LEVEL_UNKNOWN, -1 };
static bool owner;
static guint timer;
struct monitor { int fd; guint source; const char *trigger; };
static struct monitor watches[] = {
    { -1, 0, "some 200000 2000000" },
    { -1, 0, "full 100000 2000000" }
};

static gboolean tick(gpointer user);
static void update(void)
{
    if (timer) { g_source_remove(timer); timer = 0; }
    if (!owner) return;
    memnotify_level_t old = state.last;
    if (datapipe_get_gint(memnotify_level_pipe) != (gint)old) {
        owner = false;
        return;
    }
    struct memory_reading r = {0};
    FILE *f = fopen("/proc/meminfo","re");
    bool ok = f && read_capacity(f, &r);
    if (f) fclose(f);
    f = fopen("/proc/pressure/memory","re");
    if (f) { r.psi = read_stalls(f, &r); fclose(f); }
    memnotify_level_t next = decide(&state, ok ? &r : NULL, g_get_monotonic_time());
    if (next != old)
        datapipe_exec_full(&memnotify_level_pipe, GINT_TO_POINTER(next));
    /* CLOCK_MONOTONIC timers do not wake a suspended phone. */
    unsigned sec = next == MEMNOTIFY_LEVEL_NORMAL ? 30 : 2;
    timer = g_timeout_add_seconds(sec, tick, NULL);
}

static gboolean tick(gpointer user)
{
    (void)user;
    timer = 0;
    update();
    return G_SOURCE_REMOVE;
}

static gboolean stall(gint fd, GIOCondition condition, gpointer data)
{
    struct monitor *m = data;
    if (!owner || (condition & (G_IO_HUP|G_IO_ERR|G_IO_NVAL))) {
        m->source = 0;
        close(fd);
        m->fd = -1;
        return G_SOURCE_REMOVE;
    }
    if (condition & G_IO_PRI) update();
    return G_SOURCE_CONTINUE;
}

static void monitor(struct monitor *m)
{
    /* Each fd owns one ephemeral PSI trigger. Closing it unregisters it. */
    int fd = open("/proc/pressure/memory", O_RDWR|O_CLOEXEC|O_NONBLOCK);
    if (fd < 0) return;
    struct statfs fs;
    /* procfs psi_write() replaces the last supplied byte with NUL. Send
     * the terminator too, or 2000000 becomes 200000. Without CAP_SYS_RESOURCE
     * the kernel rejects that shorter window and both monitors go missing. */
    size_t len = strlen(m->trigger) + 1;
    if (fstatfs(fd,&fs) || fs.f_type != PROC_SUPER_MAGIC ||
        write(fd,m->trigger,len) != (ssize_t)len) { close(fd); return; }
    m->source = g_unix_fd_add(fd,G_IO_PRI|G_IO_HUP|G_IO_ERR|G_IO_NVAL,stall,m);
    if (m->source) m->fd = fd;
    else close(fd);
}

G_MODULE_EXPORT const gchar *g_module_check_init(GModule *module)
{
    (void)module;
    if (owner || datapipe_get_gint(memnotify_level_pipe) != MEMNOTIFY_LEVEL_UNKNOWN)
        return NULL;
    owner = true;
    for (size_t i=0; i<G_N_ELEMENTS(watches); ++i) monitor(&watches[i]);
    update();
    return NULL;
}

G_MODULE_EXPORT void g_module_unload(GModule *module)
{
    (void)module;
    if (timer) { g_source_remove(timer); timer = 0; }
    for (size_t i=0; i<G_N_ELEMENTS(watches); ++i) {
        struct monitor *m = &watches[i];
        if (m->source) { g_source_remove(m->source); m->source = 0; }
        if (m->fd >= 0) { close(m->fd); m->fd = -1; }
    }
    state = (struct pressure_state){MEMNOTIFY_LEVEL_UNKNOWN, -1};
    owner = false;
}
