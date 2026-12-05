#include <android/hardware_buffer.h>
#include <dlfcn.h>
#include <hardware/gralloc.h>
#include <stdio.h>

int main(void)
{
    void *window = dlopen("libnativewindow.so", RTLD_NOW | RTLD_LOCAL);
    if (!window) { dprintf(2, "nativewindow: %s\n", dlerror()); return 1; }
    int (*alloc)(const AHardwareBuffer_Desc *, AHardwareBuffer **) = dlsym(window, "AHardwareBuffer_allocate");
    int (*lock)(AHardwareBuffer *, uint64_t, int32_t, const ARect *, AHardwareBuffer_Planes *) =
        dlsym(window, "AHardwareBuffer_lockPlanes");
    int (*unlock)(AHardwareBuffer *, int32_t *) = dlsym(window, "AHardwareBuffer_unlock");
    void (*release)(AHardwareBuffer *) = dlsym(window, "AHardwareBuffer_release");
    if (!alloc || !lock || !unlock || !release) return 2;
    AHardwareBuffer_Desc desc = {.width=640, .height=480, .format=35, .layers=1,
        .usage=AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN | GRALLOC_USAGE_HW_CAMERA_WRITE};
    AHardwareBuffer *buffer = NULL;
    int rc = alloc(&desc, &buffer);
    dprintf(1, "slot_b_gralloc_allocate=%d|buffer=%d\n", rc, buffer != NULL);
    if (rc || !buffer) return 3;
    AHardwareBuffer_Planes planes = {0};
    rc = lock(buffer, AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN, -1, NULL, &planes);
    dprintf(1, "slot_b_gralloc_lock=%d|planes=%u\n", rc, planes.planeCount);
    if (!rc) rc = unlock(buffer, NULL);
    release(buffer);
    return rc || planes.planeCount != 3;
}
