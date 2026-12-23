// SPDX-License-Identifier: MIT
// Only the caller's own accounting. No named files and no quota writes.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <linux/magic.h>
#include <linux/quota.h>
#include <linux/fs.h>
#include <sys/ioctl.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/statvfs.h>
#include <sys/syscall.h>
#include <unistd.h>
#define USER 100000U
#define TOTAL (1024*1024)
#define SHORT (256*1024)
static int query(int dir,struct if_dqblk *d)
{
    memset(d,0,sizeof *d);
    if(syscall(SYS_quotactl_fd,dir,QCMD((unsigned)Q_GETQUOTA,USRQUOTA),USER,d)<0){
        perror("get own user quota");return 1;
    }
    return ((d->dqb_valid & (QIF_USAGE|QIF_LIMITS))!=(QIF_USAGE|QIF_LIMITS));
}
static int same_policy(const struct if_dqblk *a,const struct if_dqblk *b)
{
    return a->dqb_bsoftlimit==b->dqb_bsoftlimit && a->dqb_bhardlimit==b->dqb_bhardlimit &&
           a->dqb_isoftlimit==b->dqb_isoftlimit && a->dqb_ihardlimit==b->dqb_ihardlimit;
}
static int available(uint64_t used,uint64_t limit,uint64_t need)
{
    return !limit || (limit>used && limit-used>need);
}
static int mark(int dir,const struct if_dqblk *base,const char *state,int64_t bytes,int inodes)
{
    struct if_dqblk now;
    int64_t size=-1,count=-1;
    for(int retry=0;retry<31;retry++){
        if(query(dir,&now) || !same_policy(base,&now))return 20;
        size=(int64_t)now.dqb_curspace-(int64_t)base->dqb_curspace;
        count=(int64_t)now.dqb_curinodes-(int64_t)base->dqb_curinodes;
        if(size==bytes && count==inodes)break;
        usleep(20000);
    }
    printf("step=%s|space_delta=%"PRId64"|inodes_delta=%"PRId64"\n",state,size,count);
    return size!=bytes||count!=inodes;
}
static int sample(int dir,int fd,const struct if_dqblk *base,const char *name,int expected)
{
    struct stat st;
    struct if_dqblk now;
    if(fdatasync(fd)){perror("sync");return 1;}
    if(fstat(fd,&st)){perror("file_stat");return 1;}
    if(query(dir,&now))return 1;
    int64_t blocks=(int64_t)st.st_blocks*512;
    printf("size=%lld|allocated=%lld|block_size=%lld|quota_delta=%lld\n",
           (long long)st.st_size,(long long)blocks,(long long)st.st_blksize,
           (long long)now.dqb_curspace-(long long)base->dqb_curspace);
    // st_size omits any extra blocks charged to this inode. Bound the
    // discrepancy to a single filesystem block in this small-file trial.
    if(st.st_size!=expected || blocks<expected || blocks>expected+st.st_blksize ||
       blocks%st.st_blksize || st.st_nlink || st.st_uid!=USER)return 1;
    return mark(dir,base,name,blocks,1);
}
int main(int argc,char **argv)
{
    struct rlimit none={0,0},cap={TOTAL,TOTAL};
    if(getuid()!=USER || geteuid()!=USER || setrlimit(RLIMIT_CORE,&none) || setrlimit(RLIMIT_FSIZE,&cap))return 2;
    if(argc!=2 || (strcmp(argv[1],"measure")&&strcmp(argv[1],"inspect")))return 3;
    setbuf(stdout,NULL);
    int dir=open("/home/defaultuser",O_DIRECTORY|O_NOFOLLOW|O_RDONLY|O_CLOEXEC);
    struct stat parent,st,home;
    struct statfs fs;
    struct statvfs space;
    if(dir<0||fstat(dir,&parent)||parent.st_uid!=USER||stat("/home",&home)||
       parent.st_dev!=home.st_dev||fstatfs(dir,&fs)||fs.f_type!=EXT4_SUPER_MAGIC||
       fstatvfs(dir,&space)||space.f_bavail*space.f_frsize<256*1024*1024UL)return 4;
    struct if_dqblk base;
    if(query(dir,&base))return 5;
    printf("own_quota=read|uid=%u|ext4=1|hard=%d|soft=%d|inode_hard=%d|inode_soft=%d\n",
           getuid(),!!base.dqb_bhardlimit,!!base.dqb_bsoftlimit,!!base.dqb_ihardlimit,!!base.dqb_isoftlimit);
    if(!strcmp(argv[1],"inspect"))return 0;
    uint64_t used=(base.dqb_curspace+1023)/1024;
    if(!available(used,base.dqb_bhardlimit,32768)||!available(used,base.dqb_bsoftlimit,32768)||
       !available(base.dqb_curinodes,base.dqb_ihardlimit,128)||!available(base.dqb_curinodes,base.dqb_isoftlimit,128))return 6;
    int fd=openat(dir,".",O_TMPFILE|O_EXCL|O_RDWR|O_CLOEXEC,0600);
    if(fd<0){perror("anonymous file");return 7;}
    if(fstat(fd,&st)||st.st_nlink||st.st_uid!=USER||st.st_size||!S_ISREG(st.st_mode)||st.st_dev!=parent.st_dev)return 8;
    int flags=0;
    if(ioctl(fd,FS_IOC_GETFLAGS,&flags))return 18;
    printf("extent_mapping=%d|block_size=%lld\n",!!(flags&FS_EXTENT_FL),(long long)st.st_blksize);
    if(mark(dir,&base,"open",0,1))return 9;
    unsigned char src[16384],dst[16384];
    for(unsigned i=0;i<sizeof src;i++)src[i]=(i*31+19)%251;
    for(int n=0;n<TOTAL/(int)sizeof src;n++){
        src[0]=(unsigned char)n;
        if(write(fd,src,sizeof src)!=sizeof src)return 10;
    }
    int failed=sample(dir,fd,&base,"synced",TOTAL);
    for(int n=0;n<TOTAL/(int)sizeof src;n++){
        src[0]=(unsigned char)n;
        if(pread(fd,dst,sizeof dst,(off_t)n*sizeof dst)!=sizeof dst || memcmp(src,dst,sizeof dst))return 13;
    }
    puts("readback=pass|bytes=1048576|links=0");
    if(ftruncate(fd,SHORT))return 14;
    failed|=sample(dir,fd,&base,"truncated",SHORT);
    if(ftruncate(fd,32768))return 15;
    failed|=sample(dir,fd,&base,"small",32768);
    if(ftruncate(fd,0))return 19;
    failed|=sample(dir,fd,&base,"empty",0);
    if(close(fd)||mark(dir,&base,"closed",0,0))return 16;
    if(failed)return 17;
    puts("accounting=pass|limit_changes=0|visible_files=0");
    return 0;
}
