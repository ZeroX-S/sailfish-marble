#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
static int64_t msec(clockid_t id){ struct timespec t; if(clock_gettime(id,&t)){perror("clock_gettime");exit(1);}return (int64_t)t.tv_sec*1000+t.tv_nsec/1000000; }
int main(int argc,char **argv){
 if(argc==1){printf("%lld\n",(long long)(msec(CLOCK_BOOTTIME)-msec(CLOCK_MONOTONIC)));return 0;}
 if(argc!=3 || strcmp(argv[1],"--observe"))return 2;
 int seconds=atoi(argv[2]);if(seconds<1 || seconds>180)return 2;
 int fd=open("/dev/input/event2",O_RDONLY|O_NONBLOCK|O_CLOEXEC);if(fd<0){perror("open input");return 1;}
 char name[160]={0};if(ioctl(fd,EVIOCGNAME(sizeof(name)),name)<0 || !strstr(name,"Goodix")){fprintf(stderr,"unexpected_touch_device=%s\n",name);close(fd);return 1;}
 setvbuf(stdout,NULL,_IOLBF,0);printf("physical_touch_observer=armed|device=event2|grab=no\n");
 int wake=0,gesture=0;int64_t end=msec(CLOCK_BOOTTIME)+seconds*1000;
 while(msec(CLOCK_BOOTTIME)<end){struct pollfd p={.fd=fd,.events=POLLIN};int r=poll(&p,1,250);if(r<0){if(errno==EINTR)continue;perror("poll");close(fd);return 1;}if(r==0)continue;
 struct input_event e[32];ssize_t n=read(fd,e,sizeof(e));if(n<0){if(errno==EAGAIN)continue;perror("read input");close(fd);return 1;}
 for(size_t i=0;i<(size_t)n/sizeof(e[0]);i++){if(e[i].type==EV_KEY && e[i].code==KEY_WAKEUP && e[i].value==1){wake++;printf("physical_touch_wake=observed|boottime_ms=%lld|suspend_ms=%lld\n",(long long)msec(CLOCK_BOOTTIME),(long long)(msec(CLOCK_BOOTTIME)-msec(CLOCK_MONOTONIC)));}if(e[i].type==EV_MSC && e[i].code==MSC_GESTURE && e[i].value==4){gesture++;printf("physical_touch_gesture=observed|gesture=4|boottime_ms=%lld\n",(long long)msec(CLOCK_BOOTTIME));}}
 }
 printf("physical_touch_observer=complete|wake_keys=%d|double_tap_gestures=%d\n",wake,gesture);close(fd);return 0;
}
