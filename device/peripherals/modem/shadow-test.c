// Exercise the archived RMTFS storage implementation on synthetic regular files.
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include "rmtfs.h"

int main(void)
{
    const char *files[] = {"modem_fs1", "modem_fs2", "modem_fsg", "modem_fsc"};
    unsigned char initial[512] = {0x35}, changed[512] = {0xd1}, data[512];
    assert(storage_init(".", true, false) == 0);
    for (size_t i = 0; i < 4; i++) {
        char path[64];
        snprintf(path, sizeof(path), "/boot/%s", files[i]);
        FILE *file = fopen(files[i], "wb");
        assert(file && fwrite(initial, 1, 512, file) == 512 && !fclose(file));
        struct rmtfd *fd = storage_open(0, path, "");
        assert(fd && storage_pread(fd, data, 512, 0) == 512 && !memcmp(data, initial, 512));
        assert(storage_pwrite(fd, changed, 512, 0) == 512 && !storage_sync(fd));
        assert(storage_pread(fd, data, 512, 0) == 512 && !memcmp(data, changed, 512));
        storage_close(fd);
        file = fopen(files[i], "rb");
        assert(file && fread(data, 1, 512, file) == 512 && !fclose(file) && !memcmp(data, initial, 512));
        fd = storage_open(0, path, "");
        assert(fd && storage_pread(fd, data, 512, 0) == 512 && !memcmp(data, initial, 512));
        storage_close(fd);
    }
    assert(!storage_open(0, "/dev/sdf7", ""));
    storage_exit();
    puts("4/4 copies: RAM writes readable, backing bytes unchanged after sync and close, reopen resets. persist rejected.");
    return 0;
}
