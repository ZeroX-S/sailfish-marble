// SPDX-License-Identifier: GPL-2.0-only
#define _GNU_SOURCE
#include <errno.h>
#include <linux/tipc.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include "qrtr-socket-filter.h"

static bool rejects_socket(int family, int type)
{
    int fd = socket(family, type, 0);
    if (fd >= 0) {
        close(fd);
        return false;
    }
    return errno == EAFNOSUPPORT;
}

int main(void)
{
    if (getuid() != 1001 || restrict_local_hardware_sockets(true) != 0)
        return 1;
    if (!rejects_socket(AF_INET, SOCK_DGRAM) || !rejects_socket(AF_TIPC, SOCK_STREAM))
        return 1;

    int receiver = socket(AF_TIPC, SOCK_RDM | SOCK_CLOEXEC, 0);
    int sender = socket(AF_TIPC, SOCK_RDM | SOCK_CLOEXEC, 0);
    if (receiver < 0 || sender < 0) {
        perror("local radio TIPC socket");
        return 1;
    }
    const uint32_t instance = (uint32_t)getpid();
    const struct sockaddr_tipc service = {
        .family = AF_TIPC,
        .addrtype = TIPC_SERVICE_RANGE,
        .scope = TIPC_NODE_SCOPE,
        .addr.nameseq = {.type = 10721, .lower = instance, .upper = instance},
    };
    const struct sockaddr_tipc address = {
        .family = AF_TIPC,
        .addrtype = TIPC_SERVICE_ADDR,
        .scope = TIPC_NODE_SCOPE,
        .addr.name.name = {.type = 10721, .instance = instance},
    };
    const struct timeval timeout = {.tv_sec = 1};
    const char payload[] = "marble-tipc-local";
    char result[sizeof(payload)] = {0};
    if (setsockopt(receiver, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)) != 0 ||
        bind(receiver, (const struct sockaddr *)&service, sizeof(service)) != 0 ||
        sendto(sender, payload, sizeof(payload), 0,
               (const struct sockaddr *)&address, sizeof(address)) != sizeof(payload) ||
        recv(receiver, result, sizeof(result), 0) != sizeof(result) ||
        memcmp(result, payload, sizeof(payload)) != 0) {
        perror("local radio TIPC round trip");
        return 1;
    }
    close(sender);
    close(receiver);
    puts("marble_radio_tipc_local=ready|uid=1001|scope=node|socket=rdm");
    return 0;
}
