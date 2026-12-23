// SPDX-License-Identifier: GPL-2.0-only
#define _GNU_SOURCE
#include <dlfcn.h>
#include <string.h>

typedef struct gbinder_servicemanager GBinderServiceManager;
typedef struct gbinder_remote_object GBinderRemoteObject;

GBinderRemoteObject *gbinder_servicemanager_get_service_sync(
    GBinderServiceManager *manager, const char *name, int *status)
{
    typedef GBinderRemoteObject *(*GetService)(GBinderServiceManager *, const char *, int *);
    GetService get_service = (GetService)dlsym(RTLD_NEXT, "gbinder_servicemanager_get_service_sync");
    if (!get_service)
        return NULL;

    /* GeoClue 0.3.2 checks the 1.0 name before trying any HIDL backend. */
    if (name && strcmp(name, "android.hardware.gnss@1.0::IGnss/default") == 0) {
        GBinderRemoteObject *service =
            get_service(manager, "android.hardware.gnss@2.1::IGnss/default", status);
        if (service)
            return service;
    }
    return get_service(manager, name, status);
}
