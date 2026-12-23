
#include "gbinder_ipc.h"
#undef BINDER_VERSION
#undef BINDER_SET_MAX_THREADS

#include <linux/android/binder.h>

int marble_claim_hidl_context(GBinderLocalObject* object)
{
    struct flat_binder_object context = {
        .hdr.type = BINDER_TYPE_BINDER,
        .binder = (binder_uintptr_t)object,
        .flags = 0x7f | FLAT_BINDER_FLAG_ACCEPTS_FDS,
    };

    return ioctl(object->ipc->driver->fd, BINDER_SET_CONTEXT_MGR_EXT, &context);
}
