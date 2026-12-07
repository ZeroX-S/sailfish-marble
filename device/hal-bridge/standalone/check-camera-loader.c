#include <dlfcn.h>
#include <stdio.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    if (argc != 2 && argc != 3)
        return 2;

    void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        dprintf(STDERR_FILENO, "%s: %s\n", argv[1], dlerror());
        return 1;
    }
    if (argc == 3 && !dlsym(handle, argv[2])) {
        dprintf(STDERR_FILENO, "%s: %s\n", argv[2], dlerror());
        return 1;
    }

    dprintf(STDOUT_FILENO, "bionic_camera_loaded=%s%s%s\n",
            argv[1], argc == 3 ? "|symbol=" : "", argc == 3 ? argv[2] : "");
    _exit(0);
}
