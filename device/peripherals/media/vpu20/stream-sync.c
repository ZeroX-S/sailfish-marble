// SPDX-License-Identifier: GPL-2.0-only
/* Copy a Linux trace stream with data-synchronous writes. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    char records[64 * 1024];
    int input, output;

    if (argc != 3) {
        fprintf(stderr, "usage: %s STREAM LOG\n", argv[0]);
        return 2;
    }

    input = open(argv[1], O_RDONLY | O_CLOEXEC);
    if (input < 0) {
        perror(argv[1]);
        return 1;
    }

    output = open(argv[2], O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC |
                             O_DSYNC, 0600);
    if (output < 0) {
        perror(argv[2]);
        return 1;
    }

    for (;;) {
        ssize_t length = read(input, records, sizeof(records));
        if (length == 0)
            break;
        if (length < 0) {
            if (errno == EINTR)
                continue;
            perror(argv[1]);
            return 1;
        }

        ssize_t offset = 0;
        while (offset < length) {
            ssize_t written = write(output, records + offset, length - offset);
            if (written < 0 && errno == EINTR)
                continue;
            if (written <= 0) {
                if (written == 0)
                    errno = EIO;
                perror(argv[2]);
                return 1;
            }
            offset += written;
        }
    }

    if (close(output) < 0) {
        perror(argv[2]);
        return 1;
    }
    return 0;
}
