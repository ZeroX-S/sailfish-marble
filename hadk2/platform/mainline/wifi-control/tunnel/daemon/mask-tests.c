/* The generated include contains the exact function compiled into the plugin. */
#include <arpa/inet.h>
#include <errno.h>
#include <stdio.h>
#include "link-prefix.inc"
static int parsed(const struct in6_addr *a)
{
    char text[INET6_ADDRSTRLEN];
    return inet_ntop(AF_INET6,a,text,sizeof(text)) ? ipv6_link_prefix(text) : -EIO;
}
int main(void)
{
    struct in6_addr good = IN6ADDR_ANY_INIT;
    if (parsed(&good)!=-EINVAL || ipv6_link_prefix(NULL)!=-EINVAL ||
        ipv6_link_prefix("not a mask")!=-EINVAL || ipv6_link_prefix("64")!=-EINVAL ||
        ipv6_link_prefix("255.255.255.0")!=-EINVAL) return 1;
    for (int i=0;i<128;i++) {
        good.s6_addr[i/8] |= 0x80 >> (i%8);
        if (parsed(&good)!=i+1) return 2;
    }
    for (int i=0;i<127;i++) {
        struct in6_addr gap=good;
        gap.s6_addr[i/8] &= ~(0x80 >> (i%8));
        if (parsed(&gap)!=-EINVAL) return 3;
    }
    printf("ipv6_masks=128|noncontiguous_refused=127|other_refused=5\n");
    return 0;
}
