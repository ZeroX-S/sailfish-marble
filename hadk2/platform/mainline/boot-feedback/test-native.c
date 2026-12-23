/* SPDX-License-Identifier: GPL-2.0-only */
#define ioctl model_ioctl
#define main feedback_candidate_main
#include "boot-feedback.c"
#undef main
#undef ioctl
#include <assert.h>
#include <stdarg.h>

static struct {
    bool foreign_master,wrong_frame,inactive,drop_fails,master;
    unsigned modesets,drops,sets;
    uint32_t fb;
} model;

int model_ioctl(int fd,unsigned long request,...)
{
    (void)fd;va_list args;va_start(args,request);void *data=va_arg(args,void *);va_end(args);
    if(request==DRM_IOCTL_MODE_GETRESOURCES){
        struct drm_mode_card_res *p=data;p->count_connectors=1;p->count_crtcs=1;
        ((uint32_t *)(uintptr_t)p->connector_id_ptr)[0]=36;((uint32_t *)(uintptr_t)p->crtc_id_ptr)[0]=95;return 0;
    }
    if(request==DRM_IOCTL_MODE_GETCONNECTOR){
        struct drm_mode_get_connector *p=data;p->connection=1;p->connector_type=DRM_MODE_CONNECTOR_DSI;p->count_modes=1;p->count_encoders=1;
        if(p->modes_ptr){struct drm_mode_modeinfo *mode=(void *)(uintptr_t)p->modes_ptr;memset(mode,0,sizeof *mode);mode->hdisplay=1080;mode->vdisplay=2400;}
        if(p->encoders_ptr)((uint32_t *)(uintptr_t)p->encoders_ptr)[0]=7;
        return 0;
    }
    if(request==DRM_IOCTL_MODE_GETENCODER){struct drm_mode_get_encoder *p=data;p->crtc_id=95;p->possible_crtcs=1;return 0;}
    if(request==DRM_IOCTL_SET_MASTER){model.sets++;if(model.foreign_master){errno=EBUSY;return -1;}model.master=true;return 0;}
    if(request==DRM_IOCTL_MODE_SETCRTC){assert(model.master);model.modesets++;model.fb=((struct drm_mode_crtc *)data)->fb_id;return 0;}
    if(request==DRM_IOCTL_DROP_MASTER){model.drops++;if(model.drop_fails){errno=EIO;return -1;}model.master=false;return 0;}
    if(request==DRM_IOCTL_MODE_OBJ_GETPROPERTIES){
        struct drm_mode_obj_get_properties *p=data;p->count_props=1;
        ((uint32_t *)(uintptr_t)p->props_ptr)[0]=17;((uint64_t *)(uintptr_t)p->prop_values_ptr)[0]=!model.inactive;return 0;
    }
    if(request==DRM_IOCTL_MODE_GETPROPERTY){strcpy(((struct drm_mode_get_property *)data)->name,"ACTIVE");return 0;}
    if(request==DRM_IOCTL_MODE_GETPLANERESOURCES){struct drm_mode_get_plane_res *p=data;p->count_planes=1;((uint32_t *)(uintptr_t)p->plane_id_ptr)[0]=71;return 0;}
    if(request==DRM_IOCTL_MODE_GETPLANE){struct drm_mode_get_plane *p=data;p->crtc_id=95;p->fb_id=model.fb+(model.wrong_frame?1:0);return 0;}
    errno=ENOTTY;return -1;
}
static struct native_scanout setup(void)
{
    memset(&model,0,sizeof model);
    return (struct native_scanout){.fd=42,.connector=36,.crtc=95,.fb_id=101};
}
int main(void)
{
    struct native_scanout s=setup();model.foreign_master=true;
    assert(!native_arm(&s));assert(model.modesets==0&&model.drops==0&&!s.master);
    s=setup();assert(native_arm(&s));assert(model.modesets==1&&model.drops==1&&!model.master&&!s.master);
    s=setup();model.wrong_frame=true;assert(!native_arm(&s));assert(!model.master&&!s.master);
    s=setup();model.inactive=true;assert(!native_arm(&s));assert(!model.master&&!s.master);
    s=setup();model.drop_fails=true;assert(!native_arm(&s));assert(s.master);
    struct native_view view={.known=true,.active=true,.foreign=true,.other_fb=202};
    assert(!native_handoff(false,view));assert(native_handoff(true,view));
    view.ours=true;assert(!native_handoff(true,view));
    view.ours=false;view.active=false;assert(!native_handoff(true,view));
    view.active=true;view.known=false;assert(!native_handoff(true,view));
    view.known=true;view.foreign=false;assert(!native_handoff(true,view));
    char directory[]="/tmp/marble-boot-notify.XXXXXX";assert(mkdtemp(directory));
    char path[108];assert(snprintf(path,sizeof path,"%s/notify",directory)>0);
    int fd=socket(AF_UNIX,SOCK_DGRAM|SOCK_CLOEXEC,0);assert(fd>=0);
    struct sockaddr_un address={.sun_family=AF_UNIX};strcpy(address.sun_path,path);
    assert(!bind(fd,(const struct sockaddr *)&address,(socklen_t)(offsetof(struct sockaddr_un,sun_path)+strlen(path)+1)));
    assert(!setenv("NOTIFY_SOCKET",path,1));assert(notify_started("model-ready"));
    char message[256]={0};assert(recv(fd,message,sizeof message-1,MSG_DONTWAIT)>0);assert(!strcmp(message,"READY=1\nSTATUS=model-ready"));
    unsetenv("NOTIFY_SOCKET");close(fd);assert(!unlink(path));assert(!rmdir(directory));
    puts("boot_native_tests=ready|contracts=foreign-master-refused,master-released,active-owned-frame-required,drop-failure-not-ready,desktop-new-frame-handoff,systemd-ready-delivery");
    return 0;
}
