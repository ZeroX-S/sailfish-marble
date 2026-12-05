// SPDX-License-Identifier: MIT
#include "droidmediacamera.h"
#include "droidmediarecorder.h"

#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>

int main(void)
{
    void *glue = dlopen("libhybris-common.so.1", RTLD_NOW | RTLD_LOCAL);
    assert(glue);
    void *(*open_media)(const char *, int) = dlsym(glue, "android_dlopen");
    void *(*find_media)(void *, const char *) = dlsym(glue, "android_dlsym");
    assert(open_media && find_media);
    assert(!open_media("libEGL.so.1", RTLD_NOW));
    assert(!open_media("libGLESv2.so.2", RTLD_NOW));
    assert(!open_media("libwayland-egl.so.1", RTLD_NOW));
    assert(!open_media("libgralloc.so", RTLD_NOW));
    assert(!open_media("/usr/lib64/libdroidmedia.so", RTLD_NOW));
    assert(!open_media("libdroidmedia.so", RTLD_NOW | RTLD_GLOBAL));
    void *media = open_media("libdroidmedia.so", RTLD_NOW);
    assert(media && media == open_media("libdroidmedia.so", RTLD_LAZY));
    assert(!find_media(media, "malloc") && !find_media(glue, "droid_media_camera_connect"));
    assert(!find_media(media, "_droid_media_init"));

    int (*camera_count)(void) = find_media(media, "droid_media_camera_get_number_of_cameras");
    bool (*camera_info)(DroidMediaCameraInfo *, int) = find_media(media, "droid_media_camera_get_info");
    DroidMediaCamera *(*connect_camera)(int) = find_media(media, "droid_media_camera_connect");
    bool (*torch)(bool) = find_media(media, "droid_media_camera_set_torch_mode");
    DroidMediaRecorder *(*recorder)(DroidMediaCamera *, DroidMediaCodecEncoderMetaData *) =
        find_media(media, "droid_media_recorder_create");
    assert(camera_count && camera_info && connect_camera && torch && recorder);
    DroidMediaCameraInfo info = {.facing = -1, .orientation = -1};
    assert(!camera_count());
    assert(!camera_info(&info, 0) && !info.facing && !info.orientation);
    assert(!connect_camera(0) && !torch(true) && !recorder(NULL, NULL));
    puts("abi_stub_audit=passed|camera_count=0|android_loader_scope=libdroidmedia.so");
    return 0;
}
