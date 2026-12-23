// SPDX-License-Identifier: MIT
// No desktop or network socket. One child talks only to this process over
// an unnamed socketpair. Check pixels at both ends of the EGL/Wayland path.
#define _GNU_SOURCE
#include <wayland-server.h>
#include <wayland-client.h>
#include <wayland-egl.h>
#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <stdbool.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>
#include <time.h>

#ifdef QT_CLIENT
static const int dims[][2]={{1080,2400},{1080,2400},{1080,2400},{1080,2400},
                            {1080,2400},{1080,2400},{1080,2400},{1080,2400}};
#else
static const int dims[][2]={{128,192},{1080,2400},{1080,2400},{1080,2400},
                             {320,240},{320,240},{1080,2400},{1080,2400}};
#endif
#define N ((int)(sizeof(dims)/sizeof(*dims)))
static const uint8_t pal[4][4]={{255,0,0,255},{0,255,0,255},{0,0,255,255},{255,255,0,255}};
static const uint8_t *color(int frame,int quadrant){return pal[(frame+quadrant)%4];}
static int index_for(int x,int y,int w,int h) {return (x>=w/2)+2*(y>=h/2);}
static int frames,callbacks,releases;
static unsigned long long samples;
static struct wl_resource *pending;
static struct wl_resource *notify[16];
static int nq;
static struct wl_display *server;
static void fatal(const char *what,int line)
{
    fprintf(stderr,"test_failure=%s|line=%d|pid=%d\n",what,line,(int)getpid());
    exit(21);
}
#define CHECK(x) do {if(!(x))fatal(#x,__LINE__);}while(0)
static void destroy(struct wl_client *c, struct wl_resource *r){(void)c;wl_resource_destroy(r);}
static void attach(struct wl_client *c,struct wl_resource *s,struct wl_resource *buf,int32_t x,int32_t y)
{ (void)c;(void)s;CHECK(!x&&!y&&!pending);pending=buf; }
static void damage(struct wl_client*c,struct wl_resource*r,int32_t x,int32_t y,int32_t w,int32_t h)
{ (void)c;(void)r;(void)x;(void)y;(void)w;(void)h; }
static void region(struct wl_client*c,struct wl_resource*r,struct wl_resource*other)
{(void)c;(void)r;(void)other;}
static void change(struct wl_client*c,struct wl_resource*r,int32_t n)
{(void)c;(void)r;(void)n;}
static void frame(struct wl_client*c,struct wl_resource*r,uint32_t id)
{
    (void)r;
    CHECK(nq<16);
    notify[nq]=wl_resource_create(c,&wl_callback_interface,1,id);
    CHECK(notify[nq]);nq++;
}
static void receive(struct wl_resource *r)
{
    CHECK(frames<N);
    struct wl_shm_buffer *b=wl_shm_buffer_get(r);
    CHECK(b);
    int w=wl_shm_buffer_get_width(b),h=wl_shm_buffer_get_height(b);
    int stride=wl_shm_buffer_get_stride(b);
    uint32_t format=wl_shm_buffer_get_format(b);
    CHECK(w==dims[frames][0]&&h==dims[frames][1]&&stride>=4*w&&stride<=4*w+4096);
    CHECK(format==WL_SHM_FORMAT_XRGB8888||format==WL_SHM_FORMAT_ARGB8888);
    wl_shm_buffer_begin_access(b);
    const uint8_t *pixels=wl_shm_buffer_get_data(b);
    int errors=0;
    for(int y=0;y<h;y++){
        for(int x=0;x<w;x++){
            const uint8_t *p=pixels+stride*y+4*x;
            const uint8_t *want=color(frames,index_for(x,y,w,h));
            if(p[0]!=want[2]||p[1]!=want[1]||p[2]!=want[0]||
               (format==WL_SHM_FORMAT_ARGB8888&&p[3]!=255)) errors++;
        }
    }
    wl_shm_buffer_end_access(b);
    printf("commit=%d|size=%dx%d|stride=%d|format=%u|mismatched=%d\n",frames,w,h,stride,format,errors);
    CHECK(!errors);
    samples+=(unsigned long long)w*h;
    wl_buffer_send_release(r);releases++;
    frames++;
}
static void commit(struct wl_client*c,struct wl_resource*r)
{
    (void)c;(void)r;
    if(pending){receive(pending);pending=NULL;}
    for(int i=0;i<nq;i++){
        wl_callback_send_done(notify[i],frames*16u);
        wl_resource_destroy(notify[i]);callbacks++;
    }
    nq=0;
}
static const struct wl_surface_interface surface_hooks={
 .destroy=destroy,.attach=attach,.damage=damage,.frame=frame,.set_opaque_region=region,
 .set_input_region=region,.commit=commit,.set_buffer_transform=change,.set_buffer_scale=change,
 .damage_buffer=damage
};
static const struct wl_region_interface region_hooks={.destroy=destroy,.add=damage,.subtract=damage};
static void surface_new(struct wl_client *c,struct wl_resource *base,uint32_t id)
{
    struct wl_resource *r=wl_resource_create(c,&wl_surface_interface,wl_resource_get_version(base),id);
    CHECK(r);wl_resource_set_implementation(r,&surface_hooks,NULL,NULL);
}
static void region_new(struct wl_client*c,struct wl_resource*base,uint32_t id)
{
    (void)base;
    struct wl_resource *r=wl_resource_create(c,&wl_region_interface,1,id);
    CHECK(r);wl_resource_set_implementation(r,&region_hooks,NULL,NULL);
}
static const struct wl_compositor_interface core_hooks={.create_surface=surface_new,.create_region=region_new};
static void bind_core(struct wl_client *c,void *data,uint32_t version,uint32_t id)
{
    (void)data;
    struct wl_resource *r=wl_resource_create(c,&wl_compositor_interface,version,id);
    CHECK(r);wl_resource_set_implementation(r,&core_hooks,NULL,NULL);
}
static void disconnected(struct wl_listener *l,void *data)
{(void)l;(void)data;wl_display_terminate(server);}
#ifdef QT_CLIENT
#include "qt-server.inc"
#else
static void global(void *d,struct wl_registry *r,uint32_t name,const char *iface,uint32_t version)
{
    if(!strcmp(iface,"wl_compositor")){
        CHECK(version>=4);
        *(struct wl_compositor **)d=wl_registry_bind(r,name,&wl_compositor_interface,4);
    }
}
static void removed(void *d,struct wl_registry*r,uint32_t n){(void)d;(void)r;(void)n;}
static const struct wl_registry_listener hooks={.global=global,.global_remove=removed};
static void render(int fd)
{
    struct wl_display *wl=wl_display_connect_to_fd(fd);CHECK(wl);
    struct wl_registry *r=wl_display_get_registry(wl);
    struct wl_compositor *c=NULL;
    CHECK(!wl_registry_add_listener(r,&hooks,&c));
    CHECK(wl_display_roundtrip(wl)>=0&&c);
    struct wl_surface *surface=wl_compositor_create_surface(c);CHECK(surface);
    struct wl_egl_window *win=wl_egl_window_create(surface,dims[0][0],dims[0][1]);CHECK(win);
    EGLDisplay d=eglGetDisplay((EGLNativeDisplayType)wl);
    EGLint major=0,minor=0,num=0;
    CHECK(d!=EGL_NO_DISPLAY&&eglInitialize(d,&major,&minor));
    EGLConfig config;
    const EGLint props[]={EGL_SURFACE_TYPE,EGL_WINDOW_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,
         EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,EGL_NONE};
    const EGLint attr[]={EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE};
    CHECK(eglBindAPI(EGL_OPENGL_ES_API)&&eglChooseConfig(d,props,&config,1,&num)&&num==1);
    EGLSurface s=eglCreateWindowSurface(d,config,(EGLNativeWindowType)win,NULL);
    EGLContext ctx=eglCreateContext(d,config,EGL_NO_CONTEXT,attr);
    CHECK(s!=EGL_NO_SURFACE&&ctx!=EGL_NO_CONTEXT&&eglMakeCurrent(d,s,s,ctx));
    const char *renderer=(const char *)glGetString(GL_RENDERER);
    CHECK(renderer&&strstr(renderer,"zink")&&strstr(renderer,"Turnip")&&strstr(renderer,"725"));
    printf("wayland_renderer=%s|egl=%d.%d\n",renderer,major,minor);
    CHECK(eglSwapInterval(d,1));
    for(int k=0;k<N;k++){
        int w=dims[k][0],h=dims[k][1];
        if(k&&(w!=dims[k-1][0]||h!=dims[k-1][1])){
            wl_egl_window_resize(win,w,h,0,0);
            usleep(170000);
        }
        glViewport(0,0,w,h);
        glEnable(GL_SCISSOR_TEST);
        for(int q=0;q<4;q++){
            const uint8_t *rgb=color(k,q);
            glScissor(q%2*w/2,(1-q/2)*h/2,w/2,h/2);
            glClearColor(rgb[0]/255.f,rgb[1]/255.f,rgb[2]/255.f,1);
            glClear(GL_COLOR_BUFFER_BIT);
        }
        glDisable(GL_SCISSOR_TEST);
        CHECK(glGetError()==GL_NO_ERROR);
        CHECK(eglSwapBuffers(d,s));
        CHECK(wl_display_roundtrip(wl)>=0);
    }
    CHECK(eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT));
    CHECK(eglDestroyContext(d,ctx)&&eglDestroySurface(d,s)&&eglTerminate(d));
    wl_egl_window_destroy(win);wl_surface_destroy(surface);wl_compositor_destroy(c);wl_registry_destroy(r);
    CHECK(wl_display_roundtrip(wl)>=0);
    wl_display_disconnect(wl);
    printf("client=finished|frames=%d\n",N);
}
#endif
int main(void)
{
    struct rlimit lim={0,0};
    CHECK(getuid()!=0&&!setrlimit(RLIMIT_CORE,&lim)&&!getenv("WAYLAND_DISPLAY")&&!getenv("WAYLAND_SOCKET"));
    CHECK(getenv("EGL_PLATFORM")&&!strcmp(getenv("EGL_PLATFORM"),"wayland"));
    setbuf(stdout,NULL);
    int sockets[2];CHECK(socketpair(AF_UNIX,SOCK_STREAM|SOCK_CLOEXEC,0,sockets)==0);
    pid_t child=fork();CHECK(child>=0);
    alarm(12);
    if(!child){close(sockets[0]);render(sockets[1]);return 0;}
    close(sockets[1]);
    server=wl_display_create();CHECK(server);
    CHECK(!wl_display_init_shm(server));
    CHECK(wl_global_create(server,&wl_compositor_interface,4,NULL,bind_core));
#ifdef QT_CLIENT
    CHECK(wl_global_create(server,&wl_output_interface,2,NULL,bind_output));
    CHECK(wl_global_create(server,&wl_shell_interface,1,NULL,bind_shell));
#endif
    struct wl_client *client=wl_client_create(server,sockets[0]);CHECK(client);
    struct wl_listener end={.notify=disconnected};
    wl_client_add_destroy_listener(client,&end);
    wl_display_run(server);
    int status=0;
    CHECK(waitpid(child,&status,0)==child&&WIFEXITED(status)&&!WEXITSTATUS(status));
    CHECK(frames==N && releases==N && !pending && nq==0);
    wl_display_destroy(server);
    printf("private_wayland=pass|commits=%d|releases=%d|callbacks=%d|pixels=%llu|mismatched=0\n",frames,releases,callbacks,samples);
    return 0;
}
