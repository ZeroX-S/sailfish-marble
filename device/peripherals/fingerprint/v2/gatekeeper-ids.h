/* Private HIDL user handles. Android framework user numbers are non-negative
 * signed integers. Allocate in the upper uint32_t half, and persist the mapping
 * before the first request can change secure-world state. */
#include <fcntl.h>
#include <sys/file.h>
#include <sys/random.h>
#include <sys/stat.h>

static int iddir = -1;

static gboolean open_ids(void)
{
    const char *path = "/var/lib/marble-fingerprint/gatekeeper-ids";
    struct stat st;
    if (mkdir(path, 0700) && errno != EEXIST) return FALSE;
    iddir = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    return iddir >= 0 && !fstat(iddir, &st) && !st.st_uid && !(st.st_mode & 077) &&
        !flock(iddir, LOCK_EX | LOCK_NB);
}

/* Return 0 for an absent user, 1 for a mapped user, -1 on persistent I/O error. */
static int private_uid(guint32 user, gboolean create, guint32 *result)
{
    char name[32];
    snprintf(name, sizeof(name), "user-%u", user);
    int fd = openat(iddir, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd >= 0) {
        struct stat st;
        gboolean ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && !st.st_uid &&
            st.st_size == sizeof(*result) && read(fd, result, sizeof(*result)) == sizeof(*result) &&
            (*result & 0x80000000u);
        close(fd);
        return ok ? 1 : -1;
    }
    if (errno != ENOENT) return -1;
    if (!create) return 0;
    for (int attempt = 0; attempt < 32; attempt++) {
        if (getrandom(result, sizeof(*result), 0) != sizeof(*result)) return -1;
        *result |= 0x80000000u;
        if (*result == G_MAXUINT32) continue;
        char reservation[32];
        snprintf(reservation, sizeof(reservation), "id-%08x", *result);
        fd = openat(iddir, reservation, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
        if (fd < 0) { if (errno == EEXIST) continue; return -1; }
        gboolean ok = write(fd, result, sizeof(*result)) == sizeof(*result) && !fsync(fd);
        if (close(fd)) ok = FALSE;
        if (!ok || linkat(iddir, reservation, iddir, name, 0) || fsync(iddir)) return -1;
        return 1;
    }
    return -1;
}
