/* SPDX-License-Identifier: LGPL-2.1-only
 * Exercise the exact MCE implementation without accessing kernel interfaces.
 * All file operations in libwakelock.c are replaced by in-memory functions. */
#define _GNU_SOURCE
#include <assert.h>
#include <stdbool.h>
#include <unistd.h>
#include <string.h>
#include <errno.h>
#include <stdio.h>
#include <fcntl.h>
#include <stdlib.h>
#include <stdarg.h>

static const char *names[]={"wake_lock","wake_unlock","autosleep","state"};
static int bits, counts[4];
static char content[4][80];
static int fake_path(const char *p){
    const char *prefix="/sys/power/";
    assert(!strncmp(p,prefix,strlen(prefix)));
    for(int i=0;i<4;i++) if(!strcmp(p+strlen(prefix),names[i])) return i;
    abort();
}
static int fake_access(const char *p,int mode){
    assert(mode==W_OK);
    int i=fake_path(p);
    if(bits&(1<<i)) return 0;
    errno=ENOENT;
    return -1;
}
static int fake_open(const char *p,int flags,...){
    assert(flags==O_WRONLY);
    int i=fake_path(p);
    if (i==3 || (bits&(1<<i))) return 10+i;
    errno=ENOENT;
    return -1;
}
static int fake_close(int fd){assert(fd>=10 && fd<14);return 0;}
static ssize_t fake_write(int fd,const void *p,size_t size){
    if(fd==2) return size;
    int i=fd-10;
    assert(i>=0 && i<4 && size>0 && size<sizeof content[i]);
    /* Mainline accepts freeze/mem/disk and rejects the legacy "on". */
    if (i==3 && !(bits&8)){errno=EINVAL;return -1;}
    if (i==2 && bits&16){errno=EACCES;return -1;}
    counts[i]++;
    memcpy(content[i],p,size);content[i][size]=0;
    return (ssize_t)size;
}
#define open fake_open
#define access fake_access
#define close fake_close
#define write fake_write
#include "libwakelock.c"
#undef write
#undef close
#undef access
#undef open
int main(int argc,char **argv){
    assert(argc==2);
    bits=atoi(argv[1]);
    int expect=(bits&3)!=3?0:((bits&8)?1:((bits&20)==4?2:0));
    int got=lwl_probe();
    assert(got==expect && (int)lwl_probe()==expect);
    if(got==2)assert(!strcmp(content[2],"off"));
    wakelock_lock("fixture",-1);
    wakelock_allow_suspend();
    if(got) {
        assert(counts[0]==1 && !strncmp(content[0],"fixture",7));
        assert(!strcmp(content[got==2?2:3],"mem"));
    }else assert(!counts[0] && !counts[2] && !counts[3]);
    wakelock_unlock("fixture");
    wakelock_block_suspend_until_exit();
    wakelock_allow_suspend();
    if(got){
        assert(counts[1]==1 && !strncmp(content[1],"fixture",7));
        assert(!strcmp(content[got==2?2:3],got==2?"off":"on"));
    }else assert(!counts[1] && !counts[2] && !counts[3]);
    printf("mock_mask=%d|detected=%d|lock=%d|unlock=%d|autosleep_writes=%d|state_writes=%d\n",
           bits,got,counts[0],counts[1],counts[2],counts[3]);
}
