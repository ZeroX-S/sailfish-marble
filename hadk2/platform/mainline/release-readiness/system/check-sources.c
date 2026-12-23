/* SPDX-License-Identifier: LGPL-2.1-only
 * Same parsers and memory callbacks as the plugins. Local datapipe only.
 * Registers two private PSI listeners then closes both. No system bus. */
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <dirent.h>
#include "../mce/marble-mempsi.c"
#include "../thermal/marble-temps.h"
struct datapipe_t { memnotify_level_t level; };
datapipe_t memnotify_level_pipe = {MEMNOTIFY_LEVEL_UNKNOWN};
static unsigned events;
gconstpointer datapipe_value(const datapipe_t *p)
{
    return GINT_TO_POINTER(p->level);
}
gconstpointer datapipe_exec_full_real(datapipe_t *p, gconstpointer d,
                                      const char *file, const char *function)
{
    (void)file; (void)function;
    p->level = GPOINTER_TO_INT(d);
    ++events;
    return d;
}
static unsigned fds(void)
{
    DIR *d=opendir("/proc/self/fd");
    assert(d);
    unsigned n=0;
    while (readdir(d)) ++n;
    closedir(d);
    return n;
}
int main(void)
{
    const char *levels[] = {"normal","warning","critical","unknown"};
    g_main_context_default();
    memnotify_level_pipe.level = MEMNOTIFY_LEVEL_WARNING;
    g_module_check_init(NULL);
    assert(!owner && !timer && events == 0);
    g_module_unload(NULL);
    memnotify_level_pipe.level = MEMNOTIFY_LEVEL_UNKNOWN;
    unsigned pre=fds();
    int bat,core;
    struct memory_reading r={0};
    FILE *f=fopen("/proc/meminfo","re");
    if (!f || !read_capacity(f,&r)) return 2;
    fclose(f);
    f=fopen("/proc/pressure/memory","re");
    if (!f || !read_stalls(f,&r)) return 3;
    fclose(f);
    printf("mem_available_kib=%llu|total_kib=%llu|some10_bp=%u|full10_bp=%u\n",
           (unsigned long long)r.available_kib,(unsigned long long)r.total_kib,
           r.some,r.full);
    for (int i=0;i<3;++i) {
        if (!battery(&bat) || !cpu_max(&core)) return 4;
        printf("sample=%d|battery_c=%d|core_max_c=%d|cpu_zones=%zu\n",
               i,bat,core,sizeof cpu_probes/sizeof cpu_probes[0]);
        if (i<2) g_usleep(100000);
    }
    g_module_check_init(NULL);
    unsigned n=0;
    for(size_t j=0;j<G_N_ELEMENTS(watches);j++)
        n += watches[j].fd >= 0;
    assert(n==2);
    assert(events==1 && state.last!=MEMNOTIFY_LEVEL_UNKNOWN && timer && owner);
    printf("private_pipe=%s|temporary_psi_triggers=%u|stock_owner_test=pass\n",
           levels[memnotify_level_pipe.level],n);
    g_module_unload(NULL);
    for(size_t j=0;j<G_N_ELEMENTS(watches);j++)
        assert(watches[j].fd<0 && !watches[j].source);
    assert(!owner && !timer);
    printf("trigger_cleanup=pass|fd_count_before=%u|fd_count_after=%u\n",pre,fds());
    return fds()==pre ? 0:5;
}
