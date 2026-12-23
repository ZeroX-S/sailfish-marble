// SPDX-License-Identifier: MIT
// One EGL swap per synchronized child. No role or commit on the parent,
// no seat, input, shell, screenshot, or requests targeting existing surfaces.
#define _GNU_SOURCE
#define WL_EGL_PLATFORM 1
#include <wayland-client.h>
#include <wayland-egl.h>
#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <sys/socket.h>
#include <sys/resource.h>
#include <stdio.h>
#include <unistd.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define CHECK(x) do{if(!(x)){fprintf(stderr,"client_error=%d|condition=%s|egl=%x|os=%d\n",__LINE__,#x,eglGetError(),errno);exit(25);}}while(0)
static struct wl_compositor *compositor;
static struct wl_subcompositor *sub;
static void on_global(void *data,struct wl_registry *reg,uint32_t n,const char *iface,uint32_t v){
    (void)data;
    if(!strcmp(iface,"wl_compositor") && v>=3 && !compositor)
        compositor=wl_registry_bind(reg,n,&wl_compositor_interface,3);
    if(!strcmp(iface,"wl_subcompositor") && v>=1 && !sub)
        sub=wl_registry_bind(reg,n,&wl_subcompositor_interface,1);
}
static void removed(void *data,struct wl_registry *r,uint32_t n){(void)data;(void)r;(void)n;}
static const struct wl_registry_listener listener={.global=on_global,.global_remove=removed};
static void sync_display(struct wl_display *display){
    CHECK(wl_display_roundtrip(display)>=0);
    CHECK(!wl_display_get_error(display));
}
static void driver(void){
    const char *renderer=(const char *)glGetString(GL_RENDERER);
    CHECK(renderer && strstr(renderer,"zink") && strstr(renderer,"Turnip") && strstr(renderer,"725"));
    FILE *maps=fopen("/proc/self/maps","r");
    CHECK(maps);
    char b[1024];
    int egl=0,zink=0,icd=0;
    while(fgets(b,sizeof b,maps)){
        if(!strstr(b,"r-xp"))continue;
        CHECK(!strstr(b,"libEGL_adreno") && !strstr(b,"GLESv2_adreno") && !strstr(b,"libhybris"));
        if(strstr(b,"libEGL.so.1"))egl++;
        if(strstr(b,"libgallium-26.1.0.so"))zink++;
        if(strstr(b,"libvulkan_freedreno.so"))icd++;
    }
    fclose(maps);
    CHECK(egl && zink && icd);
    printf("driver=%s|mixed=0\n",renderer);
}
int main(int argc,char **argv){
    struct rlimit lim={0,0};
    CHECK(getuid()==100000 && geteuid()==100000 && setrlimit(RLIMIT_CORE,&lim)==0);
    setvbuf(stdout,NULL,_IOLBF,0);
    const int dims[][2]={{64,64},{456,730},{1080,2400}};
    int i=-1;
    if(argc==2){
        if(!strcmp(argv[1],"tiny"))i=0;
        if(!strcmp(argv[1],"cover"))i=1;
        if(!strcmp(argv[1],"panel"))i=2;
    }
    CHECK(i>=0 && getenv("EGL_PLATFORM") && !strcmp(getenv("EGL_PLATFORM"),"wayland"));
    const int w=dims[i][0],h=dims[i][1];
    struct wl_display *wl=wl_display_connect("/run/display/wayland-0");
    CHECK(wl);
    struct ucred peer={0};socklen_t length=sizeof peer;
    CHECK(!getsockopt(wl_display_get_fd(wl),SOL_SOCKET,SO_PEERCRED,&peer,&length));
    CHECK(peer.pid==14607 && peer.uid==100000);
    struct wl_registry *reg=wl_display_get_registry(wl);
    CHECK(reg && !wl_registry_add_listener(reg,&listener,NULL));
    sync_display(wl);
    CHECK(compositor && sub);
    EGLDisplay d=eglGetDisplay((EGLNativeDisplayType)wl);
    EGLint major=0,minor=0,num=0;
    CHECK(d && eglInitialize(d,&major,&minor));
    CHECK(strstr(eglQueryString(d,EGL_VENDOR),"Mesa"));
    EGLConfig config;
    const EGLint props[]={EGL_SURFACE_TYPE,EGL_WINDOW_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,
        EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,EGL_NONE};
    const EGLint attr[]={EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE};
    CHECK(eglBindAPI(EGL_OPENGL_ES_API) && eglChooseConfig(d,props,&config,1,&num) && num==1);
    EGLContext ctx=eglCreateContext(d,config,EGL_NO_CONTEXT,attr);
    CHECK(ctx);
    struct wl_surface *parent=wl_compositor_create_surface(compositor);
    struct wl_surface *child=wl_compositor_create_surface(compositor);
    CHECK(parent && child);
    struct wl_subsurface *role=wl_subcompositor_get_subsurface(sub,child,parent);
    CHECK(role);
    wl_subsurface_set_sync(role);
    sync_display(wl);
    printf("peer=%d|parent=%u|child=%u|role=%u|size=%dx%d\n",peer.pid,
        wl_proxy_get_id((struct wl_proxy*)parent),wl_proxy_get_id((struct wl_proxy*)child),
        wl_proxy_get_id((struct wl_proxy*)role),w,h);
    struct wl_egl_window *win=wl_egl_window_create(child,w,h);
    CHECK(win);
    EGLSurface s=eglCreateWindowSurface(d,config,(EGLNativeWindowType)win,NULL);
    CHECK(s && eglMakeCurrent(d,s,s,ctx));
    driver();
    EGLint width=0,height=0;
    CHECK(eglQuerySurface(d,s,EGL_WIDTH,&width) && eglQuerySurface(d,s,EGL_HEIGHT,&height));
    CHECK(width==w && height==h);
    glViewport(0,0,w,h);glDisable(GL_DITHER);
    glClearColor(0,0,0,0);glClear(GL_COLOR_BUFFER_BIT);
    glEnable(GL_SCISSOR_TEST);glScissor(w/2,h/2,2,2);
    glClearColor(.25f,.5f,0,.5f);glClear(GL_COLOR_BUFFER_BIT);
    glDisable(GL_SCISSOR_TEST);
    unsigned char p[4]={},edge[4]={};
    glReadPixels(w/2,h/2,1,1,GL_RGBA,GL_UNSIGNED_BYTE,p);
    glReadPixels(0,0,1,1,GL_RGBA,GL_UNSIGNED_BYTE,edge);
    CHECK(!glGetError() && p[0]==64 && p[1]==128 && !p[2] && p[3]==128);
    CHECK(!(edge[0]|edge[1]|edge[2]|edge[3]));
    printf("probe=center:64,128,0,128|edge:0,0,0,0\n");
    CHECK(eglSwapBuffers(d,s));
    sync_display(wl);
    width=height=-1;
    wl_egl_window_get_attached_size(win,&width,&height);
    int matched=(width==w && height==h);
    EGLint ew=-1,eh=-1;
    CHECK(eglQuerySurface(d,s,EGL_WIDTH,&ew) && eglQuerySurface(d,s,EGL_HEIGHT,&eh));
    CHECK(ew==w && eh==h);
    printf("after_egl=%dx%d|native_equal=%d\n",ew,eh,matched);
    printf("swapped=1|attached=%dx%d|server_error=0\n",width,height);
    CHECK(eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT));
    CHECK(eglDestroySurface(d,s) && eglDestroyContext(d,ctx) && eglTerminate(d));
    wl_egl_window_destroy(win);
    wl_subsurface_destroy(role);
    wl_surface_destroy(child);
    wl_surface_destroy(parent);
    wl_subcompositor_destroy(sub);
    wl_compositor_destroy(compositor);
    wl_registry_destroy(reg);
    sync_display(wl);
    wl_display_disconnect(wl);
    puts("child=withdrawn|parent_commits=0|screen_capture=0");
    return matched?0:26;
}
