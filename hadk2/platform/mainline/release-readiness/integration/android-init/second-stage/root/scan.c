// SPDX-License-Identifier: MIT
// Export the newly installed, unbooted candidate only. The tool runs in
// a separate chroot with exactly one read-only target under /selected.
#define _GNU_SOURCE
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/statvfs.h>
#include <sys/xattr.h>
#include <linux/magic.h>
// Sailfish ships older UAPI headers; keep the checked Linux value.
#ifndef OVERLAYFS_SUPER_MAGIC
#define OVERLAYFS_SUPER_MAGIC 0x794c7630
#endif
#include <ftw.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <unistd.h>
#include <sys/mman.h>
#include <time.h>

extern unsigned char *SHA256(const unsigned char *, size_t, unsigned char *);
enum { LIMIT=26000, TEXT=64, CAP=96*1024*1024 };
static char known[LIMIT][TEXT+1];
static size_t last;
static unsigned long entries,regular,inline_count,links,attributes,dirs,withlinks;
static unsigned long long bytes,extra;
static const char *const base="/selected";
static const char digits[]="0123456789abcdef";
#define ASSERT(x) do{if(!(x)){fprintf(stderr,"snapshot_error=%d|errno=%d|entry=%lu\n",__LINE__,errno,entries);return 53;}}while(0)
static int cmp(const void *a,const void *b){return strcmp(a,b);}
static void hex(char *out,const unsigned char *b,size_t n){
    for(size_t i=0;i<n;i++){
        out[i*2]=digits[b[i]>>4];
        out[i*2+1]=digits[b[i]&15];
    }
    out[n*2]=0;
}
static int known_digest(const char *h){
    return bsearch(h,known,last,sizeof known[0],cmp)!=NULL;
}
static int ignored(const char *p){
    return !strncmp(p,"/home/",6) && strcmp(p,"/home/appsupport-root");
}
static int excluded(const char *p){
    return !strncmp(p,"/root/.ssh",10)||!strncmp(p,"/etc/ssh/ssh_host_",18)||
      !strncmp(p,"/var/lib/connman/",17)||!strncmp(p,"/run/",5)||
      !strncmp(p,"/proc/",6)||!strncmp(p,"/sys/",5)||!strncmp(p,"/dev/",5)||
      !strncmp(p,"/android/",9)||!strncmp(p,"/var/lib/systemd/random-seed",28)||
      !strncmp(p,"/etc/machine-id",15)||!strncmp(p,"/var/lib/dbus/machine-id",24)||
      !strncmp(p,"/var/lib/sailfish-fpd/templates/",32);
}
static int link_input(const char *p){
    return *p && strpbrk(p,"\n\r\t")==NULL;
}
static int stamp(const char *path,const struct stat *st,int type,struct FTW *where){
    ASSERT(where->level<64 && !strncmp(path,base,9) && (path[9]=='/'||!path[9]));
    const char *p=path[9]?path+9:"/";
    ASSERT(++entries<=75000 && type!=FTW_NS && type!=FTW_DNR && link_input(p) && !ignored(p));
    char kind=type==FTW_D?'d':type==FTW_F && S_ISREG(st->st_mode)?'f':type==FTW_SL?'l':'?';
    ASSERT(kind!='?' && st->st_uid<1000000 && st->st_gid<1000000);
    char dest[PATH_MAX]={0},hash[65]="-",attr[16384]={0},keys[2048];
    unsigned char raw[4096];
    ssize_t len=llistxattr(path,keys,sizeof keys);
    ASSERT(len>=0);
    size_t out=0;
    for(ssize_t i=0;i<len;){
        char *key=keys+i;
        size_t k=strnlen(key,(size_t)(len-i));
        ASSERT(k>0 && k<(size_t)(len-i) && !strpbrk(key,"\t\n\r,="));
        ssize_t l=lgetxattr(path,key,raw,sizeof raw);
        ASSERT(l>=0 && out+k+3+2*(size_t)l<sizeof attr);
        if(out)attr[out++]=',';
        memcpy(attr+out,key,k);out+=k;attr[out++]='=';
        hex(attr+out,raw,(size_t)l);out+=2*(size_t)l;
        i+=(ssize_t)k+1;attributes++;
    }
    size_t size=0;
    int fd=-1,emit=0;
    const unsigned char *data=(const unsigned char *)"";
    if(kind=='l'){
        ssize_t n=readlink(path,dest,sizeof dest-1);
        ASSERT(n>0 && n<PATH_MAX-1 && link_input(dest));links++;
    }else if(kind=='f'){
        ASSERT(st->st_size>=0 && st->st_size<=200*1024*1024);
        size=(size_t)st->st_size;
        ASSERT(!size || !excluded(p));
        fd=open(path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
        struct stat current;
        ASSERT(fd>=0 && !fstat(fd,&current) && st->st_dev==current.st_dev && st->st_ino==current.st_ino && size==(size_t)current.st_size);
        if(size){
            data=mmap(NULL,size,PROT_READ,MAP_PRIVATE,fd,0);
            ASSERT(data!=MAP_FAILED);
        }
        unsigned char digest[32];
        ASSERT(SHA256(data,size,digest)==digest);hex(hash,digest,32);
        emit=!known_digest(hash);
        if(emit){extra+=size;inline_count++;}
        regular++;bytes+=size;
        if(st->st_nlink>1)withlinks++;
        ASSERT(extra<=CAP && regular<=35000 && bytes<(1ULL<<32));
    }else dirs++;
    ASSERT(printf("%c\t%o\t%u\t%u\t%lld\t%llu:%llu\t%u\t%zu\t%s\t%d\t%s\t%s\t%s\n",
          kind,st->st_mode&07777,st->st_uid,st->st_gid,(long long)st->st_mtime,
          (unsigned long long)st->st_dev,(unsigned long long)st->st_ino,(unsigned)st->st_nlink,size,hash,emit,attr,dest,p)>0);
    if(kind=='f'){
        if(emit && size)ASSERT(fwrite(data,1,size,stdout)==size);
        if(size)ASSERT(!munmap((void*)data,size));
        ASSERT(!close(fd));
    }
    if(entries%800==0)usleep(32000);
    return 0;
}
static int delta(void){
    struct statfs fs;
    struct statvfs flags;
    struct stat a,b;
    ASSERT(getuid()==0 && getpid()>1 && prctl(PR_GET_NO_NEW_PRIVS,0,0,0,0)==1);
    ASSERT(!lstat(base,&a) && S_ISDIR(a.st_mode) && !lstat("/",&b) && a.st_dev!=b.st_dev);
    ASSERT(!statfs(base,&fs) && fs.f_type==OVERLAYFS_SUPER_MAGIC);
    ASSERT(!statvfs(base,&flags) && (flags.f_flag & ST_RDONLY) && (flags.f_flag&ST_NODEV) && (flags.f_flag&ST_NOSUID) && (flags.f_flag&ST_NOEXEC));
    ASSERT(!access("/selected/etc/marble-trial10",R_OK) && access("/selected/etc/marble-trial9",F_OK));
    ASSERT(access("/selected/run/systemd",F_OK) && access("/selected/home/defaultuser",F_OK) && access("/selected/dev/block",F_OK));
    ASSERT(access("/selected/var/lib/marble-halium/partitions/system",F_OK) && access("/selected/proc/1",F_OK));
    ASSERT(!lstat("/selected/etc/machine-id",&a) && S_ISREG(a.st_mode) && a.st_size==0);
    char row[128];
    while(fgets(row,sizeof row,stdin)){
        ASSERT(last<LIMIT && strlen(row)==65 && row[64]=='\n' && strspn(row,digits)==64);
        row[64]=0;
        ASSERT(!last || strcmp(row,known[last-1])>0);
        memcpy(known[last++],row,65);
    }
    ASSERT(last>18500 && last<22500 && feof(stdin) && !ferror(stdin));
    ASSERT(!nftw(base,stamp,24,FTW_PHYS));
    ASSERT(regular>21500 && entries>25000 && fflush(stdout)==0);
    fprintf(stderr,"snapshot_ok=1|objects=%lu|files=%lu|dirs=%lu|links=%lu|extra=%llu|inline=%lu|bytes=%llu|hardlinks=%lu|attrs=%lu\n",
        entries,regular,dirs,links,extra,inline_count,bytes,withlinks,attributes);
    return 0;
}
int main(int argc,char **argv){
    if(argc==2 && !strcmp(argv[1],"--test")){
        unsigned char digest[32];char hexes[65];
        ASSERT(SHA256((const unsigned char *)"",0,digest)==digest);
        hex(hexes,digest,32);
        ASSERT(!strcmp(hexes,"e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"));
        ASSERT(ignored("/home/defaultuser") && !ignored("/home/appsupport-root") && excluded("/dev/null"));
        ASSERT(!excluded("/usr/lib/sailfish") && excluded("/etc/ssh/ssh_host_rsa_key"));
        ASSERT(!link_input("bad\npath") && link_input("/etc/marble-trial10"));
        return 0;
    }
    ASSERT(argc==2 && !strcmp(argv[1],"--installed-private-root"));
    return delta();
}
