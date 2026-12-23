// SPDX-License-Identifier: MIT
// Lab-only Android init socket. No host logger, device or Binder access.
#define _GNU_SOURCE
#include <stdint.h>
#include <unistd.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <poll.h>

static int diagnostic(FILE *out, char *s, size_t n) {
    if (n < 16 || (unsigned char)s[11]<4 || (unsigned char)s[11]>7) return 0;
    if (s[0]!=0 && s[0]!=3 && s[0]!=4) return 0;
    const char *tag=s+12, *stop=memchr(tag,0,n-12);
    if (!stop || stop==tag || stop-tag>90 || stop+1>=s+n) return 0;
    size_t bytes=strnlen(stop+1,(size_t)(s+n-stop-1));
    if (!bytes) return 0;
    if (s[11]<5 && !strcasestr(tag,"health") && !strcasestr(tag,"service")) return 0;
    fprintf(out,"android_log=%d|%s|",s[11],tag);
    for(size_t i=0; i<bytes && i<248; ++i) {
        unsigned char c=stop[1+i];
        fputc((c>=32 && c<=126)?c:' ',out);
    }
    fputc('\n',out);
    return 1;
}
static int consumer(void) {
    const char *value=getenv("ANDROID_SOCKET_logdw");
    if (!value || getuid()!=1000 || getgid()!=1000 || getppid()!=1 ||
        prctl(PR_GET_NO_NEW_PRIVS,0,0,0,0)!=1 || access("/.session",R_OK) ||
        !access("/dev/block",F_OK) || !access("/dev/snd",F_OK) || !access("/run",F_OK))return 56;
    FILE *in=fopen("/proc/self/uid_map","re");
    unsigned int a,b,c;
    if(!in || fscanf(in,"%u %u %u",&a,&b,&c)!=3 || a!=0 || b!=500000 || c!=65536)return 56;
    fclose(in);
    char *end=NULL;
    int fd=(int)strtol(value,&end,10), type=0;
    struct sockaddr_un sa={0};
    socklen_t len=sizeof sa, tlen=sizeof type;
    if(*end||fd<3||fd>2047||getsockname(fd,(struct sockaddr*)&sa,&len)||
       sa.sun_family!=AF_UNIX||strcmp(sa.sun_path,"/dev/socket/logdw")||
       getsockopt(fd,SOL_SOCKET,SO_TYPE,&type,&tlen)||type!=SOCK_DGRAM)return 56;
    FILE *out=fopen("/evidence/logd","wxe");
    if(!out)return 57;
    setvbuf(out,NULL,_IOLBF,0);
    fputs("writer=android_init|socket=private\n",out);
    alarm(26);
    for (int i=0;i<512 && access("/evidence/done",F_OK);) {
        struct pollfd p={fd,POLLIN,0};
        int rc=poll(&p,1,100);
        if(!rc)continue;
        if(rc!=1||!(p.revents&POLLIN))return 58;
        char data[4096];
        ssize_t n=recv(fd,data,sizeof data,0);
        if(n<1)return 59;
        diagnostic(out,data,n);i++;
    }
    fclose(out);
    return 0;
}
int main(int argc, char **argv) {
    if(argc==2 && !strcmp(argv[1],"--self-test")){
        char sample[32]={0};
        sample[11]=6;
        memcpy(sample+12,"Health\0probe",12);
        if(!diagnostic(stdout,sample,sizeof sample)||diagnostic(stdout,sample,12))return 1;
        sample[0]=1;
        if(diagnostic(stdout,sample,sizeof sample))return 1;
        return 0;
    }
    return argc==1?consumer():56;
}
