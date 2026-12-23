// SPDX-License-Identifier: GPL-2.0-only
#ifndef MARBLE_HALIUM_QRTR_SOCKET_FILTER_H
#define MARBLE_HALIUM_QRTR_SOCKET_FILTER_H

#include <errno.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/netlink.h>
#include <linux/seccomp.h>
#include <stddef.h>
#include <stdbool.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/syscall.h>

/* The radio client also uses one local TIPC socket for the stock data manager. */
static inline int restrict_local_hardware_sockets_with_xfrm(bool allow_radio_tipc, bool allow_xfrm)
{
    enum {
        load_arch, check_arch, invalid_arch, load_syscall, check_uring_setup,
        check_uring_enter, check_socket, check_socketpair, load_family,
        check_unix, check_qrtr, check_netlink, check_tipc, load_origin, check_origin,
        load_protocol, check_protocol, load_type, mask_type, check_type,
        xfrm_load_origin, xfrm_check_origin, xfrm_load_protocol, xfrm_check_protocol,
        xfrm_load_type, xfrm_mask_type, xfrm_check_type, deny_socket, allow_syscall,
    };
#define SKIP(from, to) ((to) - (from) - 1)
    struct sock_filter filter[] = {
        [load_arch] = BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, arch)),
        [check_arch] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_AARCH64, 1, 0),
        [invalid_arch] = BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        [load_syscall] = BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
        [check_uring_setup] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_io_uring_setup,
            SKIP(check_uring_setup, deny_socket), 0),
        [check_uring_enter] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_io_uring_enter,
            SKIP(check_uring_enter, deny_socket), 0),
        [check_socket] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_socket,
            SKIP(check_socket, load_family), 0),
        [check_socketpair] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_socketpair,
            0, SKIP(check_socketpair, allow_syscall)),
        [load_family] = BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[0])),
        [check_unix] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AF_UNIX,
            SKIP(check_unix, allow_syscall), 0),
        [check_qrtr] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AF_QIPCRTR,
            SKIP(check_qrtr, allow_syscall), 0),
        [check_netlink] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AF_NETLINK,
            allow_xfrm ? SKIP(check_netlink, xfrm_load_origin) : SKIP(check_netlink, deny_socket), 0),
        [check_tipc] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AF_TIPC,
            allow_radio_tipc ? 0 : SKIP(check_tipc, deny_socket), SKIP(check_tipc, deny_socket)),
        [load_origin] = BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
        [check_origin] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_socket,
            0, SKIP(check_origin, deny_socket)),
        [load_protocol] = BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[2])),
        [check_protocol] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 0,
            0, SKIP(check_protocol, deny_socket)),
        [load_type] = BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[1])),
        [mask_type] = BPF_STMT(BPF_ALU | BPF_AND | BPF_K, ~(unsigned int)(SOCK_CLOEXEC | SOCK_NONBLOCK)),
        [check_type] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SOCK_RDM,
            SKIP(check_type, allow_syscall), SKIP(check_type, deny_socket)),
        [xfrm_load_origin] = BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
        [xfrm_check_origin] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_socket,
            0, SKIP(xfrm_check_origin, deny_socket)),
        [xfrm_load_protocol] = BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[2])),
        [xfrm_check_protocol] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, NETLINK_XFRM,
            0, SKIP(xfrm_check_protocol, deny_socket)),
        [xfrm_load_type] = BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[1])),
        [xfrm_mask_type] = BPF_STMT(BPF_ALU | BPF_AND | BPF_K, ~(unsigned int)(SOCK_CLOEXEC | SOCK_NONBLOCK)),
        [xfrm_check_type] = BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SOCK_RAW,
            SKIP(xfrm_check_type, allow_syscall), 0),
        [deny_socket] = BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EAFNOSUPPORT),
        [allow_syscall] = BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
    };
#undef SKIP
    struct sock_fprog program = {
        .len = sizeof(filter) / sizeof(filter[0]),
        .filter = filter,
    };

    if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) < 0)
        return -1;
    return prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &program);
}

static inline int restrict_local_hardware_sockets(bool allow_radio_tipc)
{
    return restrict_local_hardware_sockets_with_xfrm(allow_radio_tipc, false);
}

static inline int restrict_qrtr_client_sockets(void)
{
    return restrict_local_hardware_sockets(false);
}

#endif
