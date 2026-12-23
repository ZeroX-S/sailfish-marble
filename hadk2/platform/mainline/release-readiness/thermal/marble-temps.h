/* SPDX-License-Identifier: LGPL-2.1-only */
#ifndef MARBLE_TEMPS_H
#define MARBLE_TEMPS_H
#include <errno.h>
#include <glob.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *const cpu_probes[] = {
    "cpu0-thermal", "cpu1-thermal", "cpu2-thermal", "cpu3-thermal",
    "cpu4-top-thermal", "cpu4-bottom-thermal",
    "cpu5-top-thermal", "cpu5-bottom-thermal",
    "cpu6-top-thermal", "cpu6-bottom-thermal",
    "cpu7-top-thermal", "cpu7-middle-thermal", "cpu7-bottom-thermal"
};

static bool line(const char *path, char *buf, size_t len)
{
    FILE *f = fopen(path, "re");
    if (!f) return false;
    bool ok = fgets(buf, len, f) && !ferror(f) && strchr(buf,'\n');
    fclose(f);
    if (ok) *strchr(buf,'\n') = 0;
    return ok;
}

static bool read_degrees(const char *path, int divisor, int *degrees)
{
    char raw[48], *end;
    if (!line(path,raw,sizeof raw)) return false;
    errno=0;
    long n=strtol(raw,&end,10);
    if (errno || end == raw || *end || n < -50L*divisor || n > 200L*divisor)
        return false;
    *degrees = (int)((n+(n<0 ? -divisor/2 : divisor/2))/divisor);
    return true;
}

static bool battery(int *degrees)
{
    return read_degrees("/sys/class/power_supply/qcom-battmgr-bat/temp",10,degrees);
}

/* Use the labels, never thermal_zone indices. Do not report a cold subset
 * when any CPU sensor is missing or has been registered twice. */
static bool cpu_max(int *degrees)
{
    glob_t paths = {0};
    const size_t count=sizeof cpu_probes/sizeof cpu_probes[0];
    int high = -51;
    unsigned found = 0;
    bool ok = false;
    if (glob("/sys/class/thermal/thermal_zone[0-9]*/type",GLOB_NOSORT,NULL,&paths))
        goto out;
    for (size_t i=0; i<paths.gl_pathc; ++i) {
        char name[96], path[256];
        const char *type=paths.gl_pathv[i];
        if (!line(type,name,sizeof name)) continue;
        for (size_t j=0; j<count; ++j) {
            if (strcmp(name,cpu_probes[j])) continue;
            if (found & (1U<<j)) goto out;
            if (strlen(type) >= sizeof path) goto out;
            strcpy(path,type);
            strcpy(strrchr(path,'/')+1,"temp");
            int temp;
            if (!read_degrees(path,1000,&temp)) goto out;
            found |= 1U<<j;
            if (temp>high) high=temp;
            break;
        }
    }
    if (found != (1U<<count)-1) goto out;
    *degrees=high;
    ok=true;
out:
    globfree(&paths);
    return ok;
}
#endif
