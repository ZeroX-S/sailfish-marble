#include <stdint.h>
#include <stdio.h>

#include "PalApi.h"

int main(void)
{
    int32_t status = pal_init();

    if (status != 0) {
        fprintf(stderr, "marble_audioreach_pal=failed|stage=init|status=%d\n", status);
        return 1;
    }
    pal_deinit();
    puts("marble_audioreach_pal=ready|mode=device-init");
    return 0;
}
