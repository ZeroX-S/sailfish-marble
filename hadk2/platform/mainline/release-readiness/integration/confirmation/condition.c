/* Probe the exact v238 path-condition ABI, with two literal rules only.
 * No manager, socket, slot utility, filesystem mutation or command dispatch.
 */
#include <stdbool.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

typedef struct Condition Condition;
typedef int (*lookup_fn)(const char *);
typedef Condition *(*new_fn)(int, const char *, bool, bool);
typedef int (*test_fn)(Condition *);
typedef void (*free_fn)(Condition *);

int main(void) {
    const char *positive = "[Unit]\nConditionPathExists=/\n";
    const char *negative = "[Unit]\nConditionPathExists=!/\n";
    char rule[96];
    size_t n = fread(rule, 1, sizeof rule, stdin);
    if (!feof(stdin) || ferror(stdin) || n == sizeof rule)
        return 10;
    bool negate = (n == strlen(negative) && !memcmp(rule, negative, n));
    if (!negate && (n != strlen(positive) || memcmp(rule, positive, n)))
        return 11;

    void *lib = dlopen("/usr/lib/systemd/libsystemd-shared-238.so", RTLD_NOW | RTLD_LOCAL);
    if (!lib) {
        fprintf(stderr, "%s\n", dlerror());
        return 12;
    }
    lookup_fn lookup = (lookup_fn)dlsym(lib, "condition_type_from_string");
    new_fn create = (new_fn)dlsym(lib, "condition_new");
    test_fn test = (test_fn)dlsym(lib, "condition_test");
    free_fn release = (free_fn)dlsym(lib, "condition_free");
    if (!lookup || !create || !test || !release)
        return 13;
    int type = lookup("ConditionPathExists");
    if (type < 0)
        return 14;
    Condition *c = create(type, "/", false, negate);
    if (!c)
        return 15;
    int result = test(c);
    release(c);
    dlclose(lib);
    if (result != (negate ? 0 : 1))
        return 16;
    printf("condition=ConditionPathExists|negate=%d|path=/|result=%d\n", negate, result);
    return 0;
}
