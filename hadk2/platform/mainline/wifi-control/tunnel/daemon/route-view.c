/* Read only the two synthetic tunnel ends. Refuse any physical interface. */
#define _DEFAULT_SOURCE 1
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <stdio.h>
#include <string.h>

static const char *peer_state(struct sockaddr *s,struct sockaddr *local)
{
    if (!s) return "absent";
    if (s->sa_family != AF_INET6) return "other";
    struct in6_addr *a = &((struct sockaddr_in6 *)s)->sin6_addr;
    if (IN6_IS_ADDR_UNSPECIFIED(a)) return "unspecified";
    if (IN6_ARE_ADDR_EQUAL(a,&((struct sockaddr_in6 *)local)->sin6_addr)) return "self";
    return "distinct";
}
int main(void)
{
    struct ifaddrs *all = NULL;
    int observed = 0;
    if (getifaddrs(&all) != 0) return 1;
    for (struct ifaddrs *i = all; i; i = i->ifa_next)
        if (strcmp(i->ifa_name,"lo") && strcmp(i->ifa_name,"ethtrial") &&
            strcmp(i->ifa_name,"wg0")) return 2;
    for (struct ifaddrs *i = all; i; i = i->ifa_next) {
        if (strcmp(i->ifa_name,"wg0") || !i->ifa_addr ||
            i->ifa_addr->sa_family != AF_INET6) continue;
        char addr[INET6_ADDRSTRLEN], mask[INET6_ADDRSTRLEN];
        if (!(i->ifa_flags & IFF_POINTOPOINT) || !i->ifa_netmask ||
            i->ifa_netmask->sa_family != AF_INET6 ||
            !inet_ntop(AF_INET6,&((struct sockaddr_in6 *)i->ifa_addr)->sin6_addr,addr,sizeof(addr)) ||
            !inet_ntop(AF_INET6,&((struct sockaddr_in6 *)i->ifa_netmask)->sin6_addr,mask,sizeof(mask))) return 3;
        if (strcmp(addr,"fd00:45::2")) continue;
        printf("ifaddrs=wg0|local_match=1|p2p=1|peer=%s|mask=%s\n",
               peer_state(i->ifa_dstaddr,i->ifa_addr),mask);
        observed++;
    }
    freeifaddrs(all);
    return observed != 1;
}
