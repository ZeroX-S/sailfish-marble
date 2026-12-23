// SPDX-License-Identifier: MIT
// Local test transport only. No arbitrary commands or property changes.
// Receives one IHealth launch from the fixture's own hwservicemanager.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#define SERVICE "/vendor/bin/hw/android.hardware.health@2.1-service"
#define MANAGER "/system/bin/hwservicemanager"
#define ENDPOINT "/dev/socket/property_service"
#define IFACE "android.hardware.health@2.1::IHealth/default"
#define REQUIRE(x) do { if (!(x)) {fprintf(stderr,"invalid_step=%d|errno=%d\n",__LINE__,errno);exit(56);} } while(0)
static const char *const names[] = {
    "service health-hal-2-1 " SERVICE,
    "interface android.hardware.health@2.1::IHealth default",
    "interface android.hardware.health@2.0::IHealth default",
    "class hal", "disabled", "oneshot", "user system", "group system"
};
static int policy(FILE *f) {
    char line[256];size_t pos=0;
    while (fgets(line,sizeof line,f)) {
        char *nl=strchr(line,'\n');
        if(!nl) return 0;
        *nl=0;
        char *s=line+strspn(line," \t");
        if (!*s || *s=='#') continue;
        if(pos>=sizeof names/sizeof names[0] || strcmp(s,names[pos++]))return 0;
    }
    return !ferror(f) && pos==sizeof names/sizeof names[0];
}
static int message(int fd,void *buf,size_t len) {
    char *p=buf;
    while(len) {
        ssize_t n=recv(fd,p,len,0);
        if(n<0 && errno==EINTR) continue;
        if(n<=0)return 0;
        p+=n;len-=(size_t)n;
    }
    return 1;
}
static int field(int fd,char *s,size_t size) {
    uint32_t len=0;
    if(!message(fd,&len,4)||len>=size||!message(fd,s,len)||memchr(s,0,len)) return 0;
    s[len]=0;
    return 1;
}
static uint32_t read_call(int fd) {
    uint32_t tag=0;
    char key[128],value[256];
    if(!message(fd,&tag,4)||tag!=0x00020001u) return 0x1bu;
    if(!field(fd,key,sizeof key)||!field(fd,value,sizeof value))return 8;
    if(strcmp(key,"ctl.interface_start")||strcmp(value,IFACE))return 0x18u;
    return 0;
}
static int same_file(const char *a,const char *b) {
    struct stat x,y;
    return stat(a,&x)==0 && stat(b,&y)==0 && x.st_dev==y.st_dev && x.st_ino==y.st_ino;
}
static int allowed(pid_t pid) {
    char path[96];
    if(pid<=1 || pid>=4194304) return 0;
    snprintf(path,sizeof path,"/proc/%d/exe",pid);
    return same_file(path,MANAGER);
}
static pid_t launch(const char *path,int out) {
    REQUIRE(!strcmp(path,SERVICE)||!strcmp(path,MANAGER));
    pid_t child=fork();
    REQUIRE(child>=0);
    if(!child) {
        REQUIRE(dup2(out,1)==1 && dup2(out,2)==2);
        execl(path,path,(char *)NULL);
        _exit(57);
    }
    return child;
}
static void write_pid(const char *file,pid_t p) {
    char text[32];
    int n=snprintf(text,sizeof text,"%d\n",p);
    int fd=open(file,O_CREAT|O_EXCL|O_WRONLY|O_CLOEXEC,0600);
    REQUIRE(fd>=0 && write(fd,text,(size_t)n)==n && !close(fd));
}
static void fixture_test(void) {
    // Bound to an anonymous pair. Negative controls cannot reach a service.
    char buf[512];
    for(int variant=0;variant<7;variant++) {
        int pair[2];REQUIRE(!socketpair(AF_UNIX,SOCK_STREAM,0,pair));
        const char *key=variant==1?"invalid": "ctl.interface_start";
        const char *val=variant==2?"unrelated":IFACE;
        uint32_t fields[]={variant==3?0:0x20001u,(uint32_t)strlen(key),(uint32_t)strlen(val)};
        memcpy(buf,fields,8);memcpy(buf+8,key,fields[1]);
        memcpy(buf+8+fields[1],fields+2,4);memcpy(buf+12+fields[1],val,fields[2]);
        if(variant==4) buf[8]=0;
        if(variant==5)memset(buf+4,255,4);
        size_t len=12+fields[1]+fields[2]-(variant==6);
        REQUIRE(write(pair[0],buf,len)==(ssize_t)len);
        shutdown(pair[0],SHUT_WR);
        REQUIRE((read_call(pair[1])==0)==(variant==0));
        close(pair[0]);close(pair[1]);
    }
    for(int skip=-1;skip<8;skip++){
        int n=0;
        for(int i=0;i<8;i++)if(i!=skip)n+=snprintf(buf+n,sizeof buf-(size_t)n,"%s\n",names[i]);
        FILE *f=fmemopen(buf,(size_t)n,"r");
        REQUIRE(f && policy(f)==(skip<0));fclose(f);
    }
    puts("self_test=pass|message=7|declaration=9|process_launch=0");
}
int main(int argc,char **argv) {
    if(argc==2&&!strcmp(argv[1],"--self-test")) {fixture_test();return 0;}
    setbuf(stdout,NULL);
    REQUIRE(argc==1 && getuid()==1000 && geteuid()==1000 && getgid()==1000 && getppid()==1);
    REQUIRE(prctl(PR_GET_NO_NEW_PRIVS,0,0,0,0)==1 && same_file("/proc/1/exe","/bin/busybox"));
    REQUIRE(!access("/evidence/isolated",R_OK) && !access("/evidence/health.enabled",R_OK));
    REQUIRE(access("/init",F_OK) && access("/dev/block",F_OK) && access("/dev/kmsg",F_OK));
    REQUIRE(access("/sys/power",F_OK) && access("/dev/input",F_OK) && access(ENDPOINT,F_OK));
    FILE *f=fopen("/vendor/etc/init/android.hardware.health@2.1-service.rc","re");
    REQUIRE(f && policy(f));fclose(f);
    struct sockaddr_un endpoint={.sun_family=AF_UNIX,.sun_path=ENDPOINT};
    int listener=socket(AF_UNIX,SOCK_STREAM|SOCK_CLOEXEC,0);
    REQUIRE(listener>=0 && bind(listener,(struct sockaddr *)&endpoint,sizeof endpoint)==0 && !listen(listener,4));
    int log=open("/evidence/processes",O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC,0600);
    REQUIRE(log>=0);
    pid_t manager=launch(MANAGER,log),health=0;
    write_pid("/evidence/manager.pid",manager);
    printf("control=private|eligible=1|manager=%d|uid=%d\n",manager,(int)getuid());
    int accepts=0,denied=0,requests=0;
    while(access("/evidence/done",F_OK)!=0) {
        struct pollfd p={listener,POLLIN,0};
        REQUIRE(waitpid(manager,NULL,WNOHANG)==0 && (!health||waitpid(health,NULL,WNOHANG)==0));
        int n=poll(&p,1,95);
        if(!n || (n<0 && errno==EINTR)) continue;
        REQUIRE(n==1 && (p.revents&POLLIN) && ++accepts<=16);
        int fd=accept4(listener,NULL,NULL,SOCK_CLOEXEC);
        struct timeval timeout={1,0};
        REQUIRE(fd>=0 && !setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof timeout));
        struct ucred cred;socklen_t size=sizeof cred;
        REQUIRE(!getsockopt(fd,SOL_SOCKET,SO_PEERCRED,&cred,&size));
        uint32_t result=read_call(fd);
        if(cred.pid!=manager || cred.uid!=1000 || cred.gid!=1000 || !allowed(cred.pid)) result=0x18u;
        if(!result) {
            requests++;
            if(!health) {
                health=launch(SERVICE,log);
                write_pid("/evidence/service.pid",health);
                printf("dispatch=health|requested=" IFACE "|manager=%d|health=%d|from=android\n",manager,health);
            }
        } else denied++;
        ssize_t rc=send(fd,&result,sizeof result,MSG_NOSIGNAL);
        REQUIRE(rc==sizeof result || (rc<0 && errno==EPIPE));
        close(fd);
    }
    close(listener);close(log);
    REQUIRE(health>1 && requests>=1);
    printf("control_done=1|launched=1|requests=%d|denied=%d|property_writes=0\n",requests,denied);
    return 0;
}
