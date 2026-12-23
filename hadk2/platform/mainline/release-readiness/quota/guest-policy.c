// SPDX-License-Identifier: MIT
// Dedicated fresh ext4 image, virtual ARM guest. No physical-device mode.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <inttypes.h>
#include <linux/quota.h>
#include <linux/magic.h>
#include <linux/fs.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <sys/sysmacros.h>
#include <sys/wait.h>
#include <unistd.h>
#include <sys/ioctl.h>
#define ID 100000U
#define BS 4096
#define CAP 64
static const char *readval(const char *path){
    static char buf[1536];
    int fd=open(path,O_RDONLY|O_CLOEXEC);
    if(fd<0)exit(41);
    ssize_t n=read(fd,buf,sizeof buf-1);
    if(n<=0||n>=(ssize_t)sizeof(buf)-1)exit(42);
    close(fd);buf[n]=0;buf[strcspn(buf,"\n")]=0;return buf;
}
static int query(int fd,struct if_dqblk *dq){
    memset(dq,0,sizeof *dq);
    return syscall(SYS_quotactl_fd,fd,QCMD((unsigned)Q_GETQUOTA,USRQUOTA),ID,dq);
}
static void sample(int dir,unsigned size,unsigned files,unsigned limit){
    struct if_dqblk dq;
    if(query(dir,&dq)){perror("get");exit(43);}
    printf("charged=%llu|inodes=%llu|cap=%llu\n",(unsigned long long)dq.dqb_curspace,(unsigned long long)dq.dqb_curinodes,(unsigned long long)dq.dqb_bhardlimit);
    if(dq.dqb_curspace!=size || dq.dqb_curinodes!=files || dq.dqb_bhardlimit!=limit)exit(44);
}
static void change(int dir,unsigned limit){
    struct if_dqblk q={0};
    q.dqb_valid=QIF_BLIMITS;
    q.dqb_bhardlimit=limit;
    if(syscall(SYS_quotactl_fd,dir,QCMD((unsigned)Q_SETQUOTA,USRQUOTA),ID,&q)){
        perror("test limit");exit(45);
    }
}
static void bytes(unsigned char *buf,unsigned i){
    for(unsigned n=0;n<BS;n++)buf[n]=(n*19+i*67)%251;
}
static void unprivileged(int dir,int create){
    unsigned char data[BS],got[BS];
    if(setgroups(0,NULL)||setgid(ID)||setuid(ID)||geteuid()!=ID)exit(47);
    if(create){
        int f=openat(dir,"sample",O_CREAT|O_EXCL|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
        if(f<0){perror("create");exit(48);}
        int flags=0;
        if(ioctl(f,FS_IOC_GETFLAGS,&flags)||flags&FS_EXTENT_FL)exit(49);
        for(unsigned i=0;i<15;i++){
            bytes(data,i);
            if(write(f,data,BS)!=BS||fdatasync(f)){perror("write");exit(50);}
            if(i==11)sample(dir,12*BS,1,CAP);
            if(i==12)sample(dir,14*BS,1,CAP);
        }
        sample(dir,CAP*1024,1,CAP);
        errno=0;
        if(write(f,data,BS)!=-1||errno!=EDQUOT)exit(51);
        if(fsync(f)||close(f))exit(52);
        sample(dir,CAP*1024,1,CAP);
        printf("limit_enforced=EDQUOT|logical=%u|charged=%u|uid=%u\n",15*BS,CAP*1024,getuid());
    }else{
        int f=openat(dir,"sample",O_RDWR|O_NOFOLLOW|O_CLOEXEC);
        if(f<0)exit(53);
        for(unsigned i=0;i<15;i++){
            bytes(data,i);
            if(read(f,got,BS)!=BS||memcmp(got,data,BS))exit(54);
        }
        if(read(f,got,BS)!=0)exit(55);
        puts("persisted=pass|blocks=15");
        if(ftruncate(f,12*BS)||fdatasync(f))exit(56);
        sample(dir,12*BS,1,CAP);
        if(close(f)||unlinkat(dir,"sample",0)||fsync(dir))exit(57);
        sample(dir,0,0,CAP);
    }
}
int main(int argc,char **argv){
    setbuf(stdout,NULL);
    if(argc!=2||geteuid()!=0||getppid()!=1||
       strcmp(readval("/sys/firmware/devicetree/base/compatible"),"linux,dummy-virt")||
       !strstr(readval("/proc/cmdline"),"marble_quota_lab=1")||
       strcmp(readval("/sys/block/vda/serial"),"marble-quota-virt")||
       strcmp(readval("/sys/block/vda/size"),"1048576")||
       !access("/dev/sda",F_OK)||!access("/dev/kgsl-3d0",F_OK))return 2;
    int create=!strcmp(argv[1],"create");
    if(!create&&strcmp(argv[1],"verify"))return 3;
    struct stat fs,vol;
    struct statfs sf;
    int dir=open("/home/defaultuser",O_DIRECTORY|O_NOFOLLOW|O_RDONLY|O_CLOEXEC);
    if(dir<0||stat("/dev/vda",&vol)||!S_ISBLK(vol.st_mode)||fstat(dir,&fs)||fs.st_dev!=vol.st_rdev||
       fstatfs(dir,&sf)||sf.f_type!=EXT4_SUPER_MAGIC||sf.f_bsize!=BS||fs.st_uid!=0)return 4;
    if(create){
        sample(dir,0,0,0);
        change(dir,CAP);
        sample(dir,0,0,CAP);
    }else sample(dir,CAP*1024,1,CAP);
    pid_t child=fork();
    if(child<0)return 5;
    if(!child){unprivileged(dir,create);return 0;}
    int code=0;
    if(waitpid(child,&code,0)!=child||!WIFEXITED(code)||WEXITSTATUS(code)){
        printf("child_failed=%d\n",code);return 6;
    }
    if(!create){
        change(dir,0);
        sample(dir,0,0,0);
        puts("reset=pass|limits=0|files=0");
    }
    return 0;
}
