#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

static int fail(const char *step)
{
    perror(step);
    return 1;
}

int main(void)
{
    long page_size = sysconf(_SC_PAGESIZE);
    int fd = memfd_create("MessageQueue", MFD_CLOEXEC | MFD_ALLOW_SEALING);
    if (page_size <= 0 || fd < 0) {
        return fail("memfd_create");
    }
    if (ftruncate(fd, page_size) < 0) {
        return fail("ftruncate");
    }

    uint64_t *map = mmap(NULL, (size_t)page_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (map == MAP_FAILED) {
        return fail("writable shared mmap");
    }
    map[0] = 42;
    pid_t child = fork();
    if (child < 0) {
        return fail("fork");
    }
    if (!child) {
        munmap(map, (size_t)page_size);
        map = mmap(NULL, (size_t)page_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        if (map == MAP_FAILED || map[0] != 42) {
            _exit(1);
        }
        map[1] = 725;
        _exit(0);
    }

    int status;
    if (waitpid(child, &status, 0) != child || !WIFEXITED(status) || WEXITSTATUS(status) || map[1] != 725) {
        fputs("shared memfd read/write failed\n", stderr);
        return 1;
    }
    if (fcntl(fd, F_ADD_SEALS, F_SEAL_FUTURE_WRITE) < 0) {
        return fail("F_SEAL_FUTURE_WRITE");
    }
    void *writable = mmap(NULL, (size_t)page_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (writable != MAP_FAILED || errno != EPERM) {
        fputs("new writable mapping did not fail with EPERM after sealing\n", stderr);
        return 1;
    }
    munmap(map, (size_t)page_size);
    close(fd);
    puts("marble_mainline_memfd=ready|shared_mapping=verified|future_write_seal=verified");
    return 0;
}
