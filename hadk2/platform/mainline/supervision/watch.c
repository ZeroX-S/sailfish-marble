// SPDX-License-Identifier: MIT
// Read-only process and systemd unit supervision for Marble. Never manage
// the units from here. Any failure returns to the original shell checks.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <systemd/sd-bus.h>
#include <time.h>
#include <unistd.h>

#ifndef SYS_pidfd_open
# ifdef __aarch64__
#  define SYS_pidfd_open 434
# else
#  error Missing pidfd_open on this architecture
# endif
#endif
#define SYSTEMD "org.freedesktop.systemd1"
#define MAX_UNITS 8
#define MAX_FDS 16
static sd_bus *bus;
static char *paths[MAX_UNITS];
static const char *socket_name, *state_name;
static struct pollfd fds[MAX_FDS];
static unsigned n_units, n_fds, checks;
static int parse(const char *s,int max)
{
    if (!*s || s[strspn(s,"0123456789")])return -1;
    long int n=strtol(s,NULL,10);
    return n>0 && n<=max ? (int)n : -1;
}
static uint64_t usec(clockid_t id)
{
    struct timespec t;
    if (clock_gettime(id,&t))_exit(30);
    return (uint64_t)t.tv_sec*1000000ULL+t.tv_nsec/1000;
}
static int track(int pid)
{
    if(pid<=1 || n_fds>=MAX_FDS || pid==getpid())return -1;
    int fd=syscall(SYS_pidfd_open,pid,0);
    if(fd<0)return -1;
    fds[n_fds++]=(struct pollfd){.fd=fd,.events=POLLIN};
    return 0;
}
static int unit(const char *s)
{
    size_t len=strlen(s);
    if(n_units>=MAX_UNITS || len<16 || len>110 || strncmp(s,"marble-",7) ||
       strcmp(s+len-8,".service") ||
       strspn(s,"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-.")!=len)return -1;
    char *path=NULL;
    if(sd_bus_path_encode("/org/freedesktop/systemd1/unit",s,&path)<0)return -1;
    paths[n_units++]=path;
    return 0;
}
static int confirm(int first)
{
    ++checks;
    if(state_name){
        char v[32]={0};
        int fd=open(state_name,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
        if(fd<0)return 21;
        ssize_t n=read(fd,v,sizeof v);
        close(fd);
        if(n!=8 || memcmp(v,"running\n",8))return 21;
    }
    if(socket_name){
        struct stat st;
        if(stat(socket_name,&st)||!S_ISSOCK(st.st_mode))return 22;
    }
    if(!n_units)return 0;
    // Bound a stuck manager independently of its default message timeout.
    alarm(2);
    for(unsigned i=0;i<n_units;i++){
        char *active=NULL;
        int rc=sd_bus_get_property_string(bus,SYSTEMD,paths[i],SYSTEMD ".Unit",
                                          "ActiveState",NULL,&active);
        if(rc<0 || !active)return 23;
        int ok=!strcmp(active,"active")||!strcmp(active,"reloading");
        free(active);
        if(!ok)return 24;
        if(first){
            uint32_t pid=0;
            if(sd_bus_get_property_trivial(bus,SYSTEMD,paths[i],SYSTEMD ".Service",
                                           "MainPID",NULL,'u',&pid)<0 || track((int)pid))return 25;
        }
    }
    alarm(0);
    return 0;
}
static int loop(unsigned duration)
{
    uint64_t start=usec(CLOCK_MONOTONIC),next=start,stop=start+duration*1000000ULL;
    int periodic=(n_units || socket_name || state_name);
    if(n_units){
        alarm(2);
        if(sd_bus_open_system(&bus)<0)return 26;
        alarm(0);
    }
    for(;;){
        uint64_t now=usec(CLOCK_MONOTONIC);
        if(duration && now>=stop)return 0;
        if(!checks || (periodic && now>=next)){
            int rc=confirm(!checks);
            if(rc)return rc;
            next=now+2000000ULL;
            if(checks==1){
                printf("supervision=ready|units=%u|pidfds=%u|period_ms=%d\n",n_units,n_fds,periodic?2000:0);
                fflush(stdout);
            }
        }
        uint64_t end=periodic?next:UINT64_MAX;
        if(duration && stop<end)end=stop;
        now=usec(CLOCK_MONOTONIC);
        int delay=end==UINT64_MAX?-1:end<=now?0:(int)((end-now+999)/1000);
        int rc=poll(fds,n_fds,delay);
        if(rc<0 && errno!=EINTR)return 27;
        if(rc>0)return 20;
    }
}
int main(int argc,char **argv)
{
    if(argc<5 || argc%2==0 || strcmp(argv[1],"--parent"))return 2;
    int owner=parse(argv[2],4194304);
    if(owner<=1 || prctl(PR_SET_PDEATHSIG,SIGTERM) || getppid()!=owner)return 3;
    if(prctl(PR_SET_NO_NEW_PRIVS,1,0,0,0))return 4;
    // Never hold an inherited lease, especially the modem supervisor flock.
    if(close_range(3,~0U,0)<0)return 5;
    if(unsetenv("NOTIFY_SOCKET"))return 6;
    signal(SIGTERM,SIG_DFL);signal(SIGALRM,SIG_DFL);
    unsigned duration=0;
    for(int i=3;i<argc;i+=2){
        const char *key=argv[i], *value=argv[i+1];
        if(!strcmp(key,"--seconds")){
            int n=parse(value,90);
            if(duration || n<1)return 7;
            duration=(unsigned)n;
        }else if(!strcmp(key,"--pid")){
            if(track(parse(value,4194304)))return 8;
        }else if(!strcmp(key,"--unit")){
            if(unit(value))return 9;
        }else if(!strcmp(key,"--state") && !state_name && *value=='/'){
            state_name=value;
        }else if(!strcmp(key,"--socket") && !socket_name && *value=='/'){
            socket_name=value;
        }else return 10;
    }
    if(!n_fds && !n_units)return 11;
    uint64_t start=usec(CLOCK_MONOTONIC);
    int rc=loop(duration);
    alarm(0);
    sd_bus_unref(bus);
    for(unsigned i=0;i<n_fds;i++)close(fds[i].fd);
    for(unsigned i=0;i<n_units;i++)free(paths[i]);
    printf("supervision=end|rc=%d|checks=%u|elapsed_us=%llu|cpu_us=%llu\n",
      rc,checks,(unsigned long long)(usec(CLOCK_MONOTONIC)-start),
      (unsigned long long)usec(CLOCK_PROCESS_CPUTIME_ID));
    return rc;
}
