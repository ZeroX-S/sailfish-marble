// SPDX-License-Identifier: GPL-2.0-only
/* Bounded reader for Linux /dev/kmsg. Never clear the ring, change the log
 * level or persist message text. All three stages use independent readers. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <poll.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <time.h>
#include <unistd.h>

#define LIMIT 32768u
#define DEADLINE_US 95000000ULL
#define CHUNK 16384
struct stats {
    uint64_t first, last, start_us, last_us, missing;
    unsigned records, backwards, kernel, version, board, panic, ahb, pm,
             adc, watchdog, firmware, blocked, overrun, high, severe;
};
static int decimal(const char **s, char separator, uint64_t *v) {
    const char *p=*s;
    uint64_t n=0;
    if (*p<'0'||*p>'9') return -1;
    do {
        unsigned d=*p-'0';
        if (n>(UINT64_MAX-d)/10) return -1;
        n=n*10+d;
        ++p;
    } while (*p>='0' && *p<='9');
    if (*p!=separator) return -1;
    *v=n;
    *s=p+1;
    return 0;
}
static bool valid_boot(const char *s) {
    if (strlen(s)!=36) return false;
    for (size_t i=0;i<36;i++) {
        if (i==8 || i==13 || i==18 || i==23) {
            if (s[i]!='-') return false;
        } else if (!strchr("0123456789abcdef",s[i])) return false;
    }
    return true;
}
static int parse(struct stats *st,char *line,size_t length) {
    const char *p=line;
    uint64_t level,seq,tick;
    if (!length || length>=CHUNK || st->records>=LIMIT ||
        memchr(line,0,length) || line[length-1]!='\n') return -1;
    line[length]=0;
    if (decimal(&p,',',&level) || level>191 || decimal(&p,',',&seq) ||
        decimal(&p,',',&tick) || seq==UINT64_MAX) return -1;
    char *end=strchr(p,';');
    if (!end || end==p || end>=strchr(p,'\n') || end-p>256) return -1;
    char *msg=end+1;
    msg[strcspn(msg,"\n")]=0; /* ignore continuation dictionaries */
    if (st->records) {
        if (seq<=st->last) return -1;
        st->missing+=seq-st->last-1;
        if (tick<st->last_us) st->backwards++;
    } else {
        st->first=seq;
        st->start_us=tick;
    }
    st->last=seq; st->last_us=tick;
    st->records++;
    if (strstr(msg,"marble_") && strstr(msg,"=blocked")) st->blocked++;
    if (level>=8) return 0; /* user messages cannot prove kernel identity */
    st->kernel++;
    if (level<=3) st->high++;
    if (level<=2) st->severe++;
    if (!strncmp(msg,"Linux version ",14)) st->version++;
    if (strstr(msg,"Machine model: Marble based on Qualcomm Technologies, Inc SM7475")) st->board++;
    if (strstr(msg,"Kernel panic") || strstr(msg,"BUG: ") || strstr(msg,"Oops: ") ||
        strstr(msg,"WARNING: CPU:") || strstr(msg,"Unable to handle kernel")) st->panic++;
    if (strcasestr(msg,"kgsl")) {
        if (strstr(msg,"AHB")) st->ahb++;
        if (strstr(msg,"Runtime PM usage count underflow")) st->pm++;
    }
    if (strcasestr(msg,"qcom") && strcasestr(msg,"adc") &&
        (strcasestr(msg,"error") || strcasestr(msg,"failed") || strstr(msg,"no channels"))) st->adc++;
    if (strcasestr(msg,"watchdog") && (strcasestr(msg,"bark") || strcasestr(msg,"lockup") ||
        strcasestr(msg,"hung") || strcasestr(msg,"timeout") || strcasestr(msg,"failed to register"))) st->watchdog++;
    if (strstr(msg,"qcom-iris") && strstr(msg,"vpu20_4v.mbn failed")) st->firmware++;
    return 0;
}
static int format(char *buf,size_t cap,const struct stats *s,const char *id,const char *phase,
                  uint64_t begin,uint64_t until) {
    if (!s->records || !valid_boot(id) || until<begin) return -1;
    int n=snprintf(buf,cap,
       "schema=marble-kmsg-1|boot=%s|phase=%s|begin_us=%" PRIu64 "|until_us=%" PRIu64
       "|first=%" PRIu64 "|last=%" PRIu64 "|start_us=%" PRIu64 "|last_us=%" PRIu64
       "|records=%u|kernel=%u|missing=%" PRIu64 "|overrun=%u|backwards=%u|version=%u|board=%u"
       "|panic=%u|ahb=%u|pm=%u|adc=%u|watchdog=%u|iris=%u|blocked=%u|high=%u|severe=%u\n",
       id,phase,begin,until,s->first,s->last,s->start_us,s->last_us,s->records,s->kernel,s->missing,
       s->overrun,s->backwards,s->version,s->board,s->panic,s->ahb,s->pm,s->adc,s->watchdog,
       s->firmware,s->blocked,s->high,s->severe);
    return n>0 && (size_t)n<cap ? n:-1;
}
#ifndef MARBLE_WINDOW_TEST
static uint64_t mono(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC,&t)!=0) _exit(16);
    return (uint64_t)t.tv_sec*1000000+(uint64_t)t.tv_nsec/1000;
}
static int boot_id(char *id) {
    int fd=open("/proc/sys/kernel/random/boot_id",O_RDONLY|O_CLOEXEC|O_NOFOLLOW);
    if (fd<0) return -1;
    ssize_t n=read(fd,id,38);
    close(fd);
    if (n!=37 || id[36]!='\n') return -1;
    id[36]=0;
    return valid_boot(id)?0:-1;
}
static int collect(int fd,struct stats *s,uint64_t deadline) {
    char buf[CHUNK+1];
    while (s->records<LIMIT) {
        ssize_t n=read(fd,buf,CHUNK);
        if (n>0) {
            if (parse(s,buf,(size_t)n)) return 21;
            continue;
        }
        if (!n) return 22;
        if (errno==EINTR) continue;
        if (errno==EPIPE) {
            if (++s->overrun>8) return 23;
            continue;
        }
        if (errno!=EAGAIN) return 24;
        uint64_t now=mono();
        if (now>=deadline) return s->records ? 0:25;
        struct pollfd p={.fd=fd,.events=POLLIN};
        int ms=(int)((deadline-now+999)/1000);
        if (poll(&p,1,ms)<0 && errno!=EINTR) return 26;
        if (p.revents&(POLLHUP|POLLNVAL)) return 27;
    }
    return 28;
}
int main(int argc,char **argv) {
    if (argc!=2 || (strcmp(argv[1],"begin") && strcmp(argv[1],"switch") && strcmp(argv[1],"follow"))) return 2;
    bool follow=!strcmp(argv[1],"follow");
    alarm(follow?100:2);
    char id[39],end[39],out[768];
    if(getuid() || geteuid() || boot_id(id)) return 11;
    uint64_t t0=mono();
    int fd=open("/dev/kmsg",O_RDONLY|O_CLOEXEC|O_NONBLOCK|O_NOFOLLOW|O_NOCTTY);
    if(fd<0) return 12;
    struct stat st;
    if (fstat(fd,&st) || !S_ISCHR(st.st_mode) || major(st.st_rdev)!=1 || minor(st.st_rdev)!=11) return 13;
    struct stats s={0};
    int rc=collect(fd,&s,follow?DEADLINE_US:0);
    close(fd);
    if (rc) return rc;
    if (boot_id(end) || strcmp(id,end)) return 14;
    int count=format(out,sizeof out,&s,id,argv[1],t0,mono());
    if (count<0 || write(STDOUT_FILENO,out,(size_t)count)!=count) return 15;
    return 0;
}
#else
#include "cases.inc"
#endif
