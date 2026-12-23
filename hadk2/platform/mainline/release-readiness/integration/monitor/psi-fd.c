// Compare the old and new PSI write lengths in the same isolated view.
#define _GNU_SOURCE
#include <stdio.h>
#include <errno.h>
#include <unistd.h>
#include <string.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/vfs.h>
int main(void)
{
    if (access("/run/marble-test-only",R_OK) || !access("/sys/power",F_OK))return 10;
    const char *triggers[]={"some 200000 2000000","full 100000 2000000"};
    for(int i=0;i<2;i++)for(int n=0;n<=1;n++){
        int fd=open("/proc/pressure/memory",O_RDWR|O_CLOEXEC|O_NONBLOCK);
        if (fd<0) {perror("psi open");return 1;}
        struct statfs fs;
        if (fstatfs(fd,&fs))return 2;
        errno=0;
        ssize_t wrote=write(fd,triggers[i],strlen(triggers[i])+n);
        int error=errno;
        struct pollfd pf={fd,POLLPRI,0};
        int pr=poll(&pf,1,5);
        printf("direct_psi=%d|nul=%d|write=%zd|errno=%d|poll=%d|revents=%x|fs=%lx\n",
                i,n,wrote,error,pr,pf.revents,(unsigned long)fs.f_type);
        close(fd);
    }
    return 0;
}
