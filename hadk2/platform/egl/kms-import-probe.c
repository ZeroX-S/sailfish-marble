#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <drm_fourcc.h>
#include <gbm.h>
#include <xf86drm.h>
#include <xf86drmMode.h>

static void add_fb(int fd, const char *allocation, const char *method,
                   uint32_t handles[4], uint32_t strides[4], uint32_t offsets[4],
                   uint64_t modifier, int use_modifier)
{
    uint32_t fb = 0;
    int result;
    errno = 0;
    if (use_modifier) {
        uint64_t modifiers[4] = { modifier, 0, 0, 0 };
        result = drmModeAddFB2WithModifiers(fd, 1080, 2400, DRM_FORMAT_XRGB8888,
                   handles, strides, offsets, modifiers, &fb, DRM_MODE_FB_MODIFIERS);
    } else {
        result = drmModeAddFB2(fd, 1080, 2400, DRM_FORMAT_XRGB8888,
                   handles, strides, offsets, &fb, 0);
    }
    int error = result == 0 ? 0 : errno;
    printf("marble_gpu_kms_fb|allocation=%s|method=%s|modifier=%016" PRIx64
           "|handle=%u|stride=%u|offset=%u|result=%d|errno=%d\n",
           allocation, method, modifier, handles[0], strides[0], offsets[0], result, error);
    if (result == 0)
        drmModeRmFB(fd, fb);
}

static void probe_buffer(int fd, struct gbm_device *gbm, const char *name, uint32_t flags)
{
    struct gbm_bo *bo = gbm_bo_create(gbm, 1080, 2400, GBM_FORMAT_XRGB8888, flags);
    if (!bo) {
        printf("marble_gpu_kms_fb|allocation=%s|result=gbm-create-failed|errno=%d\n", name, errno);
        return;
    }
    int planes = gbm_bo_get_plane_count(bo);
    if (planes != 1) {
        printf("marble_gpu_kms_fb|allocation=%s|result=unexpected-plane-count|planes=%d\n",
               name, planes);
        gbm_bo_destroy(bo);
        return;
    }
    uint32_t handles[4] = { gbm_bo_get_handle_for_plane(bo, 0).u32 };
    uint32_t strides[4] = { gbm_bo_get_stride_for_plane(bo, 0) };
    uint32_t offsets[4] = { gbm_bo_get_offset(bo, 0) };
    uint64_t modifier = gbm_bo_get_modifier(bo);
    if (modifier == DRM_FORMAT_MOD_LINEAR || modifier == DRM_FORMAT_MOD_INVALID)
        add_fb(fd, name, "gbm-handle", handles, strides, offsets, modifier, 0);
    if (modifier != DRM_FORMAT_MOD_INVALID)
        add_fb(fd, name, "gbm-handle-modifier", handles, strides, offsets, modifier, 1);

    int prime = gbm_bo_get_fd_for_plane(bo, 0);
    uint32_t imported;
    if (prime >= 0 && drmPrimeFDToHandle(fd, prime, &imported) == 0) {
        handles[0] = imported;
        if (modifier == DRM_FORMAT_MOD_LINEAR || modifier == DRM_FORMAT_MOD_INVALID)
            add_fb(fd, name, "prime-import", handles, strides, offsets, modifier, 0);
        if (modifier != DRM_FORMAT_MOD_INVALID)
            add_fb(fd, name, "prime-import-modifier", handles, strides, offsets, modifier, 1);
    } else {
        printf("marble_gpu_kms_fb|allocation=%s|result=prime-import-failed|errno=%d\n", name, errno);
    }
    if (prime >= 0)
        close(prime);
    gbm_bo_destroy(bo);
}

int main(void)
{
    int fd = open("/dev/dri/card0", O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        perror("open /dev/dri/card0");
        return 1;
    }
    struct gbm_device *gbm = gbm_create_device(fd);
    if (!gbm) {
        perror("gbm_create_device");
        close(fd);
        return 1;
    }
    const uint32_t flags = GBM_BO_USE_SCANOUT | GBM_BO_USE_RENDERING;
    probe_buffer(fd, gbm, "legacy", flags);
    probe_buffer(fd, gbm, "linear", flags | GBM_BO_USE_LINEAR);
    gbm_device_destroy(gbm);
    close(fd);
    return 0;
}
