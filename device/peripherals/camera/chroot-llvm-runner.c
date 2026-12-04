#define _GNU_SOURCE
#include <errno.h>
#include <stdio.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    const char *root;
    const char *directory;
    const char *program;

    if (argc < 4) {
        fputs("usage: chroot-llvm-runner ROOT WORKING-DIRECTORY PROGRAM [ARG ...]\n", stderr);
        return 2;
    }
    root = argv[1];
    directory = argv[2];
    program = argv[3];

    if (chroot(root) < 0) {
        perror("chroot");
        return 126;
    }
    if (chdir(directory) < 0) {
        perror("chdir");
        return 126;
    }
    execv(program, argv + 3);
    perror(program);
    return errno == ENOENT ? 127 : 126;
}
