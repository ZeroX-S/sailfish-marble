/* QEMU-only ABI fixture. The test guest generates a fresh signing key per boot. */
#include <fcntl.h>
#include <stdint.h>
#include <unistd.h>
#define TEST_TYPE 1u
#define TEST_TIME UINT64_C(0x0102030405060708)
#define TEST_SID UINT64_C(0x1020304050607080)
#define TEST_AUTH UINT64_C(0x2030405060708090)
#define TEST_MARKER "/data/vendor/gf_data/gkfix-result"
#define TEST_MODE "/data/vendor/gf_data/gkfix-mode"
static int fixture_key(unsigned char key[32])
{
    int fd = open("/data/vendor/gf_data/qemu-only-key", O_RDONLY);
    if (fd < 0) return 0;
    ssize_t n = read(fd, key, 32);
    close(fd);
    return n == 32;
}
