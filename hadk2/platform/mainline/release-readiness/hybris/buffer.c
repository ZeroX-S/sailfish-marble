// SPDX-License-Identifier: MIT
// Use the repaired library's local scope for every gralloc symbol. No EGL
// display, compositor instance, physical display buffer or media device.
#define _GNU_SOURCE
#include <stdio.h>
#include <stdint.h>
#include <sys/resource.h>
#include <unistd.h>
#include <string.h>
#include <dlfcn.h>

typedef const struct native_handle *Handle;
static void (*init)(int);
static void (*deinit)(void);
static int (*allocate)(int,int,int,int,Handle *,uint32_t *);
static int (*lock)(Handle,int,int,int,int,int,void **);
static int (*unlock)(Handle);
static int (*import_buffer)(Handle,Handle *);
static int (*release)(Handle,int);

static int test(int w,int h)
{
    uint32_t pitch=0;
    Handle a=NULL,b=NULL;
    void *ptr=NULL;
    int rc=0;
    int ret=0;
    const char *op="allocate";
    const uint8_t expected[]={0x11,0x44,0x77,0xff};
    if ((ret=allocate(w,h,1,0x33,&a,&pitch)) || !a || pitch<(uint32_t)w || pitch>4096) {rc=4;goto out;}
    op="lock-write";
    if ((ret=lock(a,0x30,0,0,w,h,&ptr))) {rc=5;goto out;}
    if (!ptr) {unlock(a);rc=6;goto out;}
    for (int y=0;y<h;y++) for (int x=0;x<w;x++) {
        uint8_t *p=(uint8_t*)ptr+4*((size_t)pitch*y+x);
        memcpy(p,expected,4);
        p[0]^=(uint8_t)x;p[1]^=(uint8_t)y;
    }
    op="unlock-write";
    if ((ret=unlock(a))) {rc=7;goto out;}
    op="import";
    if ((ret=import_buffer(a,&b)) || !b) {rc=8;goto out;}
    ptr=NULL;op="lock-import";
    if ((ret=lock(b,3,0,0,w,h,&ptr))) {rc=9;goto out;}
    if (!ptr) {unlock(b);rc=10;goto out;}
    op="read-import";
    for (int y=0;y<h&&!rc;y++) for (int x=0;x<w;x++) {
        uint8_t *p=(uint8_t*)ptr+4*((size_t)pitch*y+x);
        if (p[0]!=(uint8_t)(expected[0]^x) || p[1]!=(uint8_t)(expected[1]^y) ||
            p[2]!=expected[2] || p[3]!=expected[3]) {rc=11;break;}
    }
    if ((ret=unlock(b)) && !rc){op="unlock-import";rc=12;}
out:
    if (b && release(b,0) && !rc) {op="release-import";rc=13;}
    if (a && release(a,1) && !rc) {op="release-owner";rc=14;}
    if (rc) printf("buffer_error=%s|step=%d|ret=%d\n",op,rc,ret);
    else printf("buffer=pass|dims=%dx%d|stride=%u|pixels=%d|releases=2\n",w,h,pitch,w*h);
    return rc;
}
#define GET(f,n) do { Dl_info i={0};f=dlsym(lib,"hybris_gralloc_" n); \
  if(!f || !dladdr(f,&i) || !i.dli_fname || !strstr(i.dli_fname,"/libgralloc.so."))return 3; } while(0)
int main(void)
{
    struct rlimit z={0,0};
    if (getuid()==0 || setrlimit(RLIMIT_CORE,&z))return 1;
    setvbuf(stdout,NULL,_IOLBF,0);
    void *lib=dlopen("/usr/lib64/libhybris-platformcommon.so.1",RTLD_NOW|RTLD_LOCAL);
    if(!lib) {fprintf(stderr,"load_error=%s\n",dlerror());return 2;}
    GET(init,"initialize");GET(deinit,"deinitialize");GET(allocate,"allocate");
    GET(import_buffer,"import_buffer");GET(release,"release");GET(lock,"lock");GET(unlock,"unlock");
    printf("buffer_provider=libgralloc|entry=platformcommon|resolved=7\n");
    init(0);
    int rc=test(64,64);
    if(!rc) rc=test(103,67);
    deinit();
    return rc;
}
