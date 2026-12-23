// SPDX-License-Identifier: LGPL-2.1-only
// A deterministic late consumer in the dedicated ARM virt experiment.
#define DELAY_CASE
#define main automatic_main
#include "automatic.c"
#undef main
int main(int argc, char **argv)
{
    if(argc!=2)return 51;
    target=atoi(argv[1]);
    char path[64];
    snprintf(path,sizeof path,"/proc/%d/comm",target);
    if (target<=1 || strcmp(readval(path), "dsme-server"))return 52;
    return automatic_main();
}
