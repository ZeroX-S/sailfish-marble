#include <drm/drm.h>
#include <drm/drm_fourcc.h>
#include <drm/drm_mode.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

enum { max_connectors = 64, max_modes = 128, max_encoders = 32, max_crtcs = 32, connected = 1 };

struct scanout {
    uint32_t connector;
    uint32_t crtc;
    uint32_t active_crtc;
    struct drm_mode_modeinfo mode;
};

static const uint32_t colors[] = {0x00354496, 0x00518065, 0x00996532};
static const uint32_t alternate_colors[] = {0x00ffffff, 0x00ff4000, 0x0000b8ff};

static bool probe_connector(int fd, uint32_t id, const uint32_t *crtcs,
                            uint32_t crtc_count, struct scanout *scanout)
{
    struct drm_mode_get_connector connector = {.connector_id = id};
    if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &connector) < 0) {
        perror("read DRM connector");
        return false;
    }
    if (connector.connection != connected || connector.count_modes == 0)
        return false;
    struct drm_mode_modeinfo modes[max_modes];
    uint32_t encoders[max_encoders];
    if (connector.count_modes > max_modes || connector.count_encoders > max_encoders)
        return false;
    uint32_t capacity = connector.count_modes;
    uint32_t encoder_capacity = connector.count_encoders;
    connector.count_props = 0;
    connector.modes_ptr = (uintptr_t)modes;
    connector.encoders_ptr = (uintptr_t)encoders;
    if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &connector) < 0) {
        perror("read DRM modes");
        return false;
    }
    if (connector.count_modes > capacity || connector.count_encoders > encoder_capacity ||
        connector.connection != connected)
        return false;
    for (uint32_t i = 0; i < connector.count_modes; i++) {
        printf("marble_drm_mode|connector=%u|type=%u|width=%u|height=%u|preferred=%u\n",
               id, connector.connector_type, modes[i].hdisplay, modes[i].vdisplay,
               !!(modes[i].type & DRM_MODE_TYPE_PREFERRED));
    }
    if (scanout && !scanout->crtc && connector.connector_type == DRM_MODE_CONNECTOR_DSI &&
        connector.count_modes > 0) {
        scanout->connector = id;
        if (connector.encoder_id) {
            struct drm_mode_get_encoder current = {.encoder_id = connector.encoder_id};
            if (ioctl(fd, DRM_IOCTL_MODE_GETENCODER, &current) == 0)
                scanout->active_crtc = current.crtc_id;
        }
        scanout->mode = modes[0];
        for (uint32_t i = 0; i < connector.count_modes; i++) {
            if (modes[i].type & DRM_MODE_TYPE_PREFERRED) {
                scanout->mode = modes[i];
                break;
            }
        }
        for (uint32_t i = 0; i < connector.count_encoders && !scanout->crtc; i++) {
            struct drm_mode_get_encoder encoder = {.encoder_id = encoders[i]};
            if (ioctl(fd, DRM_IOCTL_MODE_GETENCODER, &encoder) < 0)
                continue;
            scanout->crtc = encoder.crtc_id;
            for (uint32_t j = 0; j < crtc_count && !scanout->crtc; j++) {
                if (encoder.possible_crtcs & (UINT32_C(1) << j))
                    scanout->crtc = crtcs[j];
            }
        }
    }
    return connector.count_modes > 0;
}

static int cycle_dsi_mode(int fd, const struct scanout *scanout)
{
    if (!scanout->active_crtc) {
        puts("marble_dsi_mode_cycle=blocked|reason=no-active-dsi-crtc");
        return 1;
    }
    struct drm_mode_crtc previous = {.crtc_id = scanout->active_crtc};
    if (ioctl(fd, DRM_IOCTL_MODE_GETCRTC, &previous) < 0) {
        perror("read the active DSI CRTC");
        return 1;
    }
    if (!previous.mode_valid || !previous.fb_id ||
        previous.mode.hdisplay != 1080 || previous.mode.vdisplay != 2400) {
        puts("marble_dsi_mode_cycle=blocked|reason=no-1080x2400-scanout");
        return 1;
    }

    struct drm_mode_crtc disabled = {.crtc_id = previous.crtc_id};
    if (ioctl(fd, DRM_IOCTL_MODE_SETCRTC, &disabled) < 0) {
        perror("disable the active DSI CRTC");
        return 1;
    }
    previous.set_connectors_ptr = (uintptr_t)&scanout->connector;
    previous.count_connectors = 1;
    if (ioctl(fd, DRM_IOCTL_MODE_SETCRTC, &previous) < 0) {
        perror("restore the existing DSI scanout");
        return 1;
    }
    struct drm_mode_crtc actual = {.crtc_id = previous.crtc_id};
    if (ioctl(fd, DRM_IOCTL_MODE_GETCRTC, &actual) < 0 ||
        !actual.mode_valid || actual.fb_id != previous.fb_id) {
        puts("marble_dsi_mode_cycle=blocked|reason=scanout-restore-unverified");
        return 1;
    }
    printf("marble_dsi_mode_cycle=ready|crtc=%u|framebuffer=%u\n",
           actual.crtc_id, actual.fb_id);
    return 0;
}

static int show_frame(int fd, const struct scanout *scanout, uint32_t fb_id)
{
    struct drm_mode_crtc state = {
        .set_connectors_ptr = (uintptr_t)&scanout->connector, .count_connectors = 1,
        .crtc_id = scanout->crtc, .fb_id = fb_id, .mode_valid = 1, .mode = scanout->mode,
    };
    if (ioctl(fd, DRM_IOCTL_MODE_SETCRTC, &state) < 0) {
        perror("enable DSI scanout");
        return 1;
    }
    struct drm_mode_crtc active = {.crtc_id = scanout->crtc};
    if (ioctl(fd, DRM_IOCTL_MODE_GETCRTC, &active) < 0 ||
        !active.mode_valid || active.fb_id != fb_id)
        return 1;

    printf("marble_scanout=active|connector=%u|crtc=%u|width=%u|height=%u|framebuffer=%u\n",
           scanout->connector, scanout->crtc, scanout->mode.hdisplay,
           scanout->mode.vdisplay, active.fb_id);
    fflush(stdout);
    sleep(6);
    return 0;
}

static int test_scanout(int fd, const struct scanout *scanout, bool alternate, bool paired)
{
    if (!scanout->crtc) {
        puts("marble_scanout=blocked|reason=no-dsi-crtc");
        return 1;
    }
    struct drm_mode_crtc previous = {.crtc_id = scanout->crtc};
    if (ioctl(fd, DRM_IOCTL_MODE_GETCRTC, &previous) < 0) {
        perror("read current CRTC");
        return 1;
    }
    uint32_t height = scanout->mode.vdisplay;
    struct drm_mode_create_dumb buffer = {
        .width = scanout->mode.hdisplay,
        .height = paired ? height * 2 : height,
        .bpp = 32,
    };
    if (ioctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &buffer) < 0) {
        perror("create DRM buffer");
        return 1;
    }

    int result = 1;
    struct drm_mode_map_dumb map = {.handle = buffer.handle};
    if (buffer.pitch < buffer.width * 4 ||
        buffer.size < (uint64_t)buffer.pitch * buffer.height ||
        buffer.size > 64 * 1024 * 1024 ||
        ioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &map) < 0)
        goto destroy_buffer;
    unsigned char *pixels = mmap(NULL, buffer.size, PROT_READ | PROT_WRITE,
                                 MAP_SHARED, fd, (off_t)map.offset);
    if (pixels == MAP_FAILED)
        goto destroy_buffer;
    for (uint32_t y = 0; y < buffer.height; y++) {
        const uint32_t *palette = alternate || y >= height ? alternate_colors : colors;
        uint32_t *row = (uint32_t *)(pixels + (size_t)y * buffer.pitch);
        for (uint32_t x = 0; x < buffer.width; x++)
            row[x] = palette[x * 3 / buffer.width];
    }

    struct drm_mode_fb_cmd2 frame = {
        .width = buffer.width, .height = height, .pixel_format = DRM_FORMAT_XRGB8888,
        .handles = {buffer.handle}, .pitches = {buffer.pitch},
    };
    if (ioctl(fd, DRM_IOCTL_MODE_ADDFB2, &frame) < 0) {
        perror("register DRM framebuffer");
        goto unmap;
    }
    struct drm_mode_fb_cmd2 second = {0};
    if (paired) {
        second = frame;
        second.fb_id = 0;
        second.offsets[0] = buffer.pitch * height;
        if (ioctl(fd, DRM_IOCTL_MODE_ADDFB2, &second) < 0) {
            perror("register second DRM framebuffer");
            goto remove_frame;
        }
    }

    result = show_frame(fd, scanout, frame.fb_id);
    if (result == 0 && paired)
        result = show_frame(fd, scanout, second.fb_id);
    previous.set_connectors_ptr = previous.mode_valid ? (uintptr_t)&scanout->connector : 0;
    previous.count_connectors = previous.mode_valid ? 1 : 0;
    if (ioctl(fd, DRM_IOCTL_MODE_SETCRTC, &previous) < 0) {
        perror("restore DSI scanout");
        result = 1;
    }
    if (second.fb_id)
        ioctl(fd, DRM_IOCTL_MODE_RMFB, &second.fb_id);

remove_frame:
    ioctl(fd, DRM_IOCTL_MODE_RMFB, &frame.fb_id);
unmap:
    munmap(pixels, buffer.size);
destroy_buffer:;
    struct drm_mode_destroy_dumb destroy = {.handle = buffer.handle};
    ioctl(fd, DRM_IOCTL_MODE_DESTROY_DUMB, &destroy);
    return result;
}

int main(int argc, char **argv)
{
    bool paired = argc > 1 && strcmp(argv[1], "--scanout-pair") == 0;
    bool alternate = argc > 1 && strcmp(argv[1], "--scanout-alternate") == 0;
    bool draw = paired || alternate || (argc > 1 && strcmp(argv[1], "--scanout") == 0);
    bool cycle = argc > 1 && strcmp(argv[1], "--cycle-dsi") == 0;
    int device_arg = draw || cycle ? 2 : 1;
    const char *device = argc > device_arg ? argv[device_arg] : "/dev/dri/card0";
    int fd = open(device, O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        perror(device);
        return 1;
    }
    uint32_t connectors[max_connectors];
    uint32_t crtcs[max_crtcs];
    struct drm_mode_card_res resources = {
        .connector_id_ptr = (uintptr_t)connectors,
        .count_connectors = max_connectors,
        .crtc_id_ptr = (uintptr_t)crtcs,
        .count_crtcs = max_crtcs,
    };
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &resources) < 0) {
        perror("read DRM resources");
        close(fd);
        return 1;
    }
    if (resources.count_connectors > max_connectors || resources.count_crtcs > max_crtcs) {
        close(fd);
        return 1;
    }
    unsigned available = 0;
    struct scanout scanout = {0};
    for (uint32_t i = 0; i < resources.count_connectors; i++)
        available += probe_connector(fd, connectors[i], crtcs, resources.count_crtcs,
                                     draw || cycle ? &scanout : NULL);
    int result;
    if (cycle) {
        result = cycle_dsi_mode(fd, &scanout);
    } else {
        printf("marble_drm=read-only|device=%s|connectors=%u|usable_connectors=%u|crtcs=%u\n",
               device, resources.count_connectors, available, resources.count_crtcs);
        result = draw ? test_scanout(fd, &scanout, alternate, paired) : available == 0;
    }
    close(fd);
    return result;
}
