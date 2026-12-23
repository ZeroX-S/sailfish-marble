// SPDX-License-Identifier: MIT
// A local, unprivileged, eager-binding check. No EGL display or display layers.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/resource.h>

static const char *const gralloc[] = {
    "hybris_gralloc_unlock", "hybris_gralloc_release", "hybris_gralloc_allocate",
    "hybris_gralloc_lock", "hybris_gralloc_import_buffer", NULL
};
static int open_group(const char *parent)
{
    void *h = dlopen(parent, RTLD_NOW | RTLD_LOCAL);
    if (!h) {
        printf("load|%s|error|%s\n", parent, dlerror());
        return 1;
    }
    printf("load|%s|ok\n", parent);
    if (strstr(parent,"/libhybris-platformcommon.so.") || strstr(parent, "eglplatform_hwcomposer") || strstr(parent,"eglplatform_wayland") ||
        strstr(parent,"/platforms/libhwcomposer") || strstr(parent,"/libgralloc.so")) {
        for (int i=0; gralloc[i]; ++i) {
            Dl_info info = {0};
            void *fn = dlsym(h,gralloc[i]);
            if (!fn || !dladdr(fn, &info) || !info.dli_fname ||
                !strstr(info.dli_fname,"/libgralloc.so.")) {
                printf("provider|%s|%s|unresolved\n",parent,gralloc[i]);
                return 2;
            }
            printf("provider|%s|%s|%s\n",parent,gralloc[i],info.dli_fname);
        }
    }
    return 0;
}
int main(int argc, char **argv)
{
    struct rlimit lim={0,0};
    if (getuid()==0 || setrlimit(RLIMIT_CORE,&lim) || argc!=2 ||
        strncmp(argv[1],"/usr/lib64/",11) || strstr(argv[1],".."))
        return 3;
    return open_group(argv[1]);
}
