#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <stdio.h>
#include <string.h>

#ifndef MARBLE_EGL_GATE
#define MARBLE_EGL_GATE "sailfish_hybris_egl"
#endif
#ifndef MARBLE_EGL_EXPECT_RENDERER
#define MARBLE_EGL_EXPECT_RENDERER "725"
#endif

static int verify_pixel(void)
{
    PFNGLGETSTRINGPROC get_string = (PFNGLGETSTRINGPROC)eglGetProcAddress("glGetString");
    PFNGLCLEARCOLORPROC clear_color = (PFNGLCLEARCOLORPROC)eglGetProcAddress("glClearColor");
    PFNGLCLEARPROC clear = (PFNGLCLEARPROC)eglGetProcAddress("glClear");
    PFNGLREADPIXELSPROC read_pixels = (PFNGLREADPIXELSPROC)eglGetProcAddress("glReadPixels");
    PFNGLGETERRORPROC get_error = (PFNGLGETERRORPROC)eglGetProcAddress("glGetError");
    if (!get_string || !clear_color || !clear || !read_pixels || !get_error) {
        fputs("Could not resolve GLES functions\n", stderr);
        return 1;
    }
    const char *renderer = (const char *)get_string(GL_RENDERER);
    unsigned char pixel[4] = {0};
    clear_color(1.0f, 0.25f, 0.5f, 1.0f);
    clear(GL_COLOR_BUFFER_BIT);
    read_pixels(0, 0, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    GLenum error = get_error();
    if (error || !renderer || !strstr(renderer, "Adreno") || !strstr(renderer, MARBLE_EGL_EXPECT_RENDERER) ||
        pixel[0] != 255 || pixel[1] < 63 || pixel[1] > 64 ||
        pixel[2] < 127 || pixel[2] > 128 || pixel[3] != 255) {
        fprintf(stderr, "GLES test failed: error=0x%x renderer=%s pixel=%u,%u,%u,%u\n",
                error, renderer ? renderer : "unknown", pixel[0], pixel[1], pixel[2], pixel[3]);
        return 1;
    }
    printf("marble_adreno_pbuffer=ready|renderer=%s|rgba=%u,%u,%u,%u\n",
           renderer, pixel[0], pixel[1], pixel[2], pixel[3]);
    return 0;
}

int main(void)
{
    EGLDisplay display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    EGLint major = 0;
    EGLint minor = 0;

    if (display == EGL_NO_DISPLAY || !eglInitialize(display, &major, &minor)) {
        fprintf(stderr, "EGL initialization failed: 0x%x\n", eglGetError());
        return 1;
    }

    const char *vendor = eglQueryString(display, EGL_VENDOR);
    printf("%s=ready|vendor=%s|version=%d.%d\n",
           MARBLE_EGL_GATE, vendor ? vendor : "unknown", major, minor);
    const EGLint requirements[] = {
        EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8,
        EGL_NONE
    };
    const EGLint dimensions[] = { EGL_WIDTH, 8, EGL_HEIGHT, 8, EGL_NONE };
    const EGLint context_attributes[] = { EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE };
    EGLConfig config;
    EGLint count;
    if (!vendor || !eglBindAPI(EGL_OPENGL_ES_API) ||
        !eglChooseConfig(display, requirements, &config, 1, &count) || count != 1) {
        fprintf(stderr, "Could not choose EGL pbuffer config: 0x%x\n", eglGetError());
        eglTerminate(display);
        return 1;
    }
    EGLSurface surface = eglCreatePbufferSurface(display, config, dimensions);
    EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, context_attributes);
    if (surface == EGL_NO_SURFACE || context == EGL_NO_CONTEXT ||
        !eglMakeCurrent(display, surface, surface, context)) {
        fprintf(stderr, "Could not bind EGL pbuffer: 0x%x\n", eglGetError());
        eglTerminate(display);
        return 1;
    }
    int status = verify_pixel();
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroyContext(display, context);
    eglDestroySurface(display, surface);
    eglTerminate(display);
    return status;
}
