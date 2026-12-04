// Read just DMS Get Operating Mode. TLV 0x10 is an optional LE16 bitmask.
#include <errno.h>
#include <linux/qrtr.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

static int parse_number(const char *text, uint32_t *number)
{
    char *end;
    errno = 0;
    unsigned long value = strtoul(text, &end, 10);
    if (errno || end == text || *end || value > UINT32_MAX) return -1;
    *number = (uint32_t)value;
    return 0;
}

static unsigned int le16(const uint8_t *bytes)
{
    return bytes[0] | ((unsigned int)bytes[1] << 8);
}

static int report(const uint8_t *reply, size_t size)
{
    if (size < 7 || reply[0] != 2 || le16(reply + 1) != 1 ||
        le16(reply + 3) != 0x002d || le16(reply + 5) != size - 7)
        return -1;
    int reason = -1, error = -1, mode = -1, result = -1;
    for (size_t offset = 7; offset < size;) {
        if (size - offset < 3) return -1;
        const uint8_t *tlv = reply + offset;
        size_t length = le16(tlv + 1);
        if (length > size - offset - 3) return -1;
        switch (tlv[0]) {
        case 0x01:
            if (length != 1) return -1;
            mode = tlv[3];
            break;
        case 0x02:
            if (length != 4) return -1;
            result = le16(tlv + 3);
            error = le16(tlv + 5);
            break;
        case 0x10:
            if (length != 2) return -1;
            reason = le16(tlv + 3);
            break;
        }
        offset += length + 3;
    }
    if (result < 0 || (!result && mode < 0)) return -1;
    if (result) {
        printf("dms_offline_reason=query-failed|qmi_error=%d\n", error);
        return 0;
    }
    if (reason >= 0)
        printf("dms_offline_reason=0x%04x|tlv=0x10|mode=%d\n", (unsigned int)reason, mode);
    else
        printf("dms_offline_reason=tlv-absent|tlv=0x10|mode=%d\n", mode);
    return 0;
}

int main(int argc, char **argv)
{
    struct sockaddr_qrtr peer = {.sq_family = AF_QIPCRTR};
    if (argc != 3 || parse_number(argv[1], &peer.sq_node) || parse_number(argv[2], &peer.sq_port))
        return 2;
    int fd = socket(AF_QIPCRTR, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return 1;
    const struct timeval timeout = {.tv_sec = 4};
    const uint8_t request[] = {0x00, 0x01, 0x00, 0x2d, 0x00, 0x00, 0x00};
    uint8_t reply[512];
    ssize_t count = -1;
    if (!setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)) &&
        !connect(fd, (const struct sockaddr *)&peer, sizeof(peer)) &&
        send(fd, request, sizeof(request), 0) == (ssize_t)sizeof(request))
        count = recv(fd, reply, sizeof(reply), MSG_TRUNC);
    close(fd);
    return count < 0 || (size_t)count > sizeof(reply) || report(reply, (size_t)count);
}
