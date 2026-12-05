// SPDX-License-Identifier: MIT
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>
#include <stdatomic.h>
#include <string.h>

static pthread_once_t init = PTHREAD_ONCE_INIT;
static void *droidmedia;
static atomic_uint references;

static void open_droidmedia(void)
{
    droidmedia = dlopen("libdroidmedia.so", RTLD_NOW | RTLD_LOCAL);
}

// Keep the provider pinned because the stock glue caches resolved functions.
void *android_dlopen(const char *name, int flags)
{
    if (!name || strcmp(name, "libdroidmedia.so") ||
        (flags != RTLD_NOW && flags != RTLD_LAZY))
        return NULL;
    if (pthread_once(&init, open_droidmedia))
        return NULL;
    if (droidmedia)
        atomic_fetch_add(&references, 1);
    return droidmedia;
}

void *android_dlsym(void *handle, const char *symbol)
{
    if (!handle || !symbol || pthread_once(&init, open_droidmedia) ||
        handle != droidmedia || !atomic_load(&references))
        return NULL;
    if (strncmp(symbol, "droid_media_", sizeof "droid_media_" - 1) &&
        strcmp(symbol, "_droid_media_init"))
        return NULL;
    return dlsym(handle, symbol);
}

int android_dlclose(void *handle)
{
    if (!handle || pthread_once(&init, open_droidmedia) || handle != droidmedia)
        return -1;
    unsigned int count = atomic_load(&references);
    while (count) {
        if (atomic_compare_exchange_weak(&references, &count, count - 1))
            return 0;
    }
    return -1;
}
