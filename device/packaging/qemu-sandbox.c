/* Run through Sailjail as the regular Sailfish user. */
#include <stdio.h>
#include <unistd.h>

int main(void)
{
    FILE *status = fopen("/proc/self/status", "r");
    char line[256];
    int seccomp = -1;
    int no_new_privs = -1;

    if (!status)
        return 1;
    while (fgets(line, sizeof(line), status)) {
        if (sscanf(line, "Seccomp: %d", &seccomp) == 1)
            continue;
        (void)sscanf(line, "NoNewPrivs: %d", &no_new_privs);
    }
    fclose(status);
    printf("marble_sailjail=uid=%lu|seccomp=%d|no_new_privs=%d\n",
           (unsigned long)getuid(), seccomp, no_new_privs);
    return getuid() != 100000 || seccomp != 2 || no_new_privs != 1;
}
