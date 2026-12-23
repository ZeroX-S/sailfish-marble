// SPDX-License-Identifier: GPL-2.0-only
#include <dlfcn.h>
#include <grp.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "droidmediacamera.h"
#include "droidmediaconstants.h"

enum { preview_width = 1280, preview_height = 960 };

static void preview_frame(void *data, DroidMediaData *frame)
{
    atomic_uint *valid_frames = data;
    const size_t luma_size = preview_width * preview_height;
    if (!frame || !frame->data || frame->size != (ssize_t)(luma_size + luma_size / 2))
        return;
    const uint8_t *pixels = frame->data;
    unsigned int low = 255, high = 0;
    for (size_t index = 0; index < luma_size; index += 31) {
        if (pixels[index] < low)
            low = pixels[index];
        if (pixels[index] > high)
            high = pixels[index];
    }
    if (high - low >= 40 && atomic_fetch_add(valid_frames, 1) < 3)
        printf("marble_droidmedia_preview_frame=ready|bytes=%zd|luma=%u..%u\n",
               frame->size, low, high);
}

static bool preview_bars(void *library, DroidMediaCamera *camera, const char *settings)
{
    bool (*set_parameters)(DroidMediaCamera *, const char *) =
        dlsym(library, "droid_media_camera_set_parameters");
    void (*set_callbacks)(DroidMediaCamera *, DroidMediaCameraCallbacks *, void *) =
        dlsym(library, "droid_media_camera_set_callbacks");
    void (*callback_flags)(DroidMediaCamera *, int) =
        dlsym(library, "droid_media_camera_set_preview_callback_flags");
    void (*get_constants)(DroidMediaCameraConstants *) =
        dlsym(library, "droid_media_camera_constants_init");
    bool (*start)(DroidMediaCamera *) = dlsym(library, "droid_media_camera_start_preview");
    void (*stop)(DroidMediaCamera *) = dlsym(library, "droid_media_camera_stop_preview");
    if (!set_parameters || !set_callbacks || !callback_flags || !get_constants || !start || !stop)
        return false;

    char *updated = NULL;
    if (asprintf(&updated, "%s;preview-size=%dx%d;preview-format=yuv420sp",
                 settings, preview_width, preview_height) < 0)
        return false;
    const bool configured = set_parameters(camera, updated);
    free(updated);
    if (!configured) {
        puts("marble_droidmedia_preview=blocked|stage=parameters");
        return false;
    }

    static atomic_uint valid_frames;
    DroidMediaCameraCallbacks callbacks = {.preview_frame_cb = preview_frame};
    DroidMediaCameraConstants constants;
    get_constants(&constants);
    set_callbacks(camera, &callbacks, &valid_frames);
    callback_flags(camera, constants.CAMERA_FRAME_CALLBACK_FLAG_ENABLE_MASK |
                           constants.CAMERA_FRAME_CALLBACK_FLAG_COPY_OUT_MASK);
    if (!start(camera)) {
        puts("marble_droidmedia_preview=blocked|stage=start");
        return false;
    }
    const struct timespec pause = {.tv_nsec = 100000000};
    for (unsigned int poll = 0; poll < 70 && atomic_load(&valid_frames) < 3; ++poll)
        nanosleep(&pause, NULL);
    stop(camera);
    const unsigned int frames = atomic_load(&valid_frames);
    printf("marble_droidmedia_preview=%s|verified_frames=%u|size=%dx%d|pattern=hardware-colour-bars\n",
           frames >= 3 ? "ready" : "blocked", frames, preview_width, preview_height);
    return frames >= 3;
}

static int run_android_service(const char *executable, uid_t uid, const gid_t *groups, size_t count)
{
    if (setgroups(count, groups) < 0 || setgid(uid) < 0 || setuid(uid) < 0) {
        perror("set Android media credentials");
        return 1;
    }
    execl(executable, executable, (char *)NULL);
    perror("exec Android media service");
    return 1;
}

int main(int argc, char **argv)
{
    if (argc != 2)
        return 2;
    if (strcmp(argv[1], "--minimedia") == 0) {
        const gid_t groups[] = {1005, 1006};
        return run_android_service("/system/bin/minimediaservice", 1013,
                                   groups, sizeof(groups) / sizeof(groups[0]));
    }
    if (strcmp(argv[1], "--codec2") == 0) {
        const gid_t groups[] = {1031, 1006, 1026, 1000};
        return run_android_service("/vendor/bin/hw/vendor.qti.media.c2@1.0-service", 1046,
                                   groups, sizeof(groups) / sizeof(groups[0]));
    }
    const bool preview = strcmp(argv[1], "--preview") == 0;
    if ((!preview && strcmp(argv[1], "--check") != 0) || getuid() != 100000)
        return 2;

    void *library = dlopen("/system/lib64/libdroidmedia.so", RTLD_NOW | RTLD_LOCAL);
    if (!library) {
        fprintf(stderr, "marble_droidmedia_camera=blocked|stage=dlopen|error=%s\n", dlerror());
        return 1;
    }
    void (*initialize)(void) = dlsym(library, "_droid_media_init");
    int (*count_cameras)(void) = dlsym(library, "droid_media_camera_get_number_of_cameras");
    bool (*info)(DroidMediaCameraInfo *, int) = dlsym(library, "droid_media_camera_get_info");
    DroidMediaCamera *(*connect_camera)(int) = dlsym(library, "droid_media_camera_connect");
    void (*disconnect_camera)(DroidMediaCamera *) = dlsym(library, "droid_media_camera_disconnect");
    char *(*parameters)(DroidMediaCamera *) = dlsym(library, "droid_media_camera_get_parameters");
    if (!initialize || !count_cameras || !info || !connect_camera || !disconnect_camera || !parameters) {
        fprintf(stderr, "marble_droidmedia_camera=blocked|stage=media-interface\n");
        return 1;
    }

    initialize();
    int count = count_cameras();
    DroidMediaCameraInfo camera_info;
    if (count != 1 || !info(&camera_info, 0) || camera_info.facing != DROID_MEDIA_CAMERA_FACING_BACK) {
        fprintf(stderr, "marble_droidmedia_camera=blocked|stage=enumeration|camera_count=%d\n", count);
        return 1;
    }
    printf("marble_droidmedia_camera_info=ready|camera_count=%d|facing=back|orientation=%d|uid=%u\n",
           count, camera_info.orientation, getuid());
    fflush(stdout);

    DroidMediaCamera *camera = connect_camera(0);
    if (!camera) {
        fprintf(stderr, "marble_droidmedia_camera=blocked|stage=connect\n");
        return 1;
    }
    char *settings = parameters(camera);
    bool ready = settings && strstr(settings, "preview-size-values=") &&
        strstr(settings, "picture-size-values=");
    if (ready && preview)
        ready = preview_bars(library, camera, settings);
    free(settings);
    disconnect_camera(camera);
    printf("marble_droidmedia_camera=%s|scope=android-media-ordinary-user-camera-open\n",
           ready ? "ready" : "blocked");
    return ready ? 0 : 1;
}
