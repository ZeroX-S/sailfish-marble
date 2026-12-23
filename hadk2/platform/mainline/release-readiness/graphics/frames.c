// SPDX-License-Identifier: MIT
// Offscreen EGL only. Exercise independent submits without a compositor surface.
#define _POSIX_C_SOURCE 200809L
#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/resource.h>
static void mark(const char *event,int step)
{
    struct timespec ts;
    if(clock_gettime(CLOCK_BOOTTIME,&ts))exit(2);
    printf("%ld.%06ld user=%s step=%d\n",(long)ts.tv_sec,ts.tv_nsec/1000,event,step);
    fflush(stdout);
}
static void delay(long ms)
{
    struct timespec ts={ms/1000,ms%1000*1000000L};
    if(nanosleep(&ts,NULL))exit(4);
}
static int pixel_mode(int step,int clear_only)
{
    PFNGLCLEARPROC clear=(PFNGLCLEARPROC)eglGetProcAddress("glClear");
    PFNGLCLEARCOLORPROC color=(PFNGLCLEARCOLORPROC)eglGetProcAddress("glClearColor");
    PFNGLFINISHPROC finish=(PFNGLFINISHPROC)eglGetProcAddress("glFinish");
    PFNGLREADPIXELSPROC readback=(PFNGLREADPIXELSPROC)eglGetProcAddress("glReadPixels");
    PFNGLGETERRORPROC err=(PFNGLGETERRORPROC)eglGetProcAddress("glGetError");
    if(!clear||!color||!finish||!readback||!err)return 11;
    unsigned char buf[4]={0};
    int r=step&1;
    mark("clear",step);
    color(r?1.0f:0.0f,0.25f,0.5f,1.0f);
    clear(GL_COLOR_BUFFER_BIT);
    if(clear_only){
        mark("finish",step);
        finish();
        if(err())return 12;
        mark("finished",step);
    }
    mark("read",step);
    readback(0,0,1,1,GL_RGBA,GL_UNSIGNED_BYTE,buf);
    if(err())return 13;
    mark("read_done",step);
    if(buf[0]!=(r?255:0)||buf[1]<63||buf[1]>64||buf[2]<127||buf[2]>128||buf[3]!=255)return 14;
    printf("pixel=%d|rgba=%u,%u,%u,%u\n",step,buf[0],buf[1],buf[2],buf[3]);
    return 0;
}
int main(int argc,char **argv)
{
    struct rlimit lim={0,0};
    if(getuid()==0||setrlimit(RLIMIT_CORE,&lim)||argc!=2||!getenv("EGL_PLATFORM")||
        (strcmp(getenv("EGL_PLATFORM"),"null") && strcmp(getenv("EGL_PLATFORM"),"surfaceless")))return 3;
    int cold=!strcmp(argv[1],"cold"),warm=!strcmp(argv[1],"warm");
    int control=!strcmp(argv[1],"empty"),sync=!strcmp(argv[1],"finish");
    if(!cold&&!warm&&!control&&!sync)return 3;
    mark("begin",0);
    EGLDisplay disp=eglGetDisplay(EGL_DEFAULT_DISPLAY);
    EGLint a=0,b=0,n=0;
    if(disp==EGL_NO_DISPLAY||!eglInitialize(disp,&a,&b))return 5;
    EGLConfig config;
    const EGLint props[]={EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,
        EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,EGL_NONE};
    const EGLint attr[]={EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE};
    const EGLint size[]={EGL_WIDTH,8,EGL_HEIGHT,8,EGL_NONE};
    if(!eglBindAPI(EGL_OPENGL_ES_API)||!eglChooseConfig(disp,props,&config,1,&n)||n!=1)return 6;
    EGLSurface surf=eglCreatePbufferSurface(disp,config,size);
    EGLContext ctx=eglCreateContext(disp,config,EGL_NO_CONTEXT,attr);
    if(surf==EGL_NO_SURFACE||ctx==EGL_NO_CONTEXT||!eglMakeCurrent(disp,surf,surf,ctx))return 7;
    PFNGLGETSTRINGPROC gets=(PFNGLGETSTRINGPROC)eglGetProcAddress("glGetString");
    const char *renderer=gets?(const char *)gets(GL_RENDERER):NULL;
    if(!renderer)return 8;
    fprintf(stderr,"renderer=%s\n",renderer);
    if(!strcmp(getenv("EGL_PLATFORM"),"null")){
        if(!strstr(renderer,"Adreno")||!strstr(renderer,"730"))return 8;
    }else if(!strstr(renderer,"zink")||!strstr(renderer,"Turnip")||
             (!strstr(renderer,"730")&&!strstr(renderer,"725")))return 8;
    printf("case=%s|renderer=%s|egl=%d.%d\n",argv[1],renderer,a,b);
    mark("current",0);
    delay(150);
    int loops=control?0:(cold?3:4);
    for(int i=1;i<=loops;i++){
        if(i>1)delay(cold?450:5);
        int ret=pixel_mode(i,sync);
        if(ret)return ret;
    }
    mark("destroy",0);
    if(!eglMakeCurrent(disp,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT)||
       !eglDestroyContext(disp,ctx)||!eglDestroySurface(disp,surf)||!eglTerminate(disp))return 9;
    mark("terminated",0);
    return 0;
}
