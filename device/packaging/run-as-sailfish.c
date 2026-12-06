#define _DEFAULT_SOURCE
#include <errno.h>
#include <grp.h>
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/types.h>
#include <unistd.h>

int main(int argc, char *argv[])
{
    if (argc < 2) {
        fprintf(stderr, "Usage: %s PROGRAM [ARG ...]\n", argv[0]);
        return 2;
    }

    errno = 0;
    const struct passwd *pw = getpwnam("defaultuser");
    if (pw == NULL) {
        if (errno != 0)
            perror("getpwnam(defaultuser)");
        else
            fputs("defaultuser is missing\n", stderr);
        return 1;
    }

    const uid_t uid = pw->pw_uid;
    const gid_t gid = pw->pw_gid;
    if (uid != 100000 || gid != 100000) {
        fputs("Unexpected defaultuser UID or GID\n", stderr);
        return 1;
    }
    if (initgroups(pw->pw_name, pw->pw_gid) != 0) {
        perror("initgroups");
        return 1;
    }
    if (setgid(gid) != 0) {
        perror("setgid");
        return 1;
    }
    if (setuid(uid) != 0) {
        perror("setuid");
        return 1;
    }

    execvp(argv[1], &argv[1]);
    const int error = errno;
    perror(argv[1]);
    return error == ENOENT ? 127 : 126;
}
