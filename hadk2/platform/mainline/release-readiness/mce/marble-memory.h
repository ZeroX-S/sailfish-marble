/* SPDX-License-Identifier: LGPL-2.1-only */
#ifndef MARBLE_MEMORY_H
#define MARBLE_MEMORY_H
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include "mce.h"

struct memory_reading {
    uint64_t total_kib, available_kib;
    unsigned some, full; /* hundredths of a percent, avg10 */
    bool psi;
};
struct pressure_state {
    memnotify_level_t last;
    int64_t low_since_us;
};

static bool number(const char **cursor, uint64_t *result)
{
    const char *p = *cursor;
    if (*p < '0' || *p > '9') return false;
    uint64_t n = 0;
    do {
        unsigned d = (unsigned)(*p++ - '0');
        if (n > (UINT64_MAX - d) / 10) return false;
        n = n * 10 + d;
    } while (*p >= '0' && *p <= '9');
    *cursor = p;
    *result = n;
    return true;
}

static bool kib(const char *p, uint64_t *out)
{
    p += strspn(p," \t");
    if (!number(&p, out)) return false;
    p += strspn(p," \t");
    return !strcmp(p, "kB\n");
}

static bool read_capacity(FILE *f, struct memory_reading *r)
{
    char buf[256];
    bool total = false, avail = false;
    while (fgets(buf, sizeof buf, f)) {
        if (!strncmp(buf, "MemTotal:", 9)) {
            if (total || !kib(buf+9, &r->total_kib)) return false;
            total = true;
        } else if (!strncmp(buf, "MemAvailable:", 13)) {
            if (avail || !kib(buf+13, &r->available_kib)) return false;
            avail = true;
        }
    }
    return !ferror(f) && total && avail && r->total_kib > 0 &&
           r->total_kib <= UINT64_MAX/100 && r->available_kib <= r->total_kib;
}

static bool avg10(const char *p, unsigned *bp)
{
    uint64_t value;
    if (!number(&p, &value) || value > 100 || *p++ != '.') return false;
    if (p[0] < '0' || p[0] > '9' || p[1] < '0' || p[1] > '9' ||
        strncmp(p+2," avg60=",7)) return false;
    *bp = (unsigned)value * 100 + (unsigned)(p[0]-'0')*10 + (unsigned)(p[1]-'0');
    return *bp <= 10000;
}

static bool read_stalls(FILE *f, struct memory_reading *r)
{
    char buf[256];
    bool some = false, full = false;
    while (fgets(buf, sizeof buf, f)) {
        if (!strncmp(buf,"some avg10=",11)) {
            if (some || !avg10(buf+11, &r->some)) return false;
            some = true;
        } else if (!strncmp(buf,"full avg10=",11)) {
            if (full || !avg10(buf+11, &r->full)) return false;
            full = true;
        }
    }
    return !ferror(f) && some && full && r->full <= r->some;
}

/* Device-specific provisional policy for the 12 GB SKU. A PSI event only
 * requests a new reading. Never signal critical on a stall alone. */
static memnotify_level_t decide(struct pressure_state *s,
                                const struct memory_reading *r, int64_t now_us)
{
    if (!r || !r->total_kib || r->available_kib > r->total_kib) {
        s->low_since_us = -1;
        return s->last = MEMNOTIFY_LEVEL_UNKNOWN;
    }
    uint64_t pct = r->available_kib * 100;
    bool low = pct <= r->total_kib*3 ||
               (r->psi && r->full >= 500 && pct <= r->total_kib*8);
    if (!low) s->low_since_us = -1;
    else if (s->low_since_us < 0) s->low_since_us = now_us;
    if ((low && now_us - s->low_since_us >= 2000000) ||
        (s->last == MEMNOTIFY_LEVEL_CRITICAL && (low || pct <= r->total_kib*5)))
        return s->last = MEMNOTIFY_LEVEL_CRITICAL;
    bool recovering = s->last == MEMNOTIFY_LEVEL_WARNING || s->last == MEMNOTIFY_LEVEL_CRITICAL;
    if (pct <= r->total_kib*(recovering ? 10 : 8) ||
        (r->psi && (r->some >= (recovering ? 500U : 1000U) ||
                    r->full >= (recovering ? 100U : 200U))))
        return s->last = MEMNOTIFY_LEVEL_WARNING;
    return s->last = MEMNOTIFY_LEVEL_NORMAL;
}
#endif
