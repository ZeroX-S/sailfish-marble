#include <stdio.h>
#include <string.h>
#include <sys/mount.h>

int main(int argc, char **argv)
{
    if (argc == 2 && strcmp(argv[1], "private") == 0) {
        if (mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL) == 0)
            return 0;
        perror("make mount namespace private");
        return 1;
    }

    if (argc != 4 || (strcmp(argv[1], "ro") != 0 && strcmp(argv[1], "recursive-ro") != 0))
        return 2;
    unsigned long flags = MS_BIND;
    if (strcmp(argv[1], "recursive-ro") == 0)
        flags |= MS_REC;
    if (mount(argv[2], argv[3], NULL, flags, NULL) != 0 ||
        mount(NULL, argv[3], NULL, MS_BIND | MS_REMOUNT | MS_RDONLY, NULL) != 0) {
        perror(argv[2]);
        return 1;
    }
    return 0;
}
