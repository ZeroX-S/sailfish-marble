// SPDX-License-Identifier: MIT
#include "wire.h"
#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>

static int connect_mock(const char *broker, pid_t *child)
{
    int pair[2];
    assert(!socketpair(AF_UNIX, SOCK_SEQPACKET, 0, pair));
    *child = fork();
    assert(*child >= 0);
    if (!*child) {
        close(pair[0]);
        assert(dup2(pair[1], STDIN_FILENO) == STDIN_FILENO);
        close(pair[1]);
        execl(broker, broker, (char *)NULL);
        _exit(127);
    }
    close(pair[1]);
    return pair[0];
}

static void close_mock(int fd, pid_t child)
{
    close(fd);
    int status;
    assert(waitpid(child, &status, 0) == child && WIFEXITED(status) && WEXITSTATUS(status) == 0);
}

static void test(const char *broker, const char *mime, bool encode)
{
    pid_t child;
    const int fd = connect_mock(broker, &child);
    struct codec_msg open = {.op = CODEC_OPEN, .flags = encode ? CODEC_ENCODE : 0,
                             .width = 176, .height = 144, .fps = 30, .format = 19};
    strcpy(open.mime, mime);
    int output;
    assert(!codec_exchange(fd, &open, -1, &output) && output < 0);
    unsigned char frame[176 * 144 * 3 / 2] = {0};
    struct codec_msg push = {.op = CODEC_PUSH, .size = encode ? sizeof frame : 64,
                             .pts = 125000, .flags = CODEC_KEY};
    int input = codec_memfd(frame, push.size);
    assert(input >= 0);
    assert(!codec_exchange(fd, &push, input, &output) && output < 0);
    close(input);
    struct codec_msg reply = {.op = CODEC_PULL};
    int result = codec_exchange(fd, &reply, -1, &output);
    if (result == -EAGAIN) {
        reply = (struct codec_msg){.op = CODEC_PULL};
        result = codec_exchange(fd, &reply, -1, &output);
    }
    assert(!result && output >= 0 && reply.pts == 125000);
    const unsigned char *bytes = mmap(NULL, reply.size, PROT_READ, MAP_PRIVATE, output, 0);
    assert(bytes != MAP_FAILED);
    if (encode) {
        assert(reply.size == 7 && bytes[4] == 0x65 && (reply.flags & CODEC_KEY));
    } else {
        assert(reply.format == 19 && reply.width == 176 && reply.height == 144);
        assert(reply.size == sizeof frame && bytes[0] == 31);
        assert(bytes[176 * 144] == 77 && bytes[176 * 144 * 5 / 4] == 131);
    }
    munmap((void *)bytes, reply.size);
    close(output);
    assert(!codec_exchange(fd, &(struct codec_msg){.op = CODEC_DRAIN}, -1, &output));
    reply = (struct codec_msg){.op = CODEC_PULL};
    assert(!codec_exchange(fd, &reply, -1, &output) && (reply.flags & CODEC_EOS) && output < 0);
    close_mock(fd, child);
    printf("broker_v4l2_mock=passed|mime=%s|direction=%s|fd_payload=verified\n", mime, encode ? "encode" : "decode");
}

static void test_software_guard(const char *broker)
{
    // The same mock accepts HEVC through V4L2 above. The Sailfish software
    // backend lacks an HEVC decoder, so a successful open here would expose VPU.
    assert(!setenv("MARBLE_DROIDMEDIA_SOFTWARE_ONLY", "1", 1));
    pid_t child;
    const int fd = connect_mock(broker, &child);
    struct codec_msg open = {.op = CODEC_OPEN, .width = 176, .height = 144};
    strcpy(open.mime, "video/hevc");
    int output;
    assert(codec_exchange(fd, &open, -1, &output) == -ENOTSUP && output < 0);
    close_mock(fd, child);
    puts("broker_software_guard=passed|fake_vpu=available|hevc_open=ENOTSUP");
}

int main(int argc, char **argv)
{
    assert(argc == 2 || (argc == 3 && !strcmp(argv[2], "--verify-software-guard")));
    test(argv[1], "video/avc", false);
    test(argv[1], "video/hevc", false);
    test(argv[1], "video/x-vnd.on2.vp9", false);
    test(argv[1], "video/avc", true);
    test(argv[1], "video/hevc", true);
    if (argc == 3)
        test_software_guard(argv[1]);
    return 0;
}
