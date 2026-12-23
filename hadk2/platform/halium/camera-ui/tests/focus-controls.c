#include <fcntl.h>
#include <linux/videodev2.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
int main(void){
 const char *paths[]={"/dev/v4l-subdev31","/dev/v4l-subdev32","/dev/v4l-subdev33"};
 const unsigned ids[]={V4L2_CID_FOCUS_ABSOLUTE,V4L2_CID_FOCUS_RELATIVE,V4L2_CID_FOCUS_AUTO,V4L2_CID_AUTO_FOCUS_START,V4L2_CID_AUTO_FOCUS_STOP,V4L2_CID_AUTO_FOCUS_STATUS};
 for(unsigned p=0;p<3;p++){int fd=open(paths[p],O_RDONLY|O_CLOEXEC);if(fd<0){perror(paths[p]);return 1;}unsigned supported=0;
  for(unsigned i=0;i<sizeof(ids)/sizeof(ids[0]);i++){struct v4l2_queryctrl q;memset(&q,0,sizeof q);q.id=ids[i];if(ioctl(fd,VIDIOC_QUERYCTRL,&q)==0 && !(q.flags&V4L2_CTRL_FLAG_DISABLED)){supported++;printf("focus_control=present|node=%s|id=%u|name=%s|min=%d|max=%d\n",paths[p],ids[i],q.name,q.minimum,q.maximum);}}
  printf("focus_controls=read-only|node=%s|supported_focus_controls=%u\n",paths[p],supported);close(fd);
 }
 return 0;
}
