// SPDX-License-Identifier: MIT
// Exercise the real dispatch thunks with a private client object. No display.
#include <android-config.h>
#include <cstdio>
#include <cstdlib>
#include <unistd.h>
#include <sys/resource.h>
#include <new>
#include <cstring>
#include "nativewindowbase.h"

static int windows, buffers;
struct Buffer final : BaseNativeWindowBuffer {
    Buffer() { ++buffers; }
    ~Buffer() override { --buffers; }
};

struct Window final : BaseNativeWindow {
    Window() { ++windows; }
    ~Window() override { --windows; }
    unsigned type() const override { return 1; }
    unsigned width() const override { return 320; }
    unsigned height() const override { return 240; }
    unsigned format() const override { return 1; }
    unsigned defaultWidth() const override { return 640; }
    unsigned defaultHeight() const override { return 480; }
    unsigned queueLength() const override { return 2; }
    unsigned transformHint() const override { return 0; }
    unsigned getUsage() const override { return 0x33; }
    int setBuffersFormat(int) override { return 0; }
    int setBuffersDimensions(int,int) override { return 0; }
    int setUsage(uint64_t) override { return 0; }
    int setBufferCount(int) override { return 0; }
    int setSwapInterval(int v) override { return 100+v; }
    int dequeueBuffer(BaseNativeWindowBuffer **b,int *f) override {
        *b = buffer; *f=-1; return 0;
    }
    int queueBuffer(BaseNativeWindowBuffer *b,int f) override {return b==buffer && f==-1 ? 17:-1;}
    int cancelBuffer(BaseNativeWindowBuffer *b,int f) override {return b==buffer && f==-1 ? 21:-1;}
    int lockBuffer(BaseNativeWindowBuffer *b) override {return b==buffer ? 19:-1;}
    Buffer *buffer=nullptr;
};
#define REQUIRE(cond) do{if(!(cond)){std::fprintf(stderr,"window_assertion=%d\n",__LINE__);return 9;}}while(0)
int main() {
    struct rlimit lim={0,0};
    REQUIRE(getuid()!=0 && setrlimit(RLIMIT_CORE,&lim)==0);
    for (int round=0;round<64;++round) {
        auto *w=new Window;
        auto *b=new Buffer;
        w->buffer=b;
        ANativeWindow *p=w;
        auto *q=b->getNativeBuffer();
        REQUIRE(q==static_cast<ANativeWindowBuffer *>(b));
        REQUIRE(q->common.incRef && q->common.decRef && p->common.incRef && p->common.decRef);
        REQUIRE(q->common.version==sizeof(ANativeWindowBuffer) && p->common.version==sizeof(ANativeWindow));
        for (int n=0;n<2;n++){p->common.incRef(&p->common); q->common.incRef(&q->common);}
        REQUIRE(q->width==0 && q->height==0 && q->stride==0 && !q->handle);
        REQUIRE(p->query && p->setSwapInterval && p->dequeueBuffer && p->queueBuffer && p->cancelBuffer);
        int t=-1;
        REQUIRE(p->query(p,NATIVE_WINDOW_WIDTH,&t)==0 && t==320);
        REQUIRE(p->query(p,NATIVE_WINDOW_HEIGHT,&t)==0 && t==240);
        REQUIRE(p->query(p,NATIVE_WINDOW_DEFAULT_WIDTH,&t)==0 && t==640);
        REQUIRE(p->query(p,NATIVE_WINDOW_DEFAULT_HEIGHT,&t)==0 && t==480);
        REQUIRE(p->setSwapInterval(p,2)==102);
        ANativeWindowBuffer *buf=nullptr;
        REQUIRE(p->dequeueBuffer(p,&buf,&t)==0 && buf==q && t==-1);
        REQUIRE(p->queueBuffer(p,buf,t)==17);
        REQUIRE(p->cancelBuffer(p,buf,t)==21);
        p->common.decRef(&p->common);q->common.decRef(&q->common);
        REQUIRE(windows==1 && buffers==1);
        p->common.decRef(&p->common);q->common.decRef(&q->common);
        REQUIRE(windows==0 && buffers==0);
    }
    std::printf("dispatch=pass|cycles=64|window_size=%zu|buffer_size=%zu|destroyed=128\n",sizeof(ANativeWindow),sizeof(ANativeWindowBuffer));
    return 0;
}
