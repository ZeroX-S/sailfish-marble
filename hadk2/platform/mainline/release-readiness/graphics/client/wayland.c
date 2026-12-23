// SPDX-License-Identifier: MIT
// No wl_surface, shell role, compositor control, capture or input objects.
// Only publish unattached buffers made entirely from this client's own FBO.
#define _GNU_SOURCE
#define WL_EGL_PLATFORM 1
#include <wayland-client.h>
#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <sys/types.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/socket.h>
#include <fcntl.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define REQUIRE(x) do { if(!(x)) {fprintf(stderr,"client_error=%s|line=%d\n",#x,__LINE__);exit(40);} } while(0)
#define PLATFORM_WAYLAND 0x31D8
static struct wl_display *display;
static struct wl_shm *shm;
static struct wl_output *output;
static unsigned compositor_ver,shm_ver,android_ver,dmabuf_ver,shell_ver,output_ver;
static unsigned formats,mask,rounds,buffers;
static int pw,ph,rate,scale=1,ready;
static void sync_server(void) {
    REQUIRE(wl_display_roundtrip(display)>=0);
    REQUIRE(wl_display_get_error(display)==0);
    ++rounds;
}
static void format(void *data, struct wl_shm *s,uint32_t f) {
    (void)data;REQUIRE(s==shm);
    formats++;
    if(f==WL_SHM_FORMAT_ARGB8888) mask|=1;
    if(f==WL_SHM_FORMAT_XRGB8888) mask|=2;
}
static const struct wl_shm_listener format_ops={.format=format};
static void geometry(void *data,struct wl_output *obj,int32_t x,int32_t y,int32_t w,int32_t h,int32_t subpixel,const char *make,const char *model,int32_t transform) {
    (void)data;(void)obj;(void)x;(void)y;(void)w;(void)h;(void)subpixel;(void)make;(void)model;(void)transform;
}
static void mode(void *data,struct wl_output *obj,uint32_t flags,int32_t w,int32_t h,int32_t refresh) {
    (void)data;REQUIRE(obj==output);
    if(flags&WL_OUTPUT_MODE_CURRENT){pw=w;ph=h;rate=refresh;}
}
static void done(void *data,struct wl_output *obj){(void)data;REQUIRE(obj==output);ready++;}
static void setscale(void *data,struct wl_output *obj,int32_t s){(void)data;REQUIRE(obj==output);scale=s;}
static const struct wl_output_listener output_ops={.geometry=geometry,.mode=mode,.done=done,.scale=setscale};
static void global(void *data,struct wl_registry *reg,uint32_t name,const char *iface,uint32_t ver) {
    (void)data;
    if(!strcmp(iface,"wl_shm")){
        REQUIRE(!shm && ver>=1);
        shm_ver=ver;
        shm=wl_registry_bind(reg,name,&wl_shm_interface,1);
        REQUIRE(shm && !wl_shm_add_listener(shm,&format_ops,NULL));
    }else if(!strcmp(iface,"wl_output") && !output){
        output_ver=ver;
        output=wl_registry_bind(reg,name,&wl_output_interface,ver>=2?2:1);
        REQUIRE(output && !wl_output_add_listener(output,&output_ops,NULL));
    }else if(!strcmp(iface,"wl_compositor"))compositor_ver=ver;
    else if(!strcmp(iface,"wl_shell"))shell_ver=ver;
    else if(!strcmp(iface,"android_wlegl"))android_ver=ver;
    else if(!strcmp(iface,"zwp_linux_dmabuf_v1"))dmabuf_ver=ver;
}
static void removed(void *data,struct wl_registry *reg,uint32_t name){(void)data;(void)reg;(void)name;}
static const struct wl_registry_listener regops={.global=global,.global_remove=removed};

static void publish(const uint32_t *src,int w,int h,int alpha) {
    const int bytes=4*w*h;
    int fd=memfd_create("marble-local-render",MFD_CLOEXEC|MFD_ALLOW_SEALING);
    REQUIRE(fd>=0 && !ftruncate(fd,bytes));
    uint32_t *map=mmap(NULL,bytes,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
    REQUIRE(map!=MAP_FAILED);
    memcpy(map,src,bytes);
    REQUIRE(!memcmp(map,src,bytes));
    REQUIRE(!munmap(map,bytes));
    REQUIRE(fcntl(fd,F_ADD_SEALS,F_SEAL_SHRINK|F_SEAL_GROW|F_SEAL_SEAL)==0);
    struct wl_shm_pool *pool=wl_shm_create_pool(shm,fd,bytes);
    REQUIRE(pool);
    close(fd);
    uint32_t fmt=alpha?WL_SHM_FORMAT_ARGB8888:WL_SHM_FORMAT_XRGB8888;
    struct wl_buffer *buffer=wl_shm_pool_create_buffer(pool,0,w,h,4*w,fmt);
    REQUIRE(buffer);
    wl_shm_pool_destroy(pool);
    sync_server();
    wl_buffer_destroy(buffer);
    sync_server();
    ++buffers;
    printf("unattached=%u|size=%dx%d|format=%u|stride=%d|bytes=%d|sync=2\n",buffers,w,h,fmt,4*w,bytes);
}

static void draw(unsigned index,int w,int h) {
    GLuint tex=0,fb=0;
    glGenTextures(1,&tex);glBindTexture(GL_TEXTURE_2D,tex);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_NEAREST);
    glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,w,h,0,GL_RGBA,GL_UNSIGNED_BYTE,NULL);
    glGenFramebuffers(1,&fb);glBindFramebuffer(GL_FRAMEBUFFER,fb);
    glFramebufferTexture2D(GL_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_TEXTURE_2D,tex,0);
    REQUIRE(fb && tex && glCheckFramebufferStatus(GL_FRAMEBUFFER)==GL_FRAMEBUFFER_COMPLETE);
    glViewport(0,0,w,h);glDisable(GL_DITHER);glEnable(GL_SCISSOR_TEST);
    const int alpha=index&1;
    const uint8_t argb[4]={0,64,128,255};
    for (unsigned q=0;q<4;q++){
        unsigned n=(index+q)%4;
        int x=(q&1)?w/2:0,y=(q&2)?h/2:0;
        glScissor(x,y,x?w-x:w/2,y?h-y:h/2);
        float a=alpha?argb[n]/255.f:1.f;
        glClearColor((n&1)?a:0.f,(n&2)?a:0.f,n==0?a:0.f,a);
        glClear(GL_COLOR_BUFFER_BIT);
    }
    glDisable(GL_SCISSOR_TEST);
    size_t pixels=(size_t)w*h;
    uint8_t *raw=malloc(4*pixels);
    uint32_t *packed=malloc(4*pixels);
    REQUIRE(raw && packed);
    glReadPixels(0,0,w,h,GL_RGBA,GL_UNSIGNED_BYTE,raw);
    glFinish(); REQUIRE(glGetError()==GL_NO_ERROR);
    size_t errors=0;
    for(int y=0;y<h;y++) for(int x=0;x<w;x++){
        unsigned n=(index+(x>=w/2)+2*(y>=h/2))%4;
        unsigned a=alpha?argb[n]:255;
        const uint8_t *p=raw+4*((size_t)y*w+x);
        if(p[0]!=((n&1)?a:0) || p[1]!=((n&2)?a:0) || p[2]!=(n?0:a) || p[3]!=a)errors++;
        packed[(size_t)(h-1-y)*w+x]=((uint32_t)p[3]<<24)|((uint32_t)p[0]<<16)|((uint32_t)p[1]<<8)|p[2];
    }
    REQUIRE(!errors);
    printf("fbo=%u|pixels=%zu|mismatch=%zu|premultiplied=%d\n",index,pixels,errors,alpha);
    publish(packed,w,h,alpha);
    free(packed);free(raw);
    glDeleteFramebuffers(1,&fb);glDeleteTextures(1,&tex);
    REQUIRE(glGetError()==GL_NO_ERROR);
}
static void libraries(void) {
    FILE *f=fopen("/proc/self/maps","re");REQUIRE(f);
    char line[1024];
    const char *list[]={"libEGL.so.1","libGLESv2.so.2","libgallium-26.1.0.so","libvulkan.so.1","libvulkan_freedreno.so"};
    unsigned seen=0;
    while(fgets(line,sizeof line,f)){
        if(!strstr(line,"r-xp"))continue;
        REQUIRE(!strstr(line,"libEGL_adreno") && !strstr(line,"libGLESv2_adreno") && !strstr(line,"/libhybris"));
        const char *k=strstr(line,"/usr/libexec/marble-turnip/lib/");
        if(!k)continue;
        const char *name=strrchr(k,'/')+1;
        for(unsigned i=0;i<5;i++)
            if(strlen(name)==strlen(list[i])+1 && !strncmp(name,list[i],strlen(list[i])))seen|=(1u<<i);
    }
    fclose(f);
    printf("private_maps=%u|mixed_vendor=0\n",seen);
    REQUIRE(seen==31);
}
static void gpu(int full) {
    const char *ext=eglQueryString(EGL_NO_DISPLAY,EGL_EXTENSIONS);
    REQUIRE(ext && (strstr(ext,"EGL_KHR_platform_wayland") || strstr(ext,"EGL_EXT_platform_wayland")));
    typedef EGLDisplay (*getdisplay_fn)(EGLenum,void*,const EGLint*);
    getdisplay_fn getdisplay=(getdisplay_fn)eglGetProcAddress("eglGetPlatformDisplayEXT");
    REQUIRE(getdisplay);
    EGLDisplay d=getdisplay(PLATFORM_WAYLAND,display,NULL);
    EGLint major=0,minor=0,count=0;
    if(!d || !eglInitialize(d,&major,&minor)){
        fprintf(stderr,"init_error=0x%x\n",eglGetError());exit(45);
    }
    const char *vendor=eglQueryString(d,EGL_VENDOR);
    REQUIRE(vendor && strstr(vendor,"Mesa"));
    REQUIRE(strstr(eglQueryString(d,EGL_EXTENSIONS),"EGL_KHR_surfaceless_context"));
    const EGLint attrs[]={EGL_SURFACE_TYPE,EGL_WINDOW_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,
        EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,EGL_NONE};
    EGLConfig cfg;
    REQUIRE(eglChooseConfig(d,attrs,&cfg,1,&count) && count==1);
    REQUIRE(eglBindAPI(EGL_OPENGL_ES_API));
    const EGLint version[]={EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE};
    EGLContext context=eglCreateContext(d,cfg,EGL_NO_CONTEXT,version);
    REQUIRE(context!=EGL_NO_CONTEXT);
    REQUIRE(eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,context));
    const char *renderer=(const char*)glGetString(GL_RENDERER);
    REQUIRE(renderer && strstr(renderer,"zink") && strstr(renderer,"Turnip") && strstr(renderer,"725"));
    printf("egl=%d.%d|platform=wayland|vendor=mesa|renderer=zink-turnip-725|surface=none\n",major,minor);
    libraries();
    draw(0,128,80);
    if(full) {
        usleep(150000);
        draw(1,257,385);
        usleep(350000);
        draw(2,1080,2400);
        usleep(650000);
        draw(3,1080,2400);
    }
    REQUIRE(eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT));
    REQUIRE(eglDestroyContext(d,context));
    REQUIRE(eglTerminate(d));
    eglReleaseThread();
    sync_server();
}
int main(int argc,char **argv) {
    alarm(15);
    setbuf(stdout,NULL);
    struct rlimit no_core={0,0};
    REQUIRE(getuid()==100000 && geteuid()==100000 && !setrlimit(RLIMIT_CORE,&no_core));
    REQUIRE(argc==2 && (!strcmp(argv[1],"registry") || !strcmp(argv[1],"small") || !strcmp(argv[1],"full")));
    REQUIRE(!getenv("WAYLAND_SOCKET") && !getenv("WAYLAND_DISPLAY") && !getenv("DISPLAY"));
    REQUIRE(getenv("EGL_PLATFORM") && !strcmp(getenv("EGL_PLATFORM"),"wayland"));
    REQUIRE(getenv("MARBLE_SERVER_PID") && atoi(getenv("MARBLE_SERVER_PID"))>1);
    display=wl_display_connect("/run/display/wayland-0");
    REQUIRE(display);
    struct ucred peer={0};socklen_t len=sizeof peer;
    REQUIRE(!getsockopt(wl_display_get_fd(display),SOL_SOCKET,SO_PEERCRED,&peer,&len));
    printf("peer=%d|uid=%u|self_uid=%u|self_pid=%d\n",peer.pid,peer.uid,getuid(),getpid());
    REQUIRE(peer.uid==100000 && peer.pid==atoi(getenv("MARBLE_SERVER_PID")));
    struct wl_registry *reg=wl_display_get_registry(display);
    REQUIRE(reg && !wl_registry_add_listener(reg,&regops,NULL));
    sync_server();sync_server();
    printf("registry=ready|compositor=%u|output=%u|shm=%u|shell=%u|android_wlegl=%u|dmabuf=%u\n",
        compositor_ver,output_ver,shm_ver,shell_ver,android_ver,dmabuf_ver);
    printf("output=%dx%d|refresh_mhz=%d|scale=%d|done=%d|shm_formats=%u|mask=%u\n",pw,ph,rate,scale,ready,formats,mask);
    REQUIRE(shm && mask==3 && compositor_ver && output && pw>0 && ph>0);
    if(!strcmp(argv[1],"registry")){
        uint32_t own[64];
        for(unsigned i=0;i<64;i++)own[i]=0xff009933;
        publish(own,8,8,0);
        publish(own,8,8,1);
    }else gpu(!strcmp(argv[1],"full"));
    wl_output_destroy(output);
    wl_shm_destroy(shm);
    wl_registry_destroy(reg);
    sync_server();
    wl_display_disconnect(display);
    printf("client=done|mode=%s|buffers=%u|roundtrips=%u|surfaces=0|commits=0\n",argv[1],buffers,rounds);
    return 0;
}
