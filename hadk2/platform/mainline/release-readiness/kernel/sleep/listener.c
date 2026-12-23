// SPDX-License-Identifier: MIT
// No power controls. Runs only after dropping privilege in a QEMU lab root.
#define _GNU_SOURCE
#include <time.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <stdint.h>
#include <poll.h>
#include <grp.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include "libiphb.h"
static long long ms(clockid_t id) {
    struct timespec ts;
    if (clock_gettime(id, &ts)) exit(2);
    return ts.tv_sec * 1000LL + ts.tv_nsec / 1000000;
}
int main(int argc, char **argv) {
    if(argc!=3 || setgroups(0,NULL) || setgid(100000) || setuid(100000) ||
       getuid()!=100000 || geteuid()!=100000) return 3;
    int cancel=!strcmp(argv[2],"cancel");
    if(!cancel && strcmp(argv[2],"iphb")) return 4;
    setbuf(stdout,NULL);
    iphb_t h=iphb_open(NULL);
    if(!h){perror("iphb_open");return 5;}
    int fd=iphb_get_fd(h);
    struct sockaddr_un addr={0};socklen_t len=sizeof addr;
    if(fd<0||getpeername(fd,(void*)&addr,&len)||addr.sun_family!=AF_UNIX||
       strcmp(addr.sun_path,"/dev/shm/iphb"))return 6;
    struct ucred peer={0};len=sizeof peer;
    if(getsockopt(fd,SOL_SOCKET,SO_PEERCRED,&peer,&len)||peer.pid!=atoi(argv[1])||peer.uid!=0)return 7;
    printf("peer=%d|uid=%u|client=%u\n",peer.pid,peer.uid,getuid());
    long long mono=ms(CLOCK_MONOTONIC),boot=ms(CLOCK_BOOTTIME);
    if(iphb_wait2(h,5,7,0,1))return 8;
    if(cancel&&iphb_wait2(h,0,0,0,0))return 9;
    printf("armed=5-7|cancel=%d\n",cancel);
    struct pollfd wait={fd,POLLIN,0};
    int rc=poll(&wait,1,cancel?8250:11500);
    long long awake=ms(CLOCK_MONOTONIC)-mono,elapsed=ms(CLOCK_BOOTTIME)-boot;
    printf("elapsed_ms=%lld|monotonic_ms=%lld|suspended_ms=%lld|ready=%d|events=%d\n",
           elapsed,awake,elapsed-awake,rc,wait.revents);
    if(cancel) {
        if(rc || wait.revents || elapsed<8000 || llabs(elapsed-awake)>80 || iphb_discard_wakeups(h))return 10;
    } else {
        if(rc!=1||wait.revents!=POLLIN)return 11;
        time_t msg=-1;
        if(recv(fd,&msg,sizeof msg,MSG_PEEK|MSG_DONTWAIT)!=(ssize_t)sizeof msg)return 12;
        int size=iphb_discard_wakeups(h);
        printf("notified=%lld|bytes=%d\n",(long long)msg,size);
        if(msg<4||msg>9||size!=(int)sizeof msg||iphb_discard_wakeups(h)!=0)return 13;
        if(elapsed<4700 || elapsed>9500 || elapsed-awake<3000)return 14;
    }
    if(iphb_close(h))return 15;
    printf("done=%s\n",argv[2]);
    return 0;
}
