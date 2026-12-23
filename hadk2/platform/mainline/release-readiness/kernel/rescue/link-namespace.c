// SPDX-License-Identifier: MIT
// QEMU-only. Move exactly the host end of the dummy CDC-ECM pair into a
// new network namespace. There is no tap, host port or physical network.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <net/if.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <signal.h>
#include <string.h>
#include <unistd.h>
static int read_one(const char *file,const char *expected)
{
    char data[256]={0};
    FILE *f=fopen(file,"r");
    if(!f)return 0;
    int ok=fgets(data,sizeof(data),f)!=NULL;
    fclose(f);
    data[strcspn(data,"\n")]=0;
    return ok&&strcmp(data,expected)==0;
}
static int move_to_peer(unsigned iface,pid_t peer)
{
    struct {
        struct nlmsghdr hdr;
        struct ifinfomsg info;
        struct rtattr target;
        unsigned int pid;
    } req = {0};
    req.hdr.nlmsg_len=NLMSG_LENGTH(sizeof(struct ifinfomsg))+RTA_LENGTH(sizeof(req.pid));
    if(req.hdr.nlmsg_len!=sizeof(req))return 2;
    req.hdr.nlmsg_type=RTM_NEWLINK;
    req.hdr.nlmsg_flags=NLM_F_REQUEST|NLM_F_ACK;
    req.hdr.nlmsg_seq=1;
    req.info.ifi_family=AF_UNSPEC;
    req.info.ifi_index=iface;
    req.target.rta_type=IFLA_NET_NS_PID;
    req.target.rta_len=RTA_LENGTH(sizeof(req.pid));
    req.pid=(unsigned int)peer;
    int s=socket(AF_NETLINK,SOCK_RAW|SOCK_CLOEXEC,NETLINK_ROUTE);
    if(s<0)return 3;
    struct sockaddr_nl dst={.nl_family=AF_NETLINK};
    if(sendto(s,&req,sizeof(req),0,(void*)&dst,sizeof(dst))!=(ssize_t)sizeof(req))return 4;
    union {struct nlmsghdr hdr;unsigned char data[4096];} result;
    ssize_t n=recv(s,&result,sizeof(result),0);
    close(s);
    if(n<(ssize_t)NLMSG_LENGTH(sizeof(struct nlmsgerr))||!NLMSG_OK(&result.hdr,n)||
       result.hdr.nlmsg_type!=NLMSG_ERROR||result.hdr.nlmsg_seq!=1)return 5;
    struct nlmsgerr *err=NLMSG_DATA(&result.hdr);
    if(err->error){errno=-err->error;perror("move dummy ECM");return 6;}
    return 0;
}
int main(int argc,char **argv)
{
    if(argc!=2||geteuid()!=0||strcmp(argv[1],"usb1")||
       !read_one("/sys/firmware/devicetree/base/compatible","linux,dummy-virt")||
       !read_one("/sys/class/net/usb1/address","02:00:00:4d:00:01")||
       !read_one("/sys/class/net/usb0/address","02:00:00:4d:00:02")||
       access("/sys/module/dummy_hcd",F_OK))return 10;
    unsigned iface=if_nametoindex(argv[1]);
    if(!iface)return 11;
    int fds[2];
    if(socketpair(AF_UNIX,SOCK_SEQPACKET|SOCK_CLOEXEC,0,fds))return 12;
    pid_t pid=fork();
    if(pid<0)return 13;
    char ready=1;
    if(!pid){
        close(fds[0]);
        if(unshare(CLONE_NEWNET))_exit(14);
        if(write(fds[1],&ready,1)!=1||read(fds[1],&ready,1)!=1||ready!=1)_exit(15);
        if(!if_nametoindex("usb1")||if_nametoindex("usb0"))_exit(16);
        execl("/bin/busybox","busybox","sh","/lab/host",(char*)NULL);
        _exit(17);
    }
    close(fds[1]);
    if(read(fds[0],&ready,1)!=1||move_to_peer(iface,pid))ready=0;
    if(write(fds[0],&ready,1)!=1)return 18;
    close(fds[0]);
    int status=0;
    if(waitpid(pid,&status,0)!=pid||!WIFEXITED(status))return 19;
    return WEXITSTATUS(status);
}
