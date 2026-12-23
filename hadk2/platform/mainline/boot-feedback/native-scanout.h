/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef MARBLE_NATIVE_SCANOUT_H
#define MARBLE_NATIVE_SCANOUT_H
#include <drm/drm.h>
#include <drm/drm_fourcc.h>
#include <drm/drm_mode.h>

enum { native_max_connectors=32, native_max_modes=64, native_max_encoders=32, native_max_crtcs=32, native_max_planes=128 };
struct native_geometry {
    uint32_t connector,crtc;
    struct drm_mode_modeinfo mode;
};
struct native_scanout {
    int fd;
    uint32_t connector,crtc,handle,fb_id,pitch,width,height;
    size_t bytes;
    unsigned char *pixels;
    bool master;
    struct drm_mode_crtc previous;
};
struct native_view { bool known,active,ours,foreign; uint32_t other_fb; };

static bool native_geometry_query(int fd,struct native_geometry *found)
{
    uint32_t connectors[native_max_connectors],crtcs[native_max_crtcs];
    struct drm_mode_card_res resources={.connector_id_ptr=(uintptr_t)connectors,.count_connectors=native_max_connectors,
        .crtc_id_ptr=(uintptr_t)crtcs,.count_crtcs=native_max_crtcs};
    if(ioctl(fd,DRM_IOCTL_MODE_GETRESOURCES,&resources)||resources.count_connectors>native_max_connectors||resources.count_crtcs>native_max_crtcs)return false;
    for(uint32_t c=0;c<resources.count_connectors;c++){
        struct drm_mode_get_connector connector={.connector_id=connectors[c]};
        if(ioctl(fd,DRM_IOCTL_MODE_GETCONNECTOR,&connector)||connector.connection!=1||connector.connector_type!=DRM_MODE_CONNECTOR_DSI||
           !connector.count_modes||connector.count_modes>native_max_modes||!connector.count_encoders||connector.count_encoders>native_max_encoders)continue;
        struct drm_mode_modeinfo modes[native_max_modes];uint32_t encoders[native_max_encoders];
        uint32_t mode_capacity=connector.count_modes,encoder_capacity=connector.count_encoders;
        connector.modes_ptr=(uintptr_t)modes;connector.encoders_ptr=(uintptr_t)encoders;connector.count_props=0;
        if(ioctl(fd,DRM_IOCTL_MODE_GETCONNECTOR,&connector)||connector.connection!=1||connector.count_modes>mode_capacity||connector.count_encoders>encoder_capacity)continue;
        for(uint32_t m=0;m<connector.count_modes;m++){
            if(modes[m].hdisplay!=1080||modes[m].vdisplay!=2400)continue;
            memset(found,0,sizeof *found);found->connector=connector.connector_id;found->mode=modes[m];
            for(uint32_t e=0;e<connector.count_encoders&&!found->crtc;e++){
                struct drm_mode_get_encoder encoder={.encoder_id=encoders[e]};
                if(ioctl(fd,DRM_IOCTL_MODE_GETENCODER,&encoder))continue;
                found->crtc=encoder.crtc_id;
                for(uint32_t i=0;i<resources.count_crtcs&&!found->crtc;i++)
                    if(encoder.possible_crtcs&(1u<<i))found->crtc=crtcs[i];
            }
            if(found->crtc)return true;
        }
    }
    return false;
}
static int native_device(struct native_geometry *g)
{
    for(unsigned i=0;i<16;i++){
        char path[40];snprintf(path,sizeof path,"/dev/dri/card%u",i);
        int fd=open(path,O_RDWR|O_CLOEXEC);if(fd<0)continue;
        if(native_geometry_query(fd,g))return fd;
        close(fd);
    }
    return -1;
}
static bool native_client_caps(int fd)
{
    struct drm_set_client_cap universal={.capability=DRM_CLIENT_CAP_UNIVERSAL_PLANES,.value=1};
    struct drm_set_client_cap atomic={.capability=DRM_CLIENT_CAP_ATOMIC,.value=1};
    return !ioctl(fd,DRM_IOCTL_SET_CLIENT_CAP,&universal)&&!ioctl(fd,DRM_IOCTL_SET_CLIENT_CAP,&atomic);
}
static bool native_active(int fd,uint32_t crtc,bool *active)
{
    uint32_t ids[128];uint64_t values[128];
    struct drm_mode_obj_get_properties props={.props_ptr=(uintptr_t)ids,.prop_values_ptr=(uintptr_t)values,
        .count_props=128,.obj_id=crtc,.obj_type=DRM_MODE_OBJECT_CRTC};
    if(ioctl(fd,DRM_IOCTL_MODE_OBJ_GETPROPERTIES,&props)||props.count_props>128)return false;
    for(uint32_t i=0;i<props.count_props;i++){
        struct drm_mode_get_property prop={.prop_id=ids[i]};
        if(!ioctl(fd,DRM_IOCTL_MODE_GETPROPERTY,&prop)&&!strcmp(prop.name,"ACTIVE")){*active=values[i]!=0;return true;}
    }
    return false;
}
static struct native_view native_view_query(const struct native_scanout *s)
{
    struct native_view view={0};uint32_t ids[native_max_planes];
    struct drm_mode_get_plane_res resources={.plane_id_ptr=(uintptr_t)ids,.count_planes=native_max_planes};
    if(!native_active(s->fd,s->crtc,&view.active)||ioctl(s->fd,DRM_IOCTL_MODE_GETPLANERESOURCES,&resources)||resources.count_planes>native_max_planes)return view;
    view.known=true;
    for(uint32_t i=0;i<resources.count_planes;i++){
        struct drm_mode_get_plane plane={.plane_id=ids[i]};
        if(ioctl(s->fd,DRM_IOCTL_MODE_GETPLANE,&plane)){view.known=false;return view;}
        if(plane.crtc_id!=s->crtc||!plane.fb_id)continue;
        if(plane.fb_id==s->fb_id)view.ours=true;
        else {view.foreign=true;view.other_fb=plane.fb_id;}
    }
    return view;
}
static bool native_handoff(bool desktop_ready,struct native_view view)
{
    return desktop_ready&&view.known&&view.active&&!view.ours&&view.foreign;
}
static void native_release(struct native_scanout *s)
{
    if(s->fd<0)return;
    if(s->fb_id)ioctl(s->fd,DRM_IOCTL_MODE_RMFB,&s->fb_id);
    if(s->pixels)munmap(s->pixels,s->bytes);
    if(s->handle){struct drm_mode_destroy_dumb destroy={.handle=s->handle};ioctl(s->fd,DRM_IOCTL_MODE_DESTROY_DUMB,&destroy);}
    if(s->master)ioctl(s->fd,DRM_IOCTL_DROP_MASTER,NULL);
    close(s->fd);s->fd=-1;s->master=false;
}
static bool native_allocate(struct native_scanout *s)
{
    memset(s,0,sizeof *s);s->fd=-1;struct native_geometry g;
    int fd=native_device(&g);if(fd<0)return false;s->fd=fd;
    if(!native_client_caps(fd))goto fail;
    struct drm_get_cap dumb={.capability=DRM_CAP_DUMB_BUFFER};
    if(ioctl(fd,DRM_IOCTL_GET_CAP,&dumb)||!dumb.value)goto fail;
    /* Refuse another display owner's master. Never ask it to release control. */
    if(ioctl(fd,DRM_IOCTL_SET_MASTER,NULL))goto fail;
    s->master=true;s->connector=g.connector;s->crtc=g.crtc;s->width=g.mode.hdisplay;s->height=g.mode.vdisplay;
    s->previous.crtc_id=s->crtc;
    if(ioctl(fd,DRM_IOCTL_MODE_GETCRTC,&s->previous))goto fail;
    struct drm_mode_create_dumb buffer={.width=s->width,.height=s->height,.bpp=32};
    if(ioctl(fd,DRM_IOCTL_MODE_CREATE_DUMB,&buffer))goto fail;
    s->handle=buffer.handle;s->pitch=buffer.pitch;s->bytes=buffer.size;
    if(s->pitch<(uint64_t)s->width*4||s->bytes<(uint64_t)s->pitch*s->height||s->bytes>64*1024*1024)goto fail;
    struct drm_mode_map_dumb map={.handle=s->handle};
    if(ioctl(fd,DRM_IOCTL_MODE_MAP_DUMB,&map))goto fail;
    s->pixels=mmap(NULL,s->bytes,PROT_READ|PROT_WRITE,MAP_SHARED,fd,(off_t)map.offset);
    if(s->pixels==MAP_FAILED){s->pixels=NULL;goto fail;}
    struct drm_mode_fb_cmd2 frame={.width=s->width,.height=s->height,.pixel_format=DRM_FORMAT_XRGB8888,
        .handles={s->handle},.pitches={s->pitch}};
    if(ioctl(fd,DRM_IOCTL_MODE_ADDFB2,&frame))goto fail;
    s->fb_id=frame.fb_id;
    /* Allocation does not present pixels. Release master before any bus waits. */
    if(ioctl(fd,DRM_IOCTL_DROP_MASTER,NULL))goto fail;
    s->master=false;return true;
fail:
    native_release(s);return false;
}
static bool native_arm(struct native_scanout *s)
{
    struct native_geometry g;
    if(!native_geometry_query(s->fd,&g)||g.connector!=s->connector||g.crtc!=s->crtc)return false;
    if(ioctl(s->fd,DRM_IOCTL_SET_MASTER,NULL))return false;
    s->master=true;
    struct drm_mode_crtc next={.set_connectors_ptr=(uintptr_t)&s->connector,.count_connectors=1,
        .crtc_id=s->crtc,.fb_id=s->fb_id,.mode_valid=1,.mode=g.mode};
    bool committed=!ioctl(s->fd,DRM_IOCTL_MODE_SETCRTC,&next);
    int dropped=ioctl(s->fd,DRM_IOCTL_DROP_MASTER,NULL);
    if(!dropped)s->master=false;
    struct native_view view=native_view_query(s);
    return committed&&!dropped&&view.known&&view.active&&view.ours;
}
static void native_dirty(const struct native_scanout *s,unsigned y0,unsigned y1)
{
    struct drm_clip_rect clip={.x1=0,.y1=y0,.x2=s->width,.y2=y1};
    struct drm_mode_fb_dirty_cmd dirty={.fb_id=s->fb_id,.num_clips=1,.clips_ptr=(uintptr_t)&clip};
    __sync_synchronize();(void)ioctl(s->fd,DRM_IOCTL_MODE_DIRTYFB,&dirty);
}
static int native_observe(void)
{
    struct native_geometry g;int fd=native_device(&g);if(fd<0)return 1;
    bool caps=native_client_caps(fd);struct drm_get_cap dumb={.capability=DRM_CAP_DUMB_BUFFER};
    bool have_dumb=!ioctl(fd,DRM_IOCTL_GET_CAP,&dumb)&&dumb.value;
    struct native_scanout s={.fd=fd,.crtc=g.crtc};struct native_view view=native_view_query(&s);
    printf("marble_boot_native_probe=ready|width=%u|height=%u|connector=%u|crtc=%u|atomic=%u|dumb=%u|view_known=%u|active=%u|foreign_frame=%u|modeset_calls=0|buffer_allocations=0\n",
        g.mode.hdisplay,g.mode.vdisplay,g.connector,g.crtc,caps,have_dumb,view.known,view.active,view.foreign);
    close(fd);return caps&&have_dumb&&view.known?0:1;
}
#endif
