#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/xattr.h>

int main(int argc, char **argv)
{
    if (argc != 2)
        return 2;
    FILE *list = fopen(argv[1], "r");
    if (!list) {
        perror(argv[1]);
        return 2;
    }

    char *line = NULL;
    size_t capacity = 0, checks = 0;
    while (getline(&line, &capacity, list) >= 0) {
        char *name = strchr(line, '\t');
        if (!name)
            return 2;
        *name++ = '\0';
        char *expect = strchr(name, '\t');
        if (!expect)
            return 2;
        *expect++ = '\0';
        expect[strcspn(expect, "\n")] = '\0';

        unsigned char value[65536];
        ssize_t size = lgetxattr(line, name, value, sizeof value);
        if (size < 0) {
            fprintf(stderr, "%s %s: ", line, name);
            perror("lgetxattr");
            return 1;
        }
        if (strlen(expect) != (size_t)size * 2) {
            fprintf(stderr, "%s %s: length %zd, expected %zu\n", line, name, size, strlen(expect) / 2);
            return 1;
        }
        const char digits[] = "0123456789abcdef";
        for (ssize_t i = 0; i < size; i++) {
            if (expect[i * 2] != digits[value[i] >> 4] || expect[i * 2 + 1] != digits[value[i] & 15]) {
                fprintf(stderr, "%s %s: mismatch at byte %zd\n", line, name, i);
                return 1;
            }
        }
        checks++;
    }
    int error = ferror(list);
    fclose(list);
    free(line);
    if (error || checks == 0)
        return 1;
    printf("xattrs_verified=%zu\n", checks);
    return 0;
}
