/* SPDX-License-Identifier: GPL-2.0-only */
#define clock_gettime readiness_clock_gettime
#define nanosleep readiness_nanosleep
#define lstat readiness_lstat
#define main feedback_candidate_main
#include "boot-feedback.c"
#undef main
#undef lstat
#undef nanosleep
#undef clock_gettime
#include <assert.h>
#include <stdarg.h>

struct sd_bus { unsigned id; };
struct sd_bus_message { char method[80],destination[256],value[256]; };
static struct {
    double now,owner_at,display_at,android_at,socket_at,latency;
    unsigned owner,owner_queries,on,pause,status,cancel,calls,unknown,opens,closes;
    unsigned on_owner,pause_owner,restart_after,disconnects;
    const char *fail_once;
    bool timeout,stop_on;
} model;
static struct sd_bus connection;
static unsigned groups;

int readiness_clock_gettime(clockid_t id,struct timespec *value)
{
    assert(id==CLOCK_BOOTTIME);
    value->tv_sec=(time_t)model.now;
    value->tv_nsec=(long)((model.now-value->tv_sec)*1000000000);
    return 0;
}
int readiness_nanosleep(const struct timespec *duration,struct timespec *remaining)
{
    (void)remaining;assert(duration->tv_sec==0&&duration->tv_nsec>=0&&duration->tv_nsec<=100000000);
    model.now+=duration->tv_nsec/1000000000.0;
    return 0;
}
int readiness_lstat(const char *path,struct stat *value)
{
    assert(!strcmp(path,"/run/display/wayland-0"));
    if(model.now>=model.socket_at){memset(value,0,sizeof *value);value->st_mode=S_IFSOCK;return 0;}
    errno=ENOENT;return -1;
}
static int fake_open(struct sd_bus **bus)
{
    model.opens++;*bus=&connection;return 0;
}
static void fake_close(struct sd_bus *bus){assert(bus==&connection);model.closes++;}
static struct sd_bus *fake_unref(struct sd_bus *bus){assert(bus==&connection);return NULL;}
static int fake_new(struct sd_bus *bus,struct sd_bus_message **message,const char *destination,
                    const char *path,const char *interface,const char *method)
{
    (void)path;(void)interface;assert(bus==&connection);
    *message=calloc(1,sizeof **message);assert(*message);
    assert(strlen(destination)<sizeof (*message)->destination&&strlen(method)<sizeof (*message)->method);
    strcpy((*message)->destination,destination);strcpy((*message)->method,method);return 0;
}
static int fake_append(struct sd_bus_message *message,const char *format,...)
{
    (void)message;assert(!strcmp(format,"s")||!strcmp(format,"ss"));return 0;
}
static struct sd_bus_message *fake_message_unref(struct sd_bus_message *message){free(message);return NULL;}
static int fake_enter(struct sd_bus_message *message,char type,const char *contents)
{
    (void)message;assert(type=='v'&&!strcmp(contents,"s"));return 1;
}
static int fake_read(struct sd_bus_message *message,const char *format,...)
{
    assert(!strcmp(format,"s"));va_list args;va_start(args,format);const char **value=va_arg(args,const char **);va_end(args);
    *value=message->value;return 1;
}
static int fake_call(struct sd_bus *bus,struct sd_bus_message *request,uint64_t usec,void *error,struct sd_bus_message **reply)
{
    (void)error;assert(bus==&connection&&usec>0&&usec<=300000);model.calls++;
    if(model.timeout){model.now+=usec/1000000.0;return -ETIMEDOUT;}
    model.now+=model.latency;
    if(model.disconnects){model.disconnects--;return -ENOTCONN;}
    const char *method=request->method;char value[256]="";
    if(model.fail_once&&!strcmp(method,model.fail_once)){model.fail_once=NULL;return -EAGAIN;}
    if(!strcmp(method,"Get")){
        if(model.unknown){model.unknown--;return -EIO;}
        strcpy(value,model.now>=model.android_at?"activating":"inactive");
    }else if(!strcmp(method,"GetNameOwner")){
        assert(!strcmp(request->destination,"org.freedesktop.DBus"));model.owner_queries++;
        if(model.now<model.owner_at)return -ENXIO;
        snprintf(value,sizeof value,":1.%u",model.owner);
    }else{
        char owner[64];snprintf(owner,sizeof owner,":1.%u",model.owner);
        /* MCE methods must address the unique owner resolved this attempt. */
        if(strcmp(request->destination,owner))return -ENXIO;
        if(!strcmp(method,"req_display_state_on")){
            model.on++;model.on_owner=model.owner;
            if(model.stop_on)stopping=1;
            if(model.restart_after==1){model.owner++;model.restart_after=0;}
        }else if(!strcmp(method,"req_display_blanking_pause")){
            model.pause++;model.pause_owner=model.owner;
            if(model.restart_after==2){model.owner++;model.restart_after=0;}
        }else if(!strcmp(method,"get_display_status")){
            model.status++;
            assert(model.on_owner==model.owner&&model.pause_owner==model.owner);
            strcpy(value,model.now>=model.display_at?"on":"off");
        }else if(!strcmp(method,"req_display_cancel_blanking_pause"))model.cancel++;
        else assert(!"unexpected method");
    }
    *reply=calloc(1,sizeof **reply);assert(*reply);strcpy((*reply)->value,value);return 0;
}
static struct bus_api setup(void)
{
    memset(&model,0,sizeof model);stopping=0;
    model.now=3.343;model.owner=1;model.latency=0.005;
    model.android_at=model.socket_at=1000;
    return (struct bus_api){.lib=(void *)1,.bus=&connection,.deadline=13.343,
        .open_system=fake_open,.new_call=fake_new,.append=fake_append,.call=fake_call,
        .enter=fake_enter,.read=fake_read,.message_unref=fake_message_unref,.close=fake_close,.unref=fake_unref};
}
static bool wait_for(struct bus_api *bus,double deadline,char *owner,unsigned *attempts,const char **reason)
{
    double previous=bus->deadline;
    bool result=initial_display_wait(bus,deadline,owner,256,attempts,reason);
    assert(bus->deadline==previous&&model.now<=deadline+0.000001);
    return result;
}
int main(void)
{
    struct bus_api bus;char owner[256];unsigned attempts;const char *reason;
#define RESET() do {bus=setup();owner[0]=0;attempts=0;reason=NULL;groups++;} while(0)
    RESET();assert(wait_for(&bus,6.343,owner,&attempts,&reason));assert(attempts==1&&model.on==1&&model.pause==1&&model.status==1);
    RESET();model.owner_at=4.168;
    assert(wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.now>=4.168&&attempts>1&&model.on==1);
    RESET();model.restart_after=1;
    assert(wait_for(&bus,6.343,owner,&attempts,&reason));assert(attempts==2&&!strcmp(owner,":1.2")&&model.on==2&&model.pause==1);
    RESET();model.restart_after=2;
    assert(wait_for(&bus,6.343,owner,&attempts,&reason));assert(attempts==2&&!strcmp(owner,":1.2")&&model.pause==2&&model.status==1);
    RESET();model.display_at=4.2;
    assert(wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.now>=4.2&&model.on>1&&model.on==model.pause&&model.status==model.pause);
    const char *failures[]={"req_display_state_on","req_display_blanking_pause","get_display_status"};
    for(unsigned i=0;i<sizeof failures/sizeof failures[0];i++){
        RESET();model.fail_once=failures[i];
        assert(wait_for(&bus,6.343,owner,&attempts,&reason));assert(attempts==2&&!model.fail_once);
    }
    RESET();model.owner_at=1000;
    assert(!wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.calls<65&&model.now>=6.342&&model.on==0);
    RESET();model.timeout=true;
    assert(!wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.now>=6.342&&model.calls<=10);
    RESET();model.unknown=2;
    assert(wait_for(&bus,6.343,owner,&attempts,&reason));assert(attempts==3&&model.on==1&&model.owner_queries==1);
    RESET();model.disconnects=1;
    assert(wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.opens==1&&model.closes==1&&attempts==2);
    RESET();model.android_at=0;
    assert(!wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.on==0&&model.owner_queries==0);
    RESET();model.socket_at=0;
    assert(!wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.calls==0);
    RESET();model.owner_at=1000;model.android_at=3.7;
    assert(!wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.on==0&&model.now<4&&!strcmp(reason,"android-or-desktop-already-starting"));
    RESET();model.android_at=3.370;
    assert(!wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.status==1&&model.now<3.4);
    initial_pause_cancel(&bus,owner);assert(model.cancel==1);
    RESET();model.socket_at=3.370;
    assert(!wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.status==1&&model.now<3.4);
    RESET();stopping=1;
    assert(!wait_for(&bus,6.343,owner,&attempts,&reason));assert(model.calls==0&&!strcmp(reason,"stopping"));
    RESET();model.stop_on=true;
    assert(!wait_for(&bus,6.343,owner,&attempts,&reason));assert(!strcmp(reason,"stopping")&&model.pause==0&&model.status==0);
    RESET();model.now=13.1;model.timeout=true;
    assert(!wait_for(&bus,13.343,owner,&attempts,&reason));assert(model.calls==1&&model.now>=13.342);
    RESET();
    assert(!wait_for(&bus,3.343,owner,&attempts,&reason));assert(model.calls==0);
    RESET();bus.deadline=model.now;
    struct sd_bus_message request={0},*reply=NULL;
    assert(bus_call(&bus,&request,&reply)==-ETIMEDOUT&&model.calls==0&&!reply);
    RESET();bus.deadline=model.now+0.001;
    assert(bus_call(&bus,&request,&reply)==-ETIMEDOUT&&model.calls==1);fake_message_unref(reply);
    printf("boot_readiness_tests=ready|groups=%u|actual_wait_helper=1|clock_bus_socket=model|owner_absent=retry|MCE_restart=unique-owner|late_calls=rejected|shared_deadline=bounded|Android_desktop_stop=abort\n",groups);
    return 0;
}
