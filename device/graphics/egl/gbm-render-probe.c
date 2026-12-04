#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <fcntl.h>
#include <gbm.h>
#include <inttypes.h>
#include <linux/dma-buf.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

enum { size = 64 };

static int read_dmabuf(struct gbm_bo *bo, const char *mode)
{
    if (gbm_bo_get_plane_count(bo) != 1)
        return 1;
    const uint32_t stride = gbm_bo_get_stride_for_plane(bo, 0);
    const uint32_t offset = gbm_bo_get_offset(bo, 0);
    if (stride < size * sizeof(uint32_t))
        return 1;
    size_t bytes = offset + size * stride;
    int fd = gbm_bo_get_fd_for_plane(bo, 0);
    if (fd < 0) {
        perror("export DMA-BUF");
        return 1;
    }
    void *map = mmap(NULL, bytes, PROT_READ, MAP_SHARED, fd, 0);
    if (map == MAP_FAILED) {
        perror("map DMA-BUF");
        close(fd);
        return 1;
    }
    struct dma_buf_sync sync = { .flags = DMA_BUF_SYNC_START | DMA_BUF_SYNC_READ };
    int syncing = ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync) == 0;
    uint32_t lower_left = 0, upper_left = 0, right = 0;
    if (syncing) {
        const unsigned char *pixels = (const unsigned char *)map + offset;
        memcpy(&lower_left, pixels + 8 * stride + 8 * sizeof(uint32_t), sizeof(uint32_t));
        memcpy(&upper_left, pixels + 55 * stride + 8 * sizeof(uint32_t), sizeof(uint32_t));
        memcpy(&right, pixels + 8 * stride + 55 * sizeof(uint32_t), sizeof(uint32_t));
        sync.flags = DMA_BUF_SYNC_END | DMA_BUF_SYNC_READ;
        syncing = ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync) == 0;
    }
    printf("marble_gbm_dmabuf|mode=%s|modifier=%016" PRIx64
           "|pixels=%08" PRIx32 ",%08" PRIx32 ",%08" PRIx32 "|synchronized=%s\n",
           mode, gbm_bo_get_modifier(bo), lower_left, upper_left, right, syncing ? "yes" : "no");
    munmap(map, bytes);
    close(fd);
    return syncing ? 0 : 1;
}

int main(int argc, char **argv)
{
    if (argc != 2 || (strcmp(argv[1], "default") != 0 && strcmp(argv[1], "linear") != 0))
        return 2;
    int fd = open("/dev/dri/card0", O_RDWR | O_CLOEXEC);
    if (fd < 0)
        return 1;
    int status = 1;
    struct gbm_device *gbm = gbm_create_device(fd);
    struct gbm_surface *output = NULL;
    struct gbm_bo *front = NULL;
    EGLDisplay display = EGL_NO_DISPLAY;
    EGLContext context = EGL_NO_CONTEXT;
    EGLSurface surface = EGL_NO_SURFACE;
    if (!gbm)
        goto done;
    uint32_t flags = GBM_BO_USE_RENDERING | GBM_BO_USE_SCANOUT;
    if (strcmp(argv[1], "linear") == 0)
        flags |= GBM_BO_USE_LINEAR;
    output = gbm_surface_create(gbm, size, size, GBM_FORMAT_XRGB8888, flags);
    if (!output)
        goto done;
    display = eglGetPlatformDisplay(EGL_PLATFORM_GBM_KHR, gbm, NULL);
    if (display == EGL_NO_DISPLAY || !eglInitialize(display, NULL, NULL) || !eglBindAPI(EGL_OPENGL_ES_API))
        goto done;
    const EGLint config_attributes[] = {
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_NONE
    };
    EGLConfig configs[32];
    EGLint count = 0;
    if (!eglChooseConfig(display, config_attributes, configs, 32, &count))
        goto done;
    EGLint index = 0;
    for (; index < count; index++) {
        EGLint visual = 0;
        if (eglGetConfigAttrib(display, configs[index], EGL_NATIVE_VISUAL_ID, &visual) &&
            (uint32_t)visual == GBM_FORMAT_XRGB8888)
            break;
    }
    if (index == count)
        goto done;
    const EGLint context_attributes[] = { EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE };
    context = eglCreateContext(display, configs[index], EGL_NO_CONTEXT, context_attributes);
    surface = eglCreatePlatformWindowSurface(display, configs[index], output, NULL);
    if (context == EGL_NO_CONTEXT || surface == EGL_NO_SURFACE || !eglMakeCurrent(display, surface, surface, context))
        goto done;

    glClearColor(0.0f, 0.0f, 1.0f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    glEnable(GL_SCISSOR_TEST);
    glScissor(0, 0, size / 2, size / 2);
    glClearColor(1.0f, 0.0f, 0.0f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    uint8_t red[4] = {0}, blue[4] = {0};
    glReadPixels(8, 8, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, red);
    glReadPixels(8, 55, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, blue);
    printf("marble_gbm_egl|mode=%s|renderer=%s|samples=%u,%u:%u,%u|error=%04x\n",
           argv[1], (const char *)glGetString(GL_RENDERER), red[0], red[2], blue[0], blue[2], glGetError());
    if (!eglSwapBuffers(display, surface))
        goto done;
    front = gbm_surface_lock_front_buffer(output);
    if (front)
        status = read_dmabuf(front, argv[1]);
done:
    if (status)
        fprintf(stderr, "marble_gbm_render=blocked|mode=%s|egl_error=%04x\n", argv[1], eglGetError());
    if (front)
        gbm_surface_release_buffer(output, front);
    if (display != EGL_NO_DISPLAY) {
        eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (context != EGL_NO_CONTEXT)
            eglDestroyContext(display, context);
        if (surface != EGL_NO_SURFACE)
            eglDestroySurface(display, surface);
        eglTerminate(display);
    }
    if (output)
        gbm_surface_destroy(output);
    if (gbm)
        gbm_device_destroy(gbm);
    close(fd);
    return status;
}
