// SPDX-License-Identifier: MIT
// Test-only wl_shell and wl_output, never on the production compositor.
#include <fcntl.h>
static void bind_output(struct wl_client *c,void *data,uint32_t ver,uint32_t id)
{
    (void)data;
    struct wl_resource *r=wl_resource_create(c,&wl_output_interface,ver,id);CHECK(r);
    wl_resource_set_implementation(r,NULL,NULL,NULL);
    wl_output_send_geometry(r,0,0,68,151,WL_OUTPUT_SUBPIXEL_UNKNOWN,
                            "Marble Lab","Private",WL_OUTPUT_TRANSFORM_NORMAL);
    wl_output_send_mode(r,WL_OUTPUT_MODE_CURRENT|WL_OUTPUT_MODE_PREFERRED,1080,2400,60000);
    if(ver>=2){wl_output_send_scale(r,1);wl_output_send_done(r);}
}
static void toplevel(struct wl_client *c,struct wl_resource *r){(void)c;(void)r;}
static void title(struct wl_client *c,struct wl_resource *r,const char *t){(void)c;(void)r;(void)t;}
static void pong(struct wl_client *c,struct wl_resource *r,uint32_t serial){(void)c;(void)r;(void)serial;}
static void full(struct wl_client *c,struct wl_resource *r,uint32_t method,uint32_t rate,struct wl_resource *o)
{ (void)c;(void)method;(void)rate;(void)o;wl_shell_surface_send_configure(r,0,1080,2400); }
static void maximized(struct wl_client *c,struct wl_resource *r,struct wl_resource *o){full(c,r,0,0,o);}
static const struct wl_shell_surface_interface shell_ops={
    .set_toplevel=toplevel,.set_title=title,.set_class=title,.pong=pong,.set_fullscreen=full,.set_maximized=maximized
};
static void get_shell(struct wl_client *c,struct wl_resource *r,uint32_t id,struct wl_resource *surf)
{
    (void)r;(void)surf;
    struct wl_resource *shell=wl_resource_create(c,&wl_shell_surface_interface,1,id);CHECK(shell);
    wl_resource_set_implementation(shell,&shell_ops,NULL,NULL);
}
static const struct wl_shell_interface shell_global={.get_shell_surface=get_shell};
static void bind_shell(struct wl_client *c,void *data,uint32_t ver,uint32_t id)
{
    (void)data;
    struct wl_resource *r=wl_resource_create(c,&wl_shell_interface,ver,id);CHECK(r);
    wl_resource_set_implementation(r,&shell_global,NULL,NULL);
}
static void render(int fd)
{
    char name[32];
    CHECK(snprintf(name,sizeof(name),"%d",fd)>0);
    CHECK(fcntl(fd,F_SETFD,0)==0);
    CHECK(setenv("WAYLAND_SOCKET",name,1)==0);
    CHECK(setenv("QT_QPA_PLATFORM","wayland",1)==0);
    CHECK(setenv("QT_WAYLAND_DISABLE_WINDOWDECORATION","1",1)==0);
    CHECK(setenv("QT_WAYLAND_CLIENT_BUFFER_INTEGRATION","wayland-egl",1)==0);
    CHECK(setenv("QSG_RENDER_LOOP","basic",1)==0);
    CHECK(setenv("QT_QPA_FONTDIR","/usr/share/fonts",1)==0);
    execl("./qt-window","qt-window",(char*)NULL);
    fatal("exec",__LINE__);
}
