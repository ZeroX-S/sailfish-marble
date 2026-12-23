#define _GNU_SOURCE
#include "camera-wire.h"
#include "capture-source.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

enum { CONTROL = 3, REQUEST_MS = 5000, TRANSFER_MS = 3000, MAX_ZOOM = 300 };

struct camera_request {
    unsigned mode, zoom;
    bool framed, shared, zoom_handshake;
};

struct frame_transport {
    uint8_t *data;
    size_t stride, bytes;
    int memory_fd;
    unsigned held;
};

static int64_t monotonic_ms(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (int64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

static bool wait_client(int client, short events, int64_t deadline)
{
    struct pollfd pollers[] = {{.fd = client, .events = events | POLLRDHUP}, {.fd = CONTROL}};
    for (;;) {
        int64_t remaining = deadline - monotonic_ms();
        if (remaining <= 0)
            return false;
        int rc = poll(pollers, 2, (int)remaining);
        if (rc < 0 && errno == EINTR)
            continue;
        return rc > 0 && !pollers[1].revents && pollers[0].revents == events;
    }
}

static bool read_request_bytes(int client, uint8_t *data, size_t count, int64_t deadline)
{
    while (count && wait_client(client, POLLIN, deadline)) {
        ssize_t n = recv(client, data, count, MSG_DONTWAIT);
        if (n < 0 && (errno == EINTR || errno == EAGAIN))
            continue;
        if (n <= 0)
            break;
        data += n;
        count -= n;
    }
    return count == 0;
}

static bool send_bytes(int client, const void *data, size_t count, int64_t deadline)
{
    const uint8_t *cursor = data;
    while (count && wait_client(client, POLLOUT, deadline)) {
        ssize_t n = send(client, cursor, count, MSG_NOSIGNAL | MSG_DONTWAIT);
        if (n < 0 && (errno == EINTR || errno == EAGAIN))
            continue;
        if (n <= 0)
            break;
        cursor += n;
        count -= n;
    }
    return count == 0;
}

static unsigned clamped_zoom(unsigned zoom)
{
    return zoom < MARBLE_ZOOM_1X ? MARBLE_ZOOM_1X : zoom > MAX_ZOOM ? MAX_ZOOM : zoom;
}

static bool read_request(int client, struct camera_request *request)
{
    *request = (struct camera_request){.zoom = MARBLE_ZOOM_1X};
    int64_t deadline = monotonic_ms() + REQUEST_MS;
    uint8_t bytes[6];
    if (!read_request_bytes(client, bytes, 1, deadline))
        return false;

    request->zoom_handshake = bytes[0] == 'm' || bytes[0] == 's';
    request->shared = bytes[0] == 'S' || bytes[0] == 's';
    request->framed = request->zoom_handshake || request->shared || bytes[0] == 'M';
    if (!request->framed)
        return bytes[0] == '0';

    if (!read_request_bytes(client, bytes + 1, request->zoom_handshake ? 5 : 2, deadline) ||
        bytes[1] != '0' || bytes[2] < 'a' || bytes[2] >= 'a' + MARBLE_MODE_COUNT)
        return false;
    request->mode = bytes[2] - 'a';
    if (request->zoom_handshake) {
        if (bytes[3] != 'Z')
            return false;
        request->zoom = clamped_zoom((unsigned)bytes[4] << 8 | bytes[5]);
    }
    return true;
}

static bool send_mode(int client, unsigned mode, int memory_fd, int64_t deadline)
{
    uint8_t reply = 'a' + mode;
    if (memory_fd < 0)
        return send_bytes(client, &reply, 1, deadline);

    struct iovec payload = {.iov_base = &reply, .iov_len = 1};
    union {
        struct cmsghdr alignment;
        char bytes[CMSG_SPACE(sizeof(memory_fd))];
    } ancillary = {0};
    struct msghdr message = {
        .msg_iov = &payload, .msg_iovlen = 1,
        .msg_control = ancillary.bytes, .msg_controllen = sizeof(ancillary.bytes),
    };
    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&message);
    cmsg->cmsg_level = SOL_SOCKET;
    cmsg->cmsg_type = SCM_RIGHTS;
    cmsg->cmsg_len = CMSG_LEN(sizeof(memory_fd));
    memcpy(CMSG_DATA(cmsg), &memory_fd, sizeof(memory_fd));
    while (wait_client(client, POLLOUT, deadline)) {
        ssize_t n = sendmsg(client, &message, MSG_NOSIGNAL | MSG_DONTWAIT);
        if (n < 0 && (errno == EINTR || errno == EAGAIN))
            continue;
        return n == 1;
    }
    return false;
}

static bool init_transport(struct frame_transport *frames, size_t bytes, bool shared)
{
    *frames = (struct frame_transport){.bytes = bytes, .memory_fd = -1};
    if (!shared) {
        frames->data = malloc(bytes);
        return frames->data != NULL;
    }

    frames->stride = marble_slot_stride(bytes, (size_t)getpagesize());
    frames->memory_fd = memfd_create("marble-native-camera", MFD_CLOEXEC | MFD_ALLOW_SEALING);
    if (frames->memory_fd < 0)
        return false;
    size_t total = frames->stride * MARBLE_SHM_SLOTS;
    if (ftruncate(frames->memory_fd, total) < 0)
        return false;
    void *map = mmap(NULL, total, PROT_READ | PROT_WRITE, MAP_SHARED, frames->memory_fd, 0);
    if (map == MAP_FAILED)
        return false;
    frames->data = map;
    const int seals = F_SEAL_SHRINK | F_SEAL_GROW | F_SEAL_FUTURE_WRITE | F_SEAL_SEAL;
    return fcntl(frames->memory_fd, F_ADD_SEALS, seals) == 0;
}

static void close_transport(struct frame_transport *frames)
{
    if (frames->memory_fd >= 0) {
        if (frames->data)
            munmap(frames->data, frames->stride * MARBLE_SHM_SLOTS);
        close(frames->memory_fd);
    } else {
        free(frames->data);
    }
}

static bool read_client_commands(int client, struct frame_transport *frames,
                                 unsigned *zoom, unsigned *zoom_bytes, unsigned *zoom_high)
{
    uint8_t input[64];
    ssize_t n = recv(client, input, sizeof(input), MSG_DONTWAIT);
    if (n < 0)
        return errno == EINTR || errno == EAGAIN;
    if (!n)
        return false;

    for (ssize_t i = 0; i < n; ++i) {
        uint8_t byte = input[i];
        if (*zoom_bytes == 2) {
            *zoom_high = (unsigned)byte << 8;
            *zoom_bytes = 1;
        } else if (*zoom_bytes == 1) {
            *zoom = clamped_zoom(*zoom_high | byte);
            *zoom_bytes = 0;
        } else if (byte == 'Z') {
            *zoom_bytes = 2;
        } else if (frames->memory_fd >= 0 && byte >= '0' && byte < '0' + MARBLE_SHM_SLOTS) {
            unsigned bit = 1u << (byte - '0');
            if (!(frames->held & bit))
                return false;
            frames->held &= ~bit;
        } else if (byte != 'F' && byte != 'O' && byte != 'T') {
            return false;
        }
    }
    return true;
}

static unsigned serve_frames(int client, struct marble_camera_source *source,
                              struct frame_transport *frames,
                              const struct camera_request *request)
{
    const struct marble_mode *mode = &marble_modes[request->mode];
    unsigned sent = 0, zoom = request->zoom, zoom_bytes = 0, zoom_high = 0;
    for (;;) {
        struct pollfd pollers[] = {
            {.fd = CONTROL}, {.fd = client, .events = POLLIN | POLLRDHUP},
            {.fd = marble_camera_fd(source), .events = POLLIN},
        };
        int rc = poll(pollers, 3, TRANSFER_MS);
        if (rc < 0 && errno == EINTR)
            continue;
        if (rc <= 0 || pollers[0].revents ||
            (pollers[1].revents & (POLLERR | POLLHUP | POLLNVAL | POLLRDHUP)) ||
            (pollers[2].revents & (POLLERR | POLLHUP | POLLNVAL)))
            break;
        if (pollers[1].revents & POLLIN &&
            !read_client_commands(client, frames, &zoom, &zoom_bytes, &zoom_high))
            break;
        if (!(pollers[2].revents & POLLIN))
            continue;

        struct marble_raw10_image raw;
        int received = marble_camera_next(source, &raw);
        if (received < 0)
            break;
        if (received == 0)
            continue;
        unsigned slot = 0;
        while (slot < MARBLE_SHM_SLOTS && (frames->held & (1u << slot)))
            ++slot;
        if (slot == MARBLE_SHM_SLOTS) {
            if (!marble_camera_release(source))
                break;
            continue;
        }

        uint8_t *out = frames->data + slot * frames->stride;
        bool converted = marble_raw10_to_nv12(&raw, out, frames->bytes, mode->width, mode->height, zoom);
        if (!marble_camera_release(source) || !converted)
            break;

        int64_t deadline = monotonic_ms() + TRANSFER_MS;
        uint8_t tag[] = {'V', slot};
        if (request->shared) {
            if (!send_bytes(client, tag, sizeof(tag), deadline))
                break;
            frames->held |= 1u << slot;
        } else {
            if (request->framed && !send_bytes(client, tag, 1, deadline))
                break;
            if (!send_bytes(client, out, frames->bytes, deadline))
                break;
        }
        if (++sent == 1)
            fprintf(stderr, "marble_native_camera_preview=ready|mode=%u|width=%u|height=%u|transport=%s\n",
                    request->mode, mode->width, mode->height, request->shared ? "sealed-shm" : "stream");
    }
    return sent;
}

static void serve_client(int client, const char *device)
{
    struct camera_request request;
    if (!read_request(client, &request))
        return;

    uint8_t zoom_limit[4];
    marble_encode_zoom_limit(zoom_limit, (float)MAX_ZOOM / 100);
    const struct marble_mode *mode = &marble_modes[request.mode];
    struct frame_transport frames;
    if (!init_transport(&frames, (size_t)mode->width * mode->height * 3 / 2, request.shared)) {
        /* A V4 client can retry without the shared-memory transport. */
        if (request.shared) {
            int64_t deadline = monotonic_ms() + TRANSFER_MS;
            if (send_mode(client, request.mode, -1, deadline) && request.zoom_handshake)
                send_bytes(client, zoom_limit, sizeof(zoom_limit), deadline);
        }
        close_transport(&frames);
        return;
    }

    struct marble_camera_source *source = marble_camera_open(device);
    if (source) {
        int64_t deadline = monotonic_ms() + TRANSFER_MS;
        bool negotiated = !request.framed || send_mode(client, request.mode, frames.memory_fd, deadline);
        if (negotiated && request.zoom_handshake)
            negotiated = send_bytes(client, zoom_limit, sizeof(zoom_limit), deadline);
        unsigned sent = negotiated ? serve_frames(client, source, &frames, &request) : 0;
        marble_camera_close(source);
        fprintf(stderr, "marble_native_camera_session=closed|frames=%u\n", sent);
    } else {
        perror("marble_native_camera_source");
    }
    close_transport(&frames);
}

static int receive_client(void)
{
    uint8_t tag;
    struct iovec payload = {.iov_base = &tag, .iov_len = 1};
    union {
        struct cmsghdr alignment;
        char bytes[CMSG_SPACE(sizeof(int))];
    } ancillary = {0};
    struct msghdr message = {
        .msg_iov = &payload, .msg_iovlen = 1,
        .msg_control = ancillary.bytes, .msg_controllen = sizeof(ancillary.bytes),
    };
    ssize_t n;
    do n = recvmsg(CONTROL, &message, MSG_CMSG_CLOEXEC); while (n < 0 && errno == EINTR);
    if (n <= 0)
        return -1;
    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&message);
    if (!cmsg || cmsg->cmsg_level != SOL_SOCKET || cmsg->cmsg_type != SCM_RIGHTS ||
        cmsg->cmsg_len < CMSG_LEN(0))
        return -1;

    unsigned descriptors = (cmsg->cmsg_len - CMSG_LEN(0)) / sizeof(int);
    int client = -1;
    for (unsigned i = 0; i < descriptors; ++i) {
        int fd;
        memcpy(&fd, CMSG_DATA(cmsg) + i * sizeof(fd), sizeof(fd));
        if (descriptors == 1 && n == 1 && tag == 'C' && !(message.msg_flags & (MSG_TRUNC | MSG_CTRUNC)))
            client = fd;
        else
            close(fd);
    }
    return client;
}

int main(int argc, char **argv)
{
    int socket_type;
    socklen_t length = sizeof(socket_type);
    if (argc != 2 || getsockopt(CONTROL, SOL_SOCKET, SO_TYPE, &socket_type, &length) < 0 ||
        socket_type != SOCK_SEQPACKET)
        return 2;
    if (send(CONTROL, "R", 1, MSG_NOSIGNAL) != 1)
        return 1;

    for (;;) {
        int client = receive_client();
        if (client < 0)
            break;
        serve_client(client, argv[1]);
        close(client);
        if (send(CONTROL, "D", 1, MSG_NOSIGNAL) != 1)
            break;
    }
    return 0;
}
