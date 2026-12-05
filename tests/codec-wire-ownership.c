/* Unit-test receive-side ownership with synthetic syscall returns. */
#define _GNU_SOURCE
#include "../device/peripherals/media/droidmedia/codec/wire.h"
#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

enum scenario { END_OF_STREAM, EMPTY_WITH_FD, ERROR_REPLY, EOS_WITH_DATA, NORMAL };
static enum scenario scenario;
static int transferred;

ssize_t __wrap_sendmsg(int socket, const struct msghdr *hdr, int flags)
{
    (void)socket; (void)flags;
    return hdr->msg_iov[0].iov_len;
}

ssize_t __wrap_recvmsg(int socket, struct msghdr *hdr, int flags)
{
    (void)socket; (void)flags;
    if (scenario == END_OF_STREAM) {
        hdr->msg_controllen = 0;
        return 0;
    }
    transferred = codec_memfd("X", 1);
    assert(transferred >= 0);
    struct cmsghdr *c = CMSG_FIRSTHDR(hdr);
    c->cmsg_len = CMSG_LEN(sizeof transferred);
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    memcpy(CMSG_DATA(c), &transferred, sizeof transferred);
    hdr->msg_controllen = CMSG_SPACE(sizeof transferred);
    struct codec_msg *m = hdr->msg_iov[0].iov_base;
    *m = (struct codec_msg){.magic=CODEC_MAGIC, .op=CODEC_PULL, .size=1};
    if (scenario == ERROR_REPLY) m->status = -EAGAIN;
    if (scenario == EOS_WITH_DATA) m->flags = CODEC_EOS;
    return scenario == EMPTY_WITH_FD ? 0 : sizeof *m;
}

int main(void)
{
    const int expected[] = {-EPIPE, -EPROTO, -EAGAIN, -EPROTO, 0};
    for (scenario = END_OF_STREAM; scenario <= NORMAL; ++scenario) {
        transferred = -1;
        int out;
        struct codec_msg m = {.op=CODEC_PULL};
        assert(codec_exchange(-1, &m, -1, &out) == expected[scenario]);
        if (scenario == NORMAL) {
            assert(out == transferred && fcntl(out, F_GETFD) >= 0);
            close(out);
        } else {
            assert(out == -1);
            if (transferred >= 0)
                assert(fcntl(transferred, F_GETFD) < 0 && errno == EBADF);
        }
        printf("wire_case=%d ownership=passed\n", scenario);
    }
    return 0;
}
