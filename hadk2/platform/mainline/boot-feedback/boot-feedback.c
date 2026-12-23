/* SPDX-License-Identifier: GPL-2.0-only */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <linux/fb.h>
#include <limits.h>
#include <math.h>
#include <signal.h>
#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#include "boot-state.h"
#include "font-atlas.h"
#include "native-scanout.h"

struct sd_bus; struct sd_bus_message;
struct bus_api {
    void *lib; struct sd_bus *bus;
    double deadline;
    int (*open_system)(struct sd_bus **);
    int (*new_call)(struct sd_bus *,struct sd_bus_message **,const char *,const char *,const char *,const char *);
    int (*append)(struct sd_bus_message *,const char *,...);
    int (*call)(struct sd_bus *,struct sd_bus_message *,uint64_t,void *,struct sd_bus_message **);
    int (*enter)(struct sd_bus_message *,char,const char *);
    int (*read)(struct sd_bus_message *,const char *,...);
    struct sd_bus_message *(*message_unref)(struct sd_bus_message *);
    void (*close)(struct sd_bus *);
    struct sd_bus *(*unref)(struct sd_bus *);
};
struct framebuffer {
    int fd; unsigned char *map; size_t size;
    struct fb_fix_screeninfo fix; struct fb_var_screeninfo var;
    bool native;
    struct native_scanout scanout;
};
struct boot_report {
    const char *status,*reason;
    unsigned own_fb,handoff_fb,visible_samples,lit_samples,stage_mask;
    bool initial_verified,mce_initial_ready,master_held,resources_released;
    uint64_t started_ms,ready_ms,finished_ms;
    unsigned mce_attempts;
};
static volatile sig_atomic_t stopping;
static unsigned char glyphs[(sizeof font_codes/sizeof font_codes[0])*64*64];
static const char *wayland = "/run/display/wayland-0";

static double boottime(void)
{
    struct timespec t;
    if (clock_gettime(CLOCK_BOOTTIME,&t)) return 0;
    return t.tv_sec+t.tv_nsec/1000000000.0;
}
static void report_write(const struct boot_report *report)
{
    char boot_id[80]="unknown";
    FILE *file=fopen("/proc/sys/kernel/random/boot_id","r");
    if(file){if(!fgets(boot_id,sizeof boot_id,file))strcpy(boot_id,"unknown");fclose(file);boot_id[strcspn(boot_id,"\n")]=0;}
    file=fopen("/run/marble-boot-feedback-result.tmp","w");if(!file)return;
    fprintf(file,"format=marble-boot-feedback-v3\nboot_id=%s\nstatus=%s\nreason=%s\n",boot_id,report->status?report->status:"unknown",report->reason?report->reason:"");
    fprintf(file,"initial_verified=%u\nmce_initial_ready=%u\nvisible_samples=%u\nlit_samples=%u\nstage_mask=%u\nown_framebuffer=%u\nhandoff_framebuffer=%u\nmaster_held=%u\nresources_released=%u\nstarted_ms=%" PRIu64 "\nready_ms=%" PRIu64 "\nfinished_ms=%" PRIu64 "\n",
        report->initial_verified,report->mce_initial_ready,report->visible_samples,report->lit_samples,report->stage_mask,
        report->own_fb,report->handoff_fb,report->master_held,report->resources_released,report->started_ms,report->ready_ms,report->finished_ms);
    fprintf(file,"mce_attempts=%u\n",report->mce_attempts);
    if(fclose(file)==0)rename("/run/marble-boot-feedback-result.tmp","/run/marble-boot-feedback-result");
}
static void on_signal(int sig) { (void)sig; stopping=1; }
static bool notify_started(const char *status)
{
    const char *endpoint=getenv("NOTIFY_SOCKET");
    if(!endpoint||!*endpoint)return true;
    size_t length=strlen(endpoint);struct sockaddr_un address={.sun_family=AF_UNIX};
    if(length>=sizeof address.sun_path||(endpoint[0]!='/'&&endpoint[0]!='@'))return false;
    memcpy(address.sun_path,endpoint,length+1);
    socklen_t address_size=(socklen_t)(offsetof(struct sockaddr_un,sun_path)+length+1);
    if(endpoint[0]=='@'){address.sun_path[0]=0;address_size--;}
    char message[256];int bytes=snprintf(message,sizeof message,"READY=1\nSTATUS=%s",status);
    if(bytes<0||(size_t)bytes>=sizeof message)return false;
    int fd=socket(AF_UNIX,SOCK_DGRAM|SOCK_CLOEXEC|SOCK_NONBLOCK,0);if(fd<0)return false;
    ssize_t sent=sendto(fd,message,(size_t)bytes,MSG_NOSIGNAL,(const struct sockaddr *)&address,address_size);
    close(fd);return sent==bytes;
}
static bool socket_exists(void)
{
    struct stat st;
    return !lstat(wayland,&st) && S_ISSOCK(st.st_mode);
}
static bool load_font(void)
{
    size_t pos=0;
    for (size_t i=0;i+1<sizeof font_rle;i+=2) {
        size_t n=font_rle[i];
        if (!n || n>sizeof glyphs-pos) return false;
        memset(glyphs+pos,font_rle[i+1],n);pos+=n;
    }
    return pos==sizeof glyphs;
}
static bool bus_load(struct bus_api *b)
{
    memset(b,0,sizeof *b);
    b->lib=dlopen("libsystemd.so.0",RTLD_NOW|RTLD_LOCAL);
    if (!b->lib) return false;
#define LOAD(field,symbol) do { *(void **)(&b->field)=dlsym(b->lib,symbol); if (!b->field) goto fail; } while (0)
    LOAD(open_system,"sd_bus_open_system");LOAD(new_call,"sd_bus_message_new_method_call");
    LOAD(append,"sd_bus_message_append");LOAD(call,"sd_bus_call");
    LOAD(enter,"sd_bus_message_enter_container");LOAD(read,"sd_bus_message_read");
    LOAD(message_unref,"sd_bus_message_unref");LOAD(close,"sd_bus_close");LOAD(unref,"sd_bus_unref");
#undef LOAD
    return true;
fail:
    dlclose(b->lib);memset(b,0,sizeof *b);return false;
}
static bool bus_connect(struct bus_api *b)
{
    return b->bus || (b->lib && b->open_system(&b->bus)>=0);
}
static int bus_call(struct bus_api *b,struct sd_bus_message *request,struct sd_bus_message **reply)
{
    uint64_t timeout=300000;
    if(b->deadline){
        double remaining=b->deadline-boottime();
        if(remaining<=0)return -ETIMEDOUT;
        if(remaining<0.3)timeout=(uint64_t)(remaining*1000000);
        if(!timeout)return -ETIMEDOUT;
    }
    int result=b->call(b->bus,request,timeout,NULL,reply);
    if(result==-ENOTCONN||result==-ECONNRESET||result==-EPIPE||result==-ESHUTDOWN){
        b->close(b->bus);b->unref(b->bus);b->bus=NULL;
    }
    if(b->deadline&&boottime()>=b->deadline)return -ETIMEDOUT;
    return result;
}
static void bus_release(struct bus_api *b)
{
    if (b->bus) { b->close(b->bus);b->unref(b->bus);b->bus=NULL; }
    if (b->lib) { dlclose(b->lib);b->lib=NULL; }
}
static bool unit_state(struct bus_api *b,const char *unit,char *out,size_t size)
{
    char path[512]="/org/freedesktop/systemd1/unit/";
    size_t n=strlen(path);
    for (const unsigned char *p=(const unsigned char *)unit;*p;p++) {
        if (n+4>=sizeof path) return false;
        if ((*p>='a'&&*p<='z')||(*p>='A'&&*p<='Z')||(*p>='0'&&*p<='9')) path[n++]=(char)*p;
        else { int written=snprintf(path+n,sizeof path-n,"_%02x",*p);if (written!=3) return false;n+=3; }
    }
    path[n]=0;
    struct sd_bus_message *request=NULL,*reply=NULL;
    bool ok=false;const char *value=NULL;
    if (!bus_connect(b)) return false;
    if (b->new_call(b->bus,&request,"org.freedesktop.systemd1",path,"org.freedesktop.DBus.Properties","Get")<0) goto out;
    if (b->append(request,"ss","org.freedesktop.systemd1.Unit","ActiveState")<0) goto out;
    if (bus_call(b,request,&reply)<0) goto out;
    if (b->enter(reply,'v',"s")<=0 || b->read(reply,"s",&value)<=0 || !value || strlen(value)>=size) goto out;
    strcpy(out,value);ok=true;
out:
    if (request) b->message_unref(request);
    if (reply) b->message_unref(reply);
    return ok;
}
static bool mce_request_to(struct bus_api *b,const char *owner,const char *method)
{
    struct sd_bus_message *request=NULL,*reply=NULL;
    bool ok=false;
    if (!bus_connect(b)) return false;
    if (b->new_call(b->bus,&request,owner,"/com/nokia/mce/request","com.nokia.mce.request",method)>=0)
        ok=bus_call(b,request,&reply)>=0;
    if (request) b->message_unref(request);
    if (reply) b->message_unref(reply);
    return ok;
}
static bool mce_request(struct bus_api *b,const char *method)
{
    return mce_request_to(b,"com.nokia.mce",method);
}
static bool mce_display_on_to(struct bus_api *b,const char *owner)
{
    struct sd_bus_message *request=NULL,*reply=NULL;const char *state=NULL;bool on=false;
    if(!bus_connect(b))return false;
    if(b->new_call(b->bus,&request,owner,"/com/nokia/mce/request","com.nokia.mce.request","get_display_status")>=0&&
       bus_call(b,request,&reply)>=0&&b->read(reply,"s",&state)>0&&state)
        on=!strcmp(state,"on");
    if(request)b->message_unref(request);
    if(reply)b->message_unref(reply);
    return on;
}
static bool mce_display_on(struct bus_api *b)
{
    return mce_display_on_to(b,"com.nokia.mce");
}
static bool mce_owner(struct bus_api *b,char *out,size_t size)
{
    struct sd_bus_message *request=NULL,*reply=NULL;const char *owner=NULL;bool ok=false;
    if(!bus_connect(b))return false;
    if(b->new_call(b->bus,&request,"org.freedesktop.DBus","/org/freedesktop/DBus","org.freedesktop.DBus","GetNameOwner")>=0&&
       b->append(request,"s","com.nokia.mce")>=0&&bus_call(b,request,&reply)>=0&&
       b->read(reply,"s",&owner)>0&&owner&&owner[0]==':'&&strlen(owner)<size){strcpy(out,owner);ok=true;}
    if(request)b->message_unref(request);
    if(reply)b->message_unref(reply);
    return ok;
}
/* Unknown means retry without issuing any display request. */
static int initial_display_safe(struct bus_api *b)
{
    char state[24];
    if(stopping||socket_exists())return 0;
    if(!unit_state(b,boot_units[ANDROID],state,sizeof state))return -1;
    if(stopping||socket_exists())return 0;
    if(strcmp(state,"inactive"))return !strcmp(state,"unknown")?-1:0;
    return boottime()<b->deadline?1:-1;
}
static bool initial_display_wait(struct bus_api *b,double deadline,char *pause_owner,size_t owner_size,
                                 unsigned *attempts,const char **reason)
{
    double previous=b->deadline;b->deadline=deadline;bool ready=false;
    *reason="mce-display-not-ready";
    while(!stopping&&boottime()<deadline){
        int safe=initial_display_safe(b);
        if(!safe){*reason="android-or-desktop-already-starting";break;}
        char owner[256];(*attempts)++;
        /* One MCE process must acknowledge ON, pause and status together.
         * A restart invalidates its unique bus name, so retry a fresh owner. */
        if(safe>0&&mce_owner(b,owner,sizeof owner)&&!stopping&&mce_request_to(b,owner,"req_display_state_on")&&
           !stopping&&mce_request_to(b,owner,"req_display_blanking_pause")){
            if(strlen(owner)>=owner_size)break;
            strcpy(pause_owner,owner);
            if(!stopping&&mce_display_on_to(b,owner)){
                safe=initial_display_safe(b);
                if(safe>0){ready=true;break;}
                if(!safe){*reason="android-or-desktop-already-starting";break;}
            }
        }
        double remaining=deadline-boottime();
        if(remaining<=0||stopping)break;
        long ns=remaining<0.1?(long)(remaining*1000000000):100000000;
        struct timespec pause={0,ns};nanosleep(&pause,NULL);
    }
    if(stopping)*reason="stopping";
    b->deadline=previous;return ready;
}
static void initial_pause_cancel(struct bus_api *b,const char *owner)
{
    double previous=b->deadline;b->deadline=boottime()+0.3;
    if(*owner)(void)mce_request_to(b,owner,"req_display_cancel_blanking_pause");
    b->deadline=previous;
}
static void snapshot(struct bus_api *bus,struct boot_snapshot *s)
{
    memset(s,0,sizeof *s);s->wayland_socket=socket_exists();
    for (unsigned i=0;i<UNIT_COUNT;i++)
        if (!unit_state(bus,boot_units[i],s->active[i],sizeof s->active[i])) strcpy(s->active[i],"unknown");
}
static bool framebuffer_open(struct framebuffer *f,bool write_access)
{
    memset(f,0,sizeof *f);f->fd=-1;
    f->fd=open("/dev/fb0",(write_access?O_RDWR:O_RDONLY)|O_CLOEXEC);
    if (f->fd<0) return false;
    if (ioctl(f->fd,FBIOGET_FSCREENINFO,&f->fix)||ioctl(f->fd,FBIOGET_VSCREENINFO,&f->var)) goto fail;
    if (f->var.xres<320 || f->var.xres>4096 || f->var.yres<480 || f->var.yres>4096 ||
        f->var.bits_per_pixel!=32 || f->fix.type!=FB_TYPE_PACKED_PIXELS || f->fix.visual!=FB_VISUAL_TRUECOLOR ||
        f->var.red.length!=8 || f->var.green.length!=8 || f->var.blue.length!=8 ||
        f->var.red.offset>24 || f->var.green.offset>24 || f->var.blue.offset>24 ||
        (f->var.transp.length && (f->var.transp.length!=8 || f->var.transp.offset>24)) ||
        f->var.red.msb_right || f->var.green.msb_right || f->var.blue.msb_right ||
        f->fix.line_length<(uint64_t)(f->var.xres+f->var.xoffset)*4 ||
        (uint64_t)f->fix.line_length*(f->var.yres+f->var.yoffset)>f->fix.smem_len ||
        f->fix.smem_len>64*1024*1024) goto fail;
    printf("marble_boot_feedback_fb=ready|access=%s|width=%u|height=%u|stride=%u\n",
           write_access?"write":"read-only",f->var.xres,f->var.yres,f->fix.line_length);
    if (!write_access) return true;
    f->size=f->fix.smem_len;
    f->map=mmap(NULL,f->size,PROT_READ|PROT_WRITE,MAP_SHARED,f->fd,0);
    if (f->map==MAP_FAILED) { f->map=NULL;goto fail; }
    return true;
fail:
    close(f->fd);f->fd=-1;return false;
}
static void framebuffer_close(struct framebuffer *f)
{
    if(f->native){native_release(&f->scanout);return;}
    if (f->map) munmap(f->map,f->size);
    if (f->fd>=0) close(f->fd);
}
static bool native_framebuffer_open(struct framebuffer *f)
{
    memset(f,0,sizeof *f);f->fd=-1;
    if(!native_allocate(&f->scanout))return false;
    f->native=true;f->fd=f->scanout.fd;f->map=f->scanout.pixels;f->size=f->scanout.bytes;
    f->fix.line_length=f->scanout.pitch;f->fix.smem_len=f->scanout.bytes;
    f->var.xres=f->scanout.width;f->var.yres=f->scanout.height;f->var.bits_per_pixel=32;
    f->var.red.offset=16;f->var.green.offset=8;f->var.blue.offset=0;
    return true;
}
static void boot_lamp_on(void)
{
    /* A temporary early-boot level. MCE owns brightness after its own startup. */
    const char *root="/sys/class/backlight/ae94000.dsi.0/";
    char path[160];snprintf(path,sizeof path,"%sbl_power",root);
    FILE *file=fopen(path,"w");if(file){fputs("0\n",file);fclose(file);}
    snprintf(path,sizeof path,"%sbrightness",root);unsigned current=0;
    file=fopen(path,"r");if(file){if(fscanf(file,"%u",&current)!=1)current=0;fclose(file);}
    if(!current){file=fopen(path,"w");if(file){fputs("400\n",file);fclose(file);}}
}
static void boot_lamp_off(void)
{
    FILE *file=fopen("/sys/class/backlight/ae94000.dsi.0/brightness","w");
    if(file){fputs("0\n",file);fclose(file);}
}
static bool boot_lamp_lit(void)
{
    unsigned power=4,level=0;
    FILE *file=fopen("/sys/class/backlight/ae94000.dsi.0/bl_power","r");
    if(file){if(fscanf(file,"%u",&power)!=1)power=4;fclose(file);}
    file=fopen("/sys/class/backlight/ae94000.dsi.0/brightness","r");
    if(file){if(fscanf(file,"%u",&level)!=1)level=0;fclose(file);}
    return power==0&&level>0;
}
static uint32_t blend(uint32_t old,uint32_t color,unsigned alpha)
{
    uint32_t mixed=0;
    for(unsigned shift=0;shift<24;shift+=8)
        mixed|=(((((color>>shift)&255)*alpha+((old>>shift)&255)*(255-alpha)+127)/255)<<shift);
    return mixed;
}
static void rounded_rect(uint32_t *p,unsigned w,unsigned h,double x,double y,double rw,double rh,double r,uint32_t color)
{
    if(rw<=0||rh<=0)return;
    r=fmin(r,fmin(rw/2,rh/2));
    int x0=(int)floor(x)-1,x1=(int)ceil(x+rw)+1,y0=(int)floor(y)-1,y1=(int)ceil(y+rh)+1;
    if(x0<0)x0=0;
    if(y0<0)y0=0;
    if(x1>(int)w)x1=(int)w;
    if(y1>(int)h)y1=(int)h;
    for(int yy=y0;yy<y1;yy++)for(int xx=x0;xx<x1;xx++){
        double dx=fmax(fabs(xx+0.5-x-rw/2)-(rw/2-r),0);
        double dy=fmax(fabs(yy+0.5-y-rh/2)-(rh/2-r),0);
        double coverage=fmin(fmax(r+0.5-hypot(dx,dy),0),1);
        size_t pos=(size_t)yy*w+(unsigned)xx;
        p[pos]=blend(p[pos],color,(unsigned)(coverage*255));
    }
}
static unsigned glyph_index(const char **text)
{
    const unsigned char *p=(const unsigned char *)*text;
    uint32_t code=*p;unsigned bytes=1;
    if(*p>=0xc2&&*p<=0xdf){code=*p&31;bytes=2;}
    else if(*p>=0xe0&&*p<=0xef){code=*p&15;bytes=3;}
    else if(*p>=0xf0&&*p<=0xf4){code=*p&7;bytes=4;}
    else if(*p>=0x80)code='?';
    for(unsigned i=1;i<bytes;i++){
        if(!p[i]||(p[i]&0xc0)!=0x80){bytes=1;code='?';break;}
        code=(code<<6)|(p[i]&63);
    }
    *text+=bytes;
    size_t lo=0,hi=sizeof font_codes/sizeof font_codes[0];
    while(lo<hi){size_t mid=lo+(hi-lo)/2;if(font_codes[mid]<code)lo=mid+1;else hi=mid;}
    return lo<sizeof font_codes/sizeof font_codes[0]&&font_codes[lo]==code?(unsigned)lo:'?'-32;
}
static int text_width(const char *s,unsigned scale)
{
    int result=0;
    while(*s){unsigned c=glyph_index(&s);result+=(font_advances[c]+1)*(int)scale/100;}
    return result;
}
static void text_draw(uint32_t *pixels,unsigned w,unsigned h,int x,int y,const char *text,unsigned scale,uint32_t color)
{
    if (!scale) return;
    while(*text){
        unsigned c=glyph_index(&text);
        unsigned cw=(font_advances[c]+1)*scale/100,ch=64*scale/100;
        for (unsigned yy=0;yy<ch;yy++) for (unsigned xx=0;xx<cw;xx++) {
            int dx=x+(int)xx,dy=y+(int)yy;
            if (dx<0||dy<0||(unsigned)dx>=w||(unsigned)dy>=h) continue;
            unsigned sx=xx*100/scale,sy=yy*100/scale;
            if (sx>=64||sy>=64) continue;
            unsigned alpha=glyphs[c*4096+sy*64+sx];if (!alpha)continue;
            size_t pos=(size_t)dy*w+(unsigned)dx;
            pixels[pos]=blend(pixels[pos],color,alpha);
        }
        x+=(int)cw;
    }
}
static void centered(uint32_t *p,unsigned w,unsigned h,int y,const char *s,unsigned scale,uint32_t color)
{
    unsigned use=scale;
    while (use>20 && text_width(s,use)>(int)w-96) use--;
    text_draw(p,w,h,((int)w-text_width(s,use))/2,y,s,use,color);
}
static void render_indicator(uint32_t *p,unsigned w,unsigned h,struct boot_status status,unsigned tick)
{
    const uint32_t bg=0x0b0c0e,accent=status.slow?0xe9c46a:0xa8c7fa;
    int y0=(int)(h*0.49)-4,y1=y0+24;
    if(y0<0)y0=0;
    if(y1>(int)h)y1=(int)h;
    for(int y=y0;y<y1;y++)for(unsigned x=0;x<w;x++)p[(size_t)y*w+x]=bg;
    double width=w*0.44,left=(w-width)/2,top=h*0.49,thickness=w/90.0;
    rounded_rect(p,w,h,left,top,width,thickness,thickness/2,0x252b33);
    double t=fmod(tick/20.0,2.4)/2.4;
    double length=0.14+0.22*(0.5-0.5*cos(6.283185307179586*t));
    double eased=t*t*(3-2*t),x=-length+(1+length)*eased;
    double a=fmax(x,0),b=fmin(x+length,1);
    if(b>a)rounded_rect(p,w,h,left+a*width,top,(b-a)*width,thickness,thickness/2,accent);
}
static void render(uint32_t *p,unsigned w,unsigned h,struct boot_status status,unsigned elapsed,unsigned tick)
{
    const uint32_t bg=0x0b0c0e,primary=0xe8eaed,secondary=0x9aa0a6,error=0xf2b8b5;
    const double scale=w/1080.0;
    for(size_t i=0;i<(size_t)w*h;i++)p[i]=bg;
    if(status.failed||status.timed_out){
        centered(p,w,h,(int)(h*0.355),"Sailfish OS",(unsigned)(140*scale),primary);
        double cx=w/2.0,cy=h*0.475,r=38*scale,stroke=3*scale;
        for(int yy=(int)(cy-r-2);yy<=(int)(cy+r+2);yy++)for(int xx=(int)(cx-r-2);xx<=(int)(cx+r+2);xx++){
            if(xx<0||yy<0||(unsigned)xx>=w||(unsigned)yy>=h)continue;
            double d=fabs(hypot(xx+0.5-cx,yy+0.5-cy)-r),coverage=fmin(fmax(stroke/2+0.5-d,0),1);
            size_t pos=(size_t)yy*w+(unsigned)xx;p[pos]=blend(p[pos],error,(unsigned)(coverage*255));
        }
        rounded_rect(p,w,h,cx-2.5*scale,cy-17*scale,5*scale,24*scale,2.5*scale,error);
        rounded_rect(p,w,h,cx-2.5*scale,cy+15*scale,5*scale,5*scale,2.5*scale,error);
        centered(p,w,h,(int)(h*0.52),status.failed?"启动未完成":"等待超时",(unsigned)(110*scale),primary);
        centered(p,w,h,(int)(h*0.565),status.failed?boot_error_caption(status.unit):"正在等待系统服务",(unsigned)(80*scale),secondary);
        centered(p,w,h,(int)(h*0.645),"连接 USB 可查看诊断信息",(unsigned)(72*scale),secondary);
    }else{
        centered(p,w,h,(int)(h*0.405),"Sailfish OS",(unsigned)(145*scale),primary);
        render_indicator(p,w,h,status,tick);
        centered(p,w,h,(int)(h*0.53),boot_stage_caption(status.stage),(unsigned)(90*scale),primary);
        char detail[128];snprintf(detail,sizeof detail,"已用时 %u 秒",elapsed);
        centered(p,w,h,(int)(h*0.57),detail,(unsigned)(72*scale),secondary);
        if(status.slow)centered(p,w,h,(int)(h*0.63),"启动时间较长，正在等待系统服务",(unsigned)(72*scale),0xe9c46a);
    }
}
static void present(const struct framebuffer *f,const uint32_t *pixels,unsigned first,unsigned end)
{
    if(end>f->var.yres)end=f->var.yres;
    for (unsigned y=first;y<end;y++) {
        uint32_t *out=(uint32_t *)(f->map+(size_t)(y+f->var.yoffset)*f->fix.line_length)+f->var.xoffset;
        if(f->var.red.offset==16&&f->var.green.offset==8&&f->var.blue.offset==0&&!f->var.transp.length){
            memcpy(out,pixels+(size_t)y*f->var.xres,(size_t)f->var.xres*4);continue;
        }
        for (unsigned x=0;x<f->var.xres;x++) {
            uint32_t v=pixels[(size_t)y*f->var.xres+x];
            out[x]=((v>>16)&255)<<f->var.red.offset | ((v>>8)&255)<<f->var.green.offset | (v&255)<<f->var.blue.offset;
            if(f->var.transp.length)out[x]|=255u<<f->var.transp.offset;
        }
    }
    if(f->native)native_dirty(&f->scanout,first,end);
}
static void status_file(struct boot_status s,unsigned elapsed)
{
    FILE *f=fopen("/run/marble-boot-feedback/status.tmp","w");if (!f)return;
    fprintf(f,"stage=%u\ntext=%s\nelapsed=%u\nfailed=%u\ntimed_out=%u\nunit=%s\n",s.stage,boot_stage_text(s.stage),elapsed,s.failed,s.timed_out,s.unit?s.unit:"");
    if (fclose(f)==0) rename("/run/marble-boot-feedback/status.tmp","/run/marble-boot-feedback/status");
}
static int observe(bool probe)
{
    struct framebuffer f;
    if (!framebuffer_open(&f,false)) { perror("read framebuffer");return 1; }
    framebuffer_close(&f);
    if (probe)return native_observe();
    if(native_observe())return 1;
    struct bus_api bus;
    if (!bus_load(&bus)) { fputs("marble_boot_feedback=blocked|reason=systemd-bus-ABI\n",stderr);return 1; }
    struct boot_snapshot s;snapshot(&bus,&s);
    printf("mce_display_on_read_only=%u|mce_power_requests=0\n",mce_display_on(&bus));
    unsigned known=0;
    for (unsigned i=0;i<UNIT_COUNT;i++) {
        printf("boot_feedback_observed_unit=%s|active=%s\n",boot_units[i],s.active[i]);
        known+=strcmp(s.active[i],"unknown")!=0;
    }
    struct boot_status result=boot_evaluate(&s,(unsigned)boottime());
    printf("boot_feedback_observe=ready|known=%u/%u|stage=%u|desktop_ready=%u|framebuffer_writes=0|mce_power_requests=0\n",known,UNIT_COUNT,result.stage,result.done);
    bus_release(&bus);return known==UNIT_COUNT?0:1;
}
static int preview(const char *file,const char *stage,unsigned tick)
{
    struct boot_status s={.stage=3};unsigned elapsed=23;
    if (!strcmp(stage,"failure")) { s.failed=true;s.unit=boot_units[HWC_SESSION]; }
    else if (!strcmp(stage,"timeout")) { s.timed_out=true;elapsed=420; }
    else if (!strcmp(stage,"slow")) { s.slow=true;elapsed=105; }
    else if (strcmp(stage,"progress"))return 2;
    const unsigned w=1080,h=2400;
    uint32_t *pixels=calloc((size_t)w*h,sizeof *pixels);if(!pixels)return 1;
    render(pixels,w,h,s,elapsed,tick);
    FILE *f=fopen(file,"wb");if(!f){free(pixels);return 1;}
    fprintf(f,"P6\n%u %u\n255\n",w,h);
    for(size_t i=0;i<(size_t)w*h;i++){
        unsigned char rgb[]={(unsigned char)(pixels[i]>>16),(unsigned char)(pixels[i]>>8),(unsigned char)pixels[i]};
        if(fwrite(rgb,1,3,f)!=3){fclose(f);free(pixels);return 1;}
    }
    int result=fclose(f)?1:0;free(pixels);return result;
}
static int run(void)
{
    if (geteuid()!=0 || access("/run/marble-hardware",F_OK)) return 1;
    if (socket_exists()) { puts("marble_boot_feedback=skipped|reason=desktop-already-running|framebuffer_writes=0|mce_calls=0");return notify_started("Desktop already running")?0:1; }
    struct boot_report report={.status="starting",.started_ms=(uint64_t)(boottime()*1000)};report_write(&report);
    struct bus_api bus;if(!bus_load(&bus)){report.status="unavailable";report.reason="systemd-bus-ABI";report.resources_released=true;report_write(&report);return 1;}
    signal(SIGTERM,on_signal);signal(SIGINT,on_signal);
    struct framebuffer fb;bool opened=false;
    double start=boottime();
    /* Keep all initial bus calls inside a shared budget, leaving two seconds
     * for scanout/release/READY before systemd's 12-second start limit. */
    double initial_deadline=start+10;bus.deadline=initial_deadline;
    while(!stopping && boottime()-start<8) {
        if(socket_exists()){
            bus_release(&bus);report.status="skipped";report.reason="desktop-started-while-waiting";report.resources_released=true;report_write(&report);
            return notify_started("Desktop already running")?0:1;
        }
        if(native_framebuffer_open(&fb)){opened=true;break;}
        struct timespec pause={0,200000000};nanosleep(&pause,NULL);
    }
    if(!opened){
        bus_release(&bus);report.status="unavailable";report.reason="native-scanout-not-ready-or-owned";report.resources_released=true;report.finished_ms=(uint64_t)(boottime()*1000);report_write(&report);
        puts("marble_boot_feedback=unavailable|reason=native-scanout-not-ready-or-owned|boot_services_unchanged=1");return notify_started("Native scanout unavailable; continue boot")?0:1;
    }
    uint32_t *pixels=calloc((size_t)fb.var.xres*fb.var.yres,sizeof *pixels);
    if(!pixels){
        framebuffer_close(&fb);bus_release(&bus);report.status="unavailable";report.reason="canvas-allocation";report.resources_released=true;report_write(&report);return 1;
    }
    struct boot_snapshot initial;snapshot(&bus,&initial);
    struct boot_status first=boot_evaluate(&initial,(unsigned)boottime());
    render(pixels,fb.var.xres,fb.var.yres,first,(unsigned)boottime(),0);present(&fb,pixels,0,fb.var.yres);
    char pause_owner[256]="";const char *initial_reason=NULL;
    bool initial_display_ready=initial_display_wait(&bus,fmin(initial_deadline,boottime()+3),
        pause_owner,sizeof pause_owner,&report.mce_attempts,&initial_reason);
    bool pause_held=*pause_owner!=0;
    bool armed=initial_display_ready&&!stopping&&boottime()<initial_deadline&&native_arm(&fb.scanout);
    if(!armed){
        initial_pause_cancel(&bus,pause_owner);
        report.status="unavailable";report.reason=!initial_display_ready?initial_reason:"native-scanout-not-confirmed";
        report.own_fb=fb.scanout.fb_id;report.mce_initial_ready=initial_display_ready;
        free(pixels);framebuffer_close(&fb);bus_release(&bus);
        report.resources_released=true;report.finished_ms=(uint64_t)(boottime()*1000);report_write(&report);
        printf("marble_boot_feedback=unavailable|reason=%s|mce_attempts=%u|boot_services_unchanged=1\n",report.reason,report.mce_attempts);return notify_started("Native scanout unavailable; continue boot")?0:1;
    }
    bus.deadline=0;
    boot_lamp_on();
    printf("marble_boot_scanout=verified|width=%u|height=%u|connector=%u|crtc=%u|framebuffer=%u|drm_master=released\n",
        fb.var.xres,fb.var.yres,fb.scanout.connector,fb.scanout.crtc,fb.scanout.fb_id);
    if(!notify_started("Boot picture scanout verified; DRM master released")){
        report.status="unavailable";report.reason="systemd-notify-failed";report.initial_verified=armed;report.own_fb=fb.scanout.fb_id;
        initial_pause_cancel(&bus,pause_owner);
        free(pixels);framebuffer_close(&fb);bus_release(&bus);report.resources_released=true;report_write(&report);return 1;
    }
    report.status="running";report.initial_verified=true;report.mce_initial_ready=initial_display_ready;report.own_fb=fb.scanout.fb_id;report.ready_ms=(uint64_t)(boottime()*1000);report_write(&report);
    unsigned last_stage=99,last_elapsed=UINT_MAX;bool failure_logged=false;
    struct boot_status painted={0};
    double next_bus=0,next_pause=boottime()+20,failure_started=0;
    unsigned visible_samples=0,lit_samples=0,observed_stages=0,handoff_fb=0;bool handed_off=false;
    struct boot_snapshot snap={0};struct boot_status state={0};
    struct native_view view=native_view_query(&fb.scanout);
    while(!stopping){
        double now=boottime();unsigned elapsed=(unsigned)now;
        if(now>=next_bus){
            snapshot(&bus,&snap);view=native_view_query(&fb.scanout);next_bus=boottime()+0.5;
            if(view.known&&view.active&&view.ours){visible_samples++;if(boot_lamp_lit())lit_samples++;}
        }
        state=boot_evaluate(&snap,elapsed);
        if(native_handoff(state.done,view)){
            handed_off=true;handoff_fb=view.other_fb;
            printf("marble_boot_feedback=handoff|wayland_socket=present|display_service=active|foreign_framebuffer=%u|own_framebuffer_absent=1|crtc_active=1|framebuffer_writes_stopped=1\n",handoff_fb);
            break;
        }
        state=boot_wait_for_present(state,elapsed);
        if(now>=next_pause){
            bool on=mce_request(&bus,"req_display_state_on");
            bool held=mce_request(&bus,"req_display_blanking_pause");pause_held=pause_held||held;
            printf("marble_boot_feedback_display=keep-on|mce_on=%u|mce_pause=%u\n",on,held);
            next_pause=boottime()+(held?20:1);
        }
        observed_stages|=1u<<state.stage;
        if(state.stage!=last_stage){printf("marble_boot_feedback_stage=%u|text=%s|elapsed=%u\n",state.stage,boot_stage_text(state.stage),elapsed);last_stage=state.stage;}
        if((state.failed||state.timed_out)&&!failure_logged){
            printf("marble_boot_feedback_error=shown-to-framebuffer|kind=%s|unit=%s|elapsed=%u\n",state.failed?"unit-failed":"timeout",state.unit?state.unit:"none",elapsed);
            failure_started=now;failure_logged=true;
        }
        unsigned tick=(unsigned)(now*20);
        bool changed=elapsed!=last_elapsed||painted.stage!=state.stage||painted.failed!=state.failed||painted.timed_out!=state.timed_out||painted.slow!=state.slow||painted.unit!=state.unit;
        if(changed){
            render(pixels,fb.var.xres,fb.var.yres,state,elapsed,tick);present(&fb,pixels,0,fb.var.yres);
            status_file(state,elapsed);last_elapsed=elapsed;painted=state;
        }else if(!state.failed&&!state.timed_out){
            render_indicator(pixels,fb.var.xres,fb.var.yres,state,tick);
            unsigned top=(unsigned)(fb.var.yres*0.49);present(&fb,pixels,top>4?top-4:0,top+20);
        }
        if(failure_logged&&now-failure_started>=60){puts("marble_boot_feedback=failure-timeout|pause_released=1|automatic_reboot=0");break;}
        struct timespec pause={0,50000000};nanosleep(&pause,NULL);
    }
    /* Re-emit startup facts after journald is ready; early stdout can be lost. */
    printf("marble_boot_scanout_summary=ready|initial_verified=%u|mce_initial_ready=%u|visible_samples=%u|lit_samples=%u|stage_mask=%u|own_framebuffer=%u|handoff_framebuffer=%u|handoff=%u|master_held=%u\n",
        armed,initial_display_ready,visible_samples,lit_samples,observed_stages,fb.scanout.fb_id,handoff_fb,handed_off,fb.scanout.master);
    if(handed_off&&!stopping){struct timespec grace={3,0};nanosleep(&grace,NULL);}
    if(!handed_off){
        bool off=mce_request(&bus,"req_display_state_off");
        struct native_view final_view=native_view_query(&fb.scanout);
        if(!off&&final_view.known&&final_view.ours)boot_lamp_off();
    }
    if(pause_held)(void)mce_request(&bus,"req_display_cancel_blanking_pause");
    free(pixels);framebuffer_close(&fb);bus_release(&bus);
    report.status=handed_off?"handoff-complete":failure_logged?"startup-error":"stopped";
    report.visible_samples=visible_samples;report.lit_samples=lit_samples;report.stage_mask=observed_stages;report.handoff_fb=handoff_fb;
    report.master_held=fb.scanout.master;report.resources_released=true;report.finished_ms=(uint64_t)(boottime()*1000);report_write(&report);
    puts("marble_boot_feedback=stopped|display_resource_released=1|services_changed=0");return 0;
}
int main(int argc,char **argv)
{
    setvbuf(stdout,NULL,_IOLBF,0);
    if(!load_font())return 1;
    if(argc==2&&!strcmp(argv[1],"--probe"))return observe(true);
    if(argc==2&&!strcmp(argv[1],"--observe"))return observe(false);
    if(argc==2&&!strcmp(argv[1],"--native-probe"))return native_observe();
    if(argc==2&&!strcmp(argv[1],"--run"))return run();
    if((argc==4||argc==5)&&!strcmp(argv[1],"--preview")){
        char *end=NULL;unsigned long tick=argc==5?strtoul(argv[4],&end,10):16;
        if(tick>100000||(argc==5&&(!*argv[4]||*end)))return 2;
        return preview(argv[2],argv[3],(unsigned)tick);
    }
    fprintf(stderr,"Usage: %s --probe|--native-probe|--observe|--run|--preview OUTPUT.ppm progress|failure|timeout|slow [FRAME]\n",argv[0]);return 2;
}
