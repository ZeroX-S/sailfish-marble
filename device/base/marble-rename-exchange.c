#define _GNU_SOURCE
#include <fcntl.h>
#include <stdio.h>

int main(int argc, char **argv)
{
    if (argc != 3) {
        fprintf(stderr, "Usage: %s STAGED_DIRECTORY TARGET_DIRECTORY\n", argv[0]);
        return 2;
    }

    if (renameat2(AT_FDCWD, argv[1], AT_FDCWD, argv[2], RENAME_EXCHANGE) < 0) {
        perror("marble-rename-exchange");
        return 1;
    }
    return 0;
}
