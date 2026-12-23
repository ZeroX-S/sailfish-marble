// SPDX-License-Identifier: MIT
// Use the public SFOS IPHB ABI on an already awake device. A local
// timeout cannot masquerade as a server notification in this test.
#define _GNU_SOURCE
#include <time.h>
#include <sys/socket.h>
#include <sys/resource.h>
#include <sys/un.h>
#include <unistd.h>
#include <poll.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include "libiphb.h"

static int64_t ms(clockid_t id)
{
    struct timespec t;
    if(clock_gettime(id,&t))exit(5);
    return t.tv_sec*1000LL+t.tv_nsec/1000000;
}
static int listen_window(iphb_t h,int minimum,int maximum,int cancel,iphb_t companion)
{
    int fd=iphb_get_fd(h);
    struct pollfd wait={fd,POLLIN,0};
    int64_t start=ms(CLOCK_MONOTONIC),awake=ms(CLOCK_BOOTTIME);
    // The passive client is eligible but cannot schedule its own timer.
    if(companion&&iphb_wait2(companion,1,2,0,0))return 19;
    if(iphb_wait2(h,minimum,maximum,0,1))return 12;
    if(cancel&&iphb_wait2(h,0,0,0,0))return 13;
    int ok=poll(&wait,1,maximum*1000+1400);
    int64_t elapsed=ms(CLOCK_MONOTONIC)-start;
    int64_t sleepdelta=ms(CLOCK_BOOTTIME)-awake-elapsed;
    printf("window=%d-%d|cancel=%d|elapsed_ms=%lld|sleep_delta=%lld|ready=%d|events=%d|resume=1\n",
           minimum,maximum,cancel,(long long)elapsed,(long long)sleepdelta,ok,(int)wait.revents);
    if(llabs(sleepdelta)>40)return 14;
    if(cancel)return (ok==0&&!wait.revents&&elapsed>=maximum*1000+1350&&iphb_discard_wakeups(h)==0)?0:15;
    if(ok!=1||wait.revents!=POLLIN||elapsed<minimum*1000-25||elapsed>maximum*1000+1200)return 16;
    time_t notification=-1;
    if(recv(fd,&notification,sizeof notification,MSG_PEEK|MSG_DONTWAIT)!=(ssize_t)sizeof notification)return 17;
    int bytes=iphb_discard_wakeups(h);
    printf("server_waited=%lld|bytes=%d\n",(long long)notification,bytes);
    if(notification<minimum-1||notification>maximum+1||bytes!=(int)sizeof notification||
        iphb_discard_wakeups(h)!=0||poll(&wait,1,0)!=0)return 18;
    if(companion){
        struct pollfd other={iphb_get_fd(companion),POLLIN,0};
        if(poll(&other,1,650)!=1||other.revents!=POLLIN)return 20;
        if(iphb_discard_wakeups(companion)!=(int)sizeof(time_t))return 21;
        printf("passive=notified|resume=0\n");
    }
    return 0;
}
int main(int argc,char **argv)
{
    struct rlimit lim={0,0};
    if(getuid()!=100000||argc!=2||setrlimit(RLIMIT_CORE,&lim))return 2;
    setbuf(stdout,NULL);
    iphb_t h=iphb_open(NULL);
    if(!h){perror("iphb_open");return 3;}
    int fd=iphb_get_fd(h);
    struct sockaddr_un endpoint={0};socklen_t sz=sizeof endpoint;
    if(fd<0||getpeername(fd,(void*)&endpoint,&sz)||endpoint.sun_family!=AF_UNIX||
       strcmp(endpoint.sun_path,"/dev/shm/iphb"))return 4;
    struct ucred cred={0};sz=sizeof cred;
    if(getsockopt(fd,SOL_SOCKET,SO_PEERCRED,&cred,&sz)||cred.pid!=atoi(argv[1]))return 6;
    printf("peer=dsme-server|pid=%d|uid=%u|client_uid=%u\n",cred.pid,cred.uid,getuid());
    if(iphb_wait2(h,4,3,0,0)!=-1||errno!=EINVAL)return 7;
    puts("negative=invalid_window_rejected");
    iphb_t companion=iphb_open(NULL);
    if(!companion)return 9;
    int otherfd=iphb_get_fd(companion);
    int rc=listen_window(h,2,3,0,companion);
    if(!rc)rc=listen_window(h,1,2,1,NULL);
    if(!rc)rc=listen_window(h,1,2,0,NULL);
    companion=iphb_close(companion);
    if(companion||fcntl(otherfd,F_GETFD)!=-1||errno!=EBADF)return 22;
    h=iphb_close(h);
    if(h||fcntl(fd,F_GETFD)!=-1||errno!=EBADF)return 8;
    printf("socket_closed=1|rc=%d\n",rc);
    return rc;
}
