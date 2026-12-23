// SPDX-License-Identifier: MIT
// Inventory a single read-only software subtree. Only create a disposable
// metadata replica (empty regular files). No copying of content or xattrs.
#define _GNU_SOURCE
#include <errno.h>
#include <ftw.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/statfs.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/types.h>
#include <sys/xattr.h>
#include <unistd.h>
#include <fcntl.h>
#include <linux/magic.h>
#define REQUIRE(expr) do{if(!(expr)){fprintf(stderr,"replica_refused=%d|errno=%d\n",__LINE__,errno);return 56;}}while(0)
enum { MAX_ENTRIES=6000 };
static dev_t origin,scratch;
static unsigned entries,links,files,corrected,changed,checked,attrs,capabilities,labels,other,unavailable;
static char *paths[MAX_ENTRIES];
static int should_change(const char *part,const char *rel) {
    if(!strcmp(part,"vendor"))return !strncmp(rel,"bin/",4);
    if(strcmp(part,"system"))return 0;
    if(!strcmp(rel,"init")||!strncmp(rel,"system/bin/",11))return 1;
    if(strncmp(rel,"system/apex/",12))return 0;
    const char *p=strchr(rel+12,'/');
    return p && !strncmp(p,"/bin/",5);
}
static int attrs_at(const char *f) {
    char names[4096];
    ssize_t n=llistxattr(f,names,sizeof names);
    if(n<0 && errno==ENOTSUP){unavailable++;return 0;}
    REQUIRE(n>=0);
    for(ssize_t i=0;i<n;){
        char *key=names+i;
        size_t k=strnlen(key,(size_t)(n-i));
        REQUIRE(k>0 && k<(size_t)(n-i));
        if(!strcmp(key,"security.capability"))capabilities++;
        else if(!strcmp(key,"security.selinux"))labels++;
        else other++;
        attrs++;
        i+=(ssize_t)k+1;
    }
    return 0;
}
static int copy_meta(const char *f,const struct stat *st,int type,struct FTW *where){
    REQUIRE(where->level<32 && ++entries<=MAX_ENTRIES && st && st->st_dev==origin);
    REQUIRE(!strncmp(f,"/source",7) && (!f[7]||f[7]=='/') && !strstr(f,"/../") && !strstr(f,"/./"));
    REQUIRE(!attrs_at(f));
    char d[PATH_MAX]; int len=snprintf(d,sizeof d,"/replica%s",f+7);
    REQUIRE(len>=8 && len<PATH_MAX);
    if(type==FTW_SL){
        char buffer[PATH_MAX];
        ssize_t n=readlink(f,buffer,sizeof buffer);
        REQUIRE(n>0 && n<PATH_MAX && st->st_uid==0 && st->st_gid==0 && (st->st_mode&07777)==0777);
        buffer[n]='\0';
        REQUIRE(symlink(buffer,d)==0);
        paths[links]=strdup(d);
        REQUIRE(paths[links]!=NULL);
        ++links;
    }else{
        if(type==FTW_D)REQUIRE(mkdir(d,0700)==0);
        else{
            REQUIRE(type==FTW_F && S_ISREG(st->st_mode) && st->st_nlink==1);
            int z=open(d,O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC|O_WRONLY,0600);
            REQUIRE(z>=0 && close(z)==0);
            files++;
        }
        REQUIRE(lchown(d,st->st_uid,st->st_gid)==0 && chmod(d,st->st_mode&07777)==0);
    }
    struct stat out;
    REQUIRE(!lstat(d,&out) && out.st_dev==scratch && out.st_mode==st->st_mode && out.st_uid==st->st_uid && out.st_gid==st->st_gid);
    return 0;
}
static int verify(const char *f,const struct stat *st,int type,struct FTW *pos) {
    REQUIRE(pos->level<32 && ++checked<=MAX_ENTRIES && st->st_dev==scratch);
    if(type==FTW_F)REQUIRE(!st->st_size && S_ISREG(st->st_mode));
    else if(type==FTW_SL){
        char to[PATH_MAX],from[PATH_MAX],p[PATH_MAX];int k=snprintf(p,sizeof p,"/source%s",f+8);
        REQUIRE(k>=7 && k<PATH_MAX);
        ssize_t a=readlink(f,to,sizeof to),b=readlink(p,from,sizeof from);
        REQUIRE(a>0 && a==b && a<PATH_MAX && !memcmp(to,from,(size_t)a));
    }else REQUIRE(type==FTW_D);
    return 0;
}
static int run(const char *part){
    struct stat a,b;
    struct statfs x,y;struct statvfs flags;
    REQUIRE(getuid()==0 && prctl(PR_GET_NO_NEW_PRIVS,0,0,0,0)==1 && getpid()>1);
    REQUIRE(!lstat("/",&a) && !lstat("/source",&b) && S_ISDIR(b.st_mode) && a.st_dev!=b.st_dev);
    REQUIRE(!statfs("/",&x) && x.f_type==TMPFS_MAGIC && !statfs("/source",&y) && y.f_type==EXT4_SUPER_MAGIC);
    REQUIRE(!statvfs("/source",&flags) && (flags.f_flag&ST_RDONLY) && (flags.f_flag&ST_NOEXEC));
    REQUIRE(!statvfs("/",&flags) && (flags.f_flag&ST_NOSUID) && (flags.f_flag&ST_NODEV));
    REQUIRE(access("/home",F_OK) && access("/dev",F_OK) && access("/proc",F_OK) && access("/sys",F_OK) && access("/run",F_OK));
    origin=b.st_dev;scratch=a.st_dev;
    REQUIRE(!nftw("/source",copy_meta,24,FTW_PHYS|FTW_MOUNT));
    REQUIRE(!nftw("/replica",verify,24,FTW_PHYS|FTW_MOUNT) && checked==entries);
    unsigned total=0,expected=0;
    if(!strcmp(part,"system")){total=2725;expected=214;}
    else if(!strcmp(part,"vendor")){total=5077;expected=189;}
    else if(!strcmp(part,"odm")){total=44;expected=0;}
    REQUIRE(total==entries && attrs==labels+capabilities+other);
    printf("replica=%s|entries=%u|links=%u|files=%u|contents=empty|attrs=%u|labels=%u|caps=%u|other=%u|unsupported=%u\n",
        part,entries,links,files,attrs,labels,capabilities,other,unavailable);
    FILE *work=fopen("/changes","wxe");
    REQUIRE(work);
    for(unsigned i=0;i<links;i++){
        if(should_change(part,paths[i]+9)){
            REQUIRE(!strncmp(paths[i],"/replica/",9) && !strchr(paths[i],'\n') && !strchr(paths[i],'\t'));
            REQUIRE(fprintf(work,"%s\n",paths[i]+9)>0);
            corrected++;
        }
        free(paths[i]);
    }
    REQUIRE(!fclose(work) && corrected==expected);
    return 0;
}
static int apply(const char *part,int undo) {
    struct statfs st;struct stat a,b;
    REQUIRE(getuid()==0 && prctl(PR_GET_NO_NEW_PRIVS,0,0,0,0)==1 && getpid()>1);
    REQUIRE(!statfs("/",&st) && st.f_type==TMPFS_MAGIC && access("/home",F_OK) && access("/dev",F_OK) && access("/proc",F_OK) && access("/sys",F_OK) && access("/run",F_OK));
    REQUIRE(!lstat("/",&a) && !lstat("/replica",&b) && a.st_dev==b.st_dev && S_ISDIR(b.st_mode));
    scratch=b.st_dev;
    REQUIRE(!nftw("/replica",verify,24,FTW_PHYS|FTW_MOUNT));
    FILE *work=fopen("/changes","re");
    REQUIRE(work && chdir("/replica")==0);
    char path[PATH_MAX];
    while(fgets(path,sizeof path,work)){
        char *end=strchr(path,'\n');
        REQUIRE(end && end!=path);
        *end=0;
        REQUIRE(path[0]!='/' && !strstr(path,"..") && should_change(part,path));
        REQUIRE(lstat(path,&a)==0 && a.st_dev==scratch && S_ISLNK(a.st_mode) && a.st_uid==0 && a.st_gid==(undo?2000:0));
        REQUIRE(lchown(path,(uid_t)-1,undo?0:2000)==0);
        REQUIRE(!lstat(path,&b) && a.st_ino==b.st_ino && a.st_dev==b.st_dev && S_ISLNK(b.st_mode) && b.st_gid==(undo?0:2000));
        changed++;
    }
    REQUIRE(feof(work) && !ferror(work) && !fclose(work));
    printf("operation=%s|part=%s|links=%u\n",undo?"undo":"adjust",part,changed);
    return 0;
}
int main(int argc,char **argv) {
    if(argc==2&&!strcmp(argv[1],"--self-test")){
        REQUIRE(should_change("system","init") && should_change("system","system/bin/ls"));
        REQUIRE(should_change("system","system/apex/x/bin/test") && !should_change("system","system/lib64/foo"));
        REQUIRE(!should_change("odm","bin/ls") && should_change("vendor","bin/f"));
        return 0;
    }
    REQUIRE(argc==3 && (!strcmp(argv[2],"system")||!strcmp(argv[2],"odm")||!strcmp(argv[2],"vendor")));
    if(!strcmp(argv[1],"copy"))return run(argv[2]);
    REQUIRE(!strcmp(argv[1],"adjust")||!strcmp(argv[1],"undo"));
    return apply(argv[2],!strcmp(argv[1],"undo"));
}
