#define _GNU_SOURCE
#include <fcntl.h>
#include <linux/input.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>
static int emit(int fd,int type,int code,int value){struct input_event e={.type=type,.code=code,.value=value};return write(fd,&e,sizeof e)==sizeof e?0:1;}
static int report(int fd){return emit(fd,EV_SYN,SYN_REPORT,0);}
static int down(int fd,int x,int y,int id){return emit(fd,EV_ABS,ABS_MT_SLOT,0)||emit(fd,EV_ABS,ABS_MT_TRACKING_ID,id)||emit(fd,EV_ABS,ABS_MT_POSITION_X,0)||emit(fd,EV_ABS,ABS_MT_POSITION_Y,0)||emit(fd,EV_ABS,ABS_MT_POSITION_X,x)||emit(fd,EV_ABS,ABS_MT_POSITION_Y,y)||emit(fd,EV_ABS,ABS_MT_TOUCH_MAJOR,8)||emit(fd,EV_ABS,ABS_X,x)||emit(fd,EV_ABS,ABS_Y,y)||emit(fd,EV_KEY,BTN_TOUCH,1)||report(fd);}
static int up(int fd){return emit(fd,EV_ABS,ABS_MT_TRACKING_ID,-1)||emit(fd,EV_KEY,BTN_TOUCH,0)||report(fd);}
static int tap(int fd,int x,int y,int id){if(down(fd,x,y,id))return 1;usleep(50000);return up(fd);}
static int pinch(int fd,int start,int end_span,int delay_ms){
 const int center=5400,y=10500;
 if(down(fd,center-start/2,y,9200))return 1;
 if(emit(fd,EV_ABS,ABS_MT_SLOT,1)||emit(fd,EV_ABS,ABS_MT_TRACKING_ID,9201)||emit(fd,EV_ABS,ABS_MT_POSITION_X,0)||emit(fd,EV_ABS,ABS_MT_POSITION_Y,0)||emit(fd,EV_ABS,ABS_MT_POSITION_X,center+start/2)||emit(fd,EV_ABS,ABS_MT_POSITION_Y,y)||report(fd))return 1;
 for(int i=1;i<=30;i++){int span=start+(end_span-start)*i/30;usleep(delay_ms*1000);if(emit(fd,EV_ABS,ABS_MT_SLOT,0)||emit(fd,EV_ABS,ABS_MT_POSITION_X,center-span/2)||emit(fd,EV_ABS,ABS_MT_SLOT,1)||emit(fd,EV_ABS,ABS_MT_POSITION_X,center+span/2)||report(fd))return 1;}
 if(emit(fd,EV_ABS,ABS_MT_SLOT,1)||emit(fd,EV_ABS,ABS_MT_TRACKING_ID,-1)||emit(fd,EV_ABS,ABS_MT_SLOT,0)||emit(fd,EV_ABS,ABS_MT_TRACKING_ID,-1)||emit(fd,EV_KEY,BTN_TOUCH,0)||report(fd))return 1;
 return 0;
}
int main(int n,char**v){
 if(n<2)return 2;
 int fd=open("/dev/input/event2",O_RDWR|O_CLOEXEC);char name[128]={0};struct input_absinfo x,y;
 if(fd<0||ioctl(fd,EVIOCGNAME(sizeof name),name)<0||strcmp(name,"Goodix Berlin Capacitive TouchScreen")||ioctl(fd,EVIOCGABS(ABS_MT_POSITION_X),&x)||ioctl(fd,EVIOCGABS(ABS_MT_POSITION_Y),&y)||x.maximum!=10799||y.maximum!=23999)return 1;
 int r=1;
 if(!strcmp(v[1],"unlock-swipe")&&n==2){r=down(fd,900,12000,9100);for(int i=1;!r&&i<=24;i++){usleep(16000);r=emit(fd,EV_ABS,ABS_MT_POSITION_X,900+i*375)||report(fd);}r|=up(fd);}
 else if(!strcmp(v[1],"tap")&&n==4){int a=atoi(v[2]),b=atoi(v[3]);if(a>=0&&a<=x.maximum&&b>=0&&b<=y.maximum)r=tap(fd,a,b,9101);}
 else if(!strcmp(v[1],"double")&&n==3){int a=atoi(v[2]);if(a>=0&&a<=1100){r=tap(fd,5400,12000,9102);usleep(100000);if(!r)r=tap(fd,5400+a,12000,9103);}}
 else if(!strcmp(v[1],"pinch")&&n==3){int span=atoi(v[2]);if(span>=700&&span<=8000)r=pinch(fd,2000,span,20);}
 else if(!strcmp(v[1],"pinch")&&(n==4||n==5)){int start=atoi(v[2]),end=atoi(v[3]),delay=n==5?atoi(v[4]):40;if(start>=700&&start<=8000&&end>=700&&end<=8000&&delay>=10&&delay<=80)r=pinch(fd,start,end,delay);}
 else if(!strcmp(v[1],"single")&&n==2)r=tap(fd,5400,12000,9104);
 close(fd);return r;
}
