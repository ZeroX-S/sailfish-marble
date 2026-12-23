// SPDX-License-Identifier: MIT
// This callback belongs to one unprivileged offscreen libhybris client.
// Read the real KGSL property first. Only the model string returned to this
// client's Adreno HAL is varied. No write to a device property or GPU command.
#include <errno.h>
#include <stdint.h>
#include <stdatomic.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <fcntl.h>
struct query { unsigned type; void *value; size_t size; };
#define QUERY _IOWR(9,2,struct query)
_Static_assert(sizeof(struct query)==24 && QUERY==0xc0180902UL,"arm64 KGSL UAPI");
extern void hybris_set_hook_callback(void *(*)(const char *, const char *));
static struct stat kgsl;
static int use_board;
static atomic_uint matched, models, adjusted, mismatch, calls;
static const char original[32]="Adreno730v3", board[32]="Adreno725v1";
static int query_fd(int fd, unsigned cmd, void *arg)
{
    int result=ioctl(fd,(unsigned long)cmd,arg);
    if (cmd!=QUERY || result || !arg) return result;
    int saved=errno;
    struct query q;
    memcpy(&q,arg,sizeof q);
    calls++;
    if (q.type==0x29) {
        struct stat info;
        models++;
        if (q.value && q.size==sizeof original && !fstat(fd,&info) &&
            S_ISCHR(info.st_mode) && info.st_rdev==kgsl.st_rdev &&
            !memcmp(q.value,original,sizeof original)) {
            if (use_board) {memcpy(q.value,board,sizeof board);adjusted++;}
        } else mismatch++;
    }
    errno=saved;
    return result;
}
static void *adreno_property(const char *sym,const char *module)
{
    if (!module || !sym || strcmp(sym,"ioctl")) return NULL;
    const char *s=strrchr(module,'/');
    s=s?s+1:module;
    if (strcmp(s,"libgsl.so") && strcmp(s,"libEGL_adreno.so") &&
        strcmp(s,"libGLESv2_adreno.so") && strcmp(s,"libadreno_utils.so")) return NULL;
    matched++;
    return query_fd;
}
static int present(int adjusted_mode) {
    if (stat("/dev/kgsl-3d0",&kgsl) || !S_ISCHR(kgsl.st_mode)) return 30;
    int fd=open("/dev/kgsl-3d0",O_RDWR|O_CLOEXEC);
    if (fd<0) return 31;
    char name[32]={0};
    struct query check={0x29,name,sizeof name};
    if(ioctl(fd,QUERY,&check) || memcmp(name,original,sizeof original)) return 32;
    printf("physical=%s",name);
    const unsigned ids[]={0x17,0x1a,0x1b,0x25,0x2a};
    for (unsigned i=0;i<sizeof ids/sizeof ids[0];++i){
        unsigned val=0;
        check=(struct query){ids[i],&val,sizeof val};
        int rc=ioctl(fd,QUERY,&check);
        if (rc) printf("|p%02x=unsupported",ids[i]);
        else printf("|p%02x=%u",ids[i],val);
    }
    printf("|view=%s\n",adjusted_mode?"board":"current");
    if(close(fd)) return 33;
    use_board=adjusted_mode;
    hybris_set_hook_callback(adreno_property);
    return 0;
}
static int summary(void) {
    printf("links=%u|properties=%u|models=%u|changed=%u|invalid=%u\n",
           matched,calls,models,adjusted,mismatch);
    return mismatch?34:0;
}
