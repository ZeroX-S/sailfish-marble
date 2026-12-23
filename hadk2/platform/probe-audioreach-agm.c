#include <dlfcn.h>
#include <stdio.h>

int main(int argc, char **argv)
{
    if (argc != 2) {
        fprintf(stderr, "Usage: %s /path/to/libagm.so\n", argv[0]);
        return 2;
    }

    void *library = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!library) {
        fprintf(stderr, "Unable to load AGM: %s\n", dlerror());
        return 1;
    }

    const char *symbols[] = {
        "agm_init", "agm_deinit", "agm_get_aif_info_list", "agm_session_open",
        "agm_session_prepare", "agm_session_start", "agm_session_stop",
        "agm_session_read", "agm_session_write",
    };
    for (size_t i = 0; i < sizeof(symbols) / sizeof(symbols[0]); ++i) {
        if (!dlsym(library, symbols[i])) {
            fprintf(stderr, "AGM is missing %s\n", symbols[i]);
            dlclose(library);
            return 1;
        }
    }
    if (dlclose(library) != 0) {
        fprintf(stderr, "Unable to unload AGM: %s\n", dlerror());
        return 1;
    }
    printf("marble_agm_abi=ready|symbols=%zu\n", sizeof(symbols) / sizeof(symbols[0]));
    return 0;
}
