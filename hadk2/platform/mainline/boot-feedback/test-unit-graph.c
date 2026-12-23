/* SPDX-License-Identifier: GPL-2.0-only */
#define _GNU_SOURCE
#include <fcntl.h>
#include <grp.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <unistd.h>

int main(int argc,char **argv)
{
    if(argc!=3||geteuid()!=0||strncmp(argv[2],"/sys/fs/cgroup/marble-boot-feedback-test.",40)||strstr(argv[2],".."))return 2;
    FILE *input=fopen(argv[1],"r");char unit[8192];
    if(!input)return 2;
    size_t size=fread(unit,1,sizeof unit-1,input);unit[size]=0;
    if(ferror(input)||!feof(input)||fclose(input))return 2;
    char *command=strstr(unit,"ExecStart=/usr/libexec/marble-boot-feedback/boot-feedback --run\n");
    if(!command)return 2;
    /* Only executable existence is substituted in this unprivileged graph model. */
    const char *replacement="ExecStart=/bin/true\n";char *tail=strchr(command,'\n')+1;
    memmove(command+strlen(replacement),tail,strlen(tail)+1);memcpy(command,replacement,strlen(replacement));
    char cgfile[512];snprintf(cgfile,sizeof cgfile,"%s/cgroup.procs",argv[2]);
    int fd=open(cgfile,O_WRONLY|O_CLOEXEC);
    if(fd<0||dprintf(fd,"%ld\n",(long)getpid())<0||close(fd))return 2;
    if(unshare(CLONE_NEWNS)||mount(NULL,"/",NULL,MS_REC|MS_PRIVATE,NULL)||
       mount("tmpfs","/run","tmpfs",MS_NOSUID|MS_NODEV,"mode=0755,size=16m"))return 2;
    if(mkdir("/run/boot-feedback-units",0755)||mkdir("/run/boot-feedback-units/sysinit.target.wants",0755))return 2;
    FILE *out=fopen("/run/boot-feedback-units/marble-boot-feedback.service","w");
    if(!out||fputs(unit,out)<0||fclose(out))return 2;
    if(symlink("../marble-boot-feedback.service","/run/boot-feedback-units/sysinit.target.wants/marble-boot-feedback.service"))return 2;
    fd=open("/run/marble-hardware",O_WRONLY|O_CREAT|O_EXCL,0644);if(fd<0||close(fd))return 2;
    if(setenv("SYSTEMD_UNIT_PATH","/run/boot-feedback-units:/etc/systemd/system:/usr/lib/systemd/system",1))return 2;
    if(setgroups(0,NULL)||setgid(65534)||setuid(65534)||prctl(PR_SET_NO_NEW_PRIVS,1,0,0,0))return 2;
    char *args[]={"/usr/lib/systemd/systemd","--test","--system","--unit=graphical.target","--log-level=debug","--log-target=console",NULL};
    execv(args[0],args);return 3;
}
