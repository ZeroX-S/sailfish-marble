/* SPDX-License-Identifier: GPL-2.0-or-later */
#define _GNU_SOURCE
#include <archive.h>
#include <archive_entry.h>
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <linux/magic.h>
#include <openssl/evp.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/vfs.h>
#include <unistd.h>
#include "embedded.h"

static const char *workspace;
static int ui_fd = -1;

static void die(const char *message)
{
    fprintf(stderr, "Marble: %s\n", message);
    if (ui_fd >= 0)
        dprintf(ui_fd, "ui_print Error: %s\nui_print\n", message);
    exit(1);
}

static void full_write(int fd, const void *bytes, size_t size)
{
    const unsigned char *p = bytes;
    while (size) {
        ssize_t n = write(fd, p, size);
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            die("write failed");
        p += n;
        size -= (size_t)n;
    }
}

static void path_in_work(char *path, const char *name)
{
    if (snprintf(path, PATH_MAX, "%s/%s", workspace, name) >= PATH_MAX)
        die("workspace path too long");
}

static void boot_cleanup(void)
{
    static const char *const files[] = {
        "busybox", "tar", "mke2fs", "e2fsck", "efs-shadow", "install.manifest",
        "SHA256SUMS", "installer.sh", "zipread", NULL
    };
    if (workspace) {
        char path[PATH_MAX];
        for (const char *const *name = files; *name; ++name) {
            path_in_work(path, *name);
            unlink(path);
        }
        rmdir(workspace);
    }
}

static struct archive *zip_open(const char *filename)
{
    struct archive *a = archive_read_new();
    if (!a || archive_read_support_format_zip_seekable(a) != ARCHIVE_OK ||
        archive_read_open_filename(a, filename, 256 * 1024) != ARCHIVE_OK)
        die("cannot open the Recovery ZIP");
    return a;
}

static void zip_data(struct archive *a, int out, const char *expected, la_int64_t remaining)
{
    unsigned char block[256 * 1024], digest[EVP_MAX_MD_SIZE];
    EVP_MD_CTX *hash = NULL;
    if (expected) {
        hash = EVP_MD_CTX_new();
        if (!hash || !EVP_DigestInit_ex(hash, EVP_sha256(), NULL))
            die("cannot initialize SHA-256");
    }
    for (;;) {
        la_ssize_t n = archive_read_data(a, block, sizeof(block));
        if (n < 0)
            die("ZIP member failed integrity check");
        if (!n)
            break;
        if (n > remaining)
            die("ZIP member exceeds its declared length");
        remaining -= n;
        if (hash && !EVP_DigestUpdate(hash, block, n))
            die("cannot update SHA-256");
        if (out >= 0)
            full_write(out, block, n);
    }
    if (remaining)
        die("ZIP member is shorter than declared");
    if (hash) {
        unsigned int length;
        char hex[65];
        if (!EVP_DigestFinal_ex(hash, digest, &length) || length != 32)
            die("cannot finalize SHA-256");
        EVP_MD_CTX_free(hash);
        for (unsigned int i = 0; i < length; ++i)
            snprintf(hex + 2*i, 3, "%02x", digest[i]);
        if (strcmp(hex, expected))
            die("ZIP member SHA-256 mismatch");
    }
}

/* The package namespace uses only portable ASCII. No pathname is extracted. */
static bool valid_zip_name(const char *name)
{
    if (!name || !*name || strlen(name) > 180 || *name == '/' || strstr(name, ".."))
        return false;
    for (; *name; ++name)
        if (!isalnum((unsigned char)*name) && !strchr("-_./", *name))
            return false;
    return true;
}

static int zip_command(int argc, char **argv)
{
    bool list = argc == 3 && !strcmp(argv[1], "list");
    bool get = argc == 4 && !strcmp(argv[1], "get");
    bool verify = argc == 5 && !strcmp(argv[1], "verify");
    bool send = argc == 5 && !strcmp(argv[1], "send");
    if (!list && !get && !verify && !send)
        die("invalid ZIP command");
    struct archive *a = zip_open(argv[2]);
    struct archive_entry *entry;
    size_t count = 0;
    int status;
    bool found = false;
    while ((status = archive_read_next_header(a, &entry)) == ARCHIVE_OK) {
        const char *name = archive_entry_pathname(entry);
        la_int64_t size = archive_entry_size(entry);
        if (++count > 40 || !valid_zip_name(name) || size < 0 ||
            archive_entry_is_encrypted(entry) || archive_entry_filetype(entry) != AE_IFREG)
            die("unexpected ZIP entry");
        if (list) {
            if (printf("%s %lld\n", name, (long long)size) < 0)
                die("cannot write ZIP inventory");
        } else if (!strcmp(name, argv[3])) {
            if (found)
                die("duplicate ZIP member");
            found = true;
            zip_data(a, (get || send) ? STDOUT_FILENO : -1,
                     (verify || send) ? argv[4] : NULL, size);
        }
    }
    if (status != ARCHIVE_EOF || (!list && !found) ||
        archive_read_free(a) != ARCHIVE_OK || fflush(stdout) == EOF)
        die("ZIP command did not complete");
    return 0;
}

/* Absolute paths, parent components, and special nodes have no place in this archive. */
static bool safe_tar_path(const char *path)
{
    if (!path || !*path || *path == '/')
        return false;
    while (!strncmp(path, "./", 2))
        path += 2;
    if (!*path || !strcmp(path, "."))
        return true;
    const char *part = path;
    for (const char *p = path; ; ++p) {
        if (*p == '/' || !*p) {
            if ((p == part && *p) ||
                (p - part == 1 && *part == '.') ||
                (p - part == 2 && !memcmp(part, "..", 2)))
                return false;
            part = p + 1;
        }
        if (!*p)
            return true;
    }
}

static bool reserved_tar_path(const char *path)
{
    static const char *const reserved[] = {
        ".marble-userdata-incomplete",
        "var/lib/marble-efs-approved-backup",
    };
    while (!strncmp(path, "./", 2))
        path += 2;
    for (size_t i = 0; i < sizeof(reserved) / sizeof(reserved[0]); ++i) {
        size_t len = strlen(reserved[i]);
        if (!strncmp(path, reserved[i], len) && (!path[len] || path[len] == '/'))
            return true;
    }
    return false;
}

static int tar_check(void)
{
    struct archive *a = archive_read_new();
    if (!a || archive_read_support_filter_zstd(a) != ARCHIVE_OK ||
        archive_read_support_format_tar(a) != ARCHIVE_OK ||
        archive_read_open_fd(a, STDIN_FILENO, 256 * 1024) != ARCHIVE_OK)
        die("cannot open Zstandard tar");
    struct archive_entry *entry;
    int status;
    size_t entries = 0;
    while ((status = archive_read_next_header(a, &entry)) == ARCHIVE_OK) {
        const char *path = archive_entry_pathname(entry);
        const char *hardlink = archive_entry_hardlink(entry);
        mode_t type = archive_entry_filetype(entry);
        if (archive_filter_code(a, 0) != ARCHIVE_FILTER_ZSTD ||
            !safe_tar_path(path) || reserved_tar_path(path) ||
            (hardlink && (!safe_tar_path(hardlink) || reserved_tar_path(hardlink))) ||
            (!hardlink && type != AE_IFREG && type != AE_IFDIR && type != AE_IFLNK))
            die("unsafe or unsupported rootfs tar entry");
        ++entries;
        if (archive_read_data_skip(a) != ARCHIVE_OK) {
            die("could not read the full rootfs tar");
        }
    }
    if (!entries || status != ARCHIVE_EOF || archive_read_free(a) != ARCHIVE_OK)
        die("incomplete rootfs tar");
    /* Drain the ZIP producer through EOF, including valid tar padding. */
    char buffer[65536];
    ssize_t n;
    do {
        n = read(STDIN_FILENO, buffer, sizeof(buffer));
    } while (n > 0 || (n < 0 && errno == EINTR));
    if (n < 0)
        die("could not finish reading rootfs");
    return 0;
}

static int mountpoint_command(int argc, char **argv)
{
    if (argc != 3 || strcmp(argv[1], "-q"))
        return 2;
    struct statx st, parent;
    char up[PATH_MAX];
    if (snprintf(up, sizeof(up), "%s/..", argv[2]) >= (int)sizeof(up) ||
        statx(AT_FDCWD, argv[2], AT_SYMLINK_NOFOLLOW, STATX_MNT_ID, &st) ||
        statx(AT_FDCWD, up, 0, STATX_MNT_ID, &parent) ||
        !(st.stx_mask & parent.stx_mask & STATX_MNT_ID))
        return 2;
    return st.stx_mnt_id == parent.stx_mnt_id;
}

static int flock_command(int argc, char **argv)
{
    if (argc != 4 || strcmp(argv[1], "-x") || strcmp(argv[2], "-n") ||
        strcmp(argv[3], "9"))
        return 2;
    return flock(9, LOCK_EX | LOCK_NB) != 0;
}

static int pgrep_command(int argc, char **argv)
{
    if (argc != 3 || strcmp(argv[1], "-x") ||
        strcmp(argv[2], "rmtfs.*|rmt_storage.*|tftp.*|qcril.*"))
        return 2;
    DIR *proc = opendir("/proc");
    if (!proc)
        return 2;
    int rc = 1;
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(proc);
        if (!entry) {
            if (errno)
                rc = 2;
            break;
        }
        if (strspn(entry->d_name, "0123456789") != strlen(entry->d_name))
            continue;
        char path[sizeof(entry->d_name) + 20], name[64];
        snprintf(path, sizeof(path), "/proc/%s/comm", entry->d_name);
        FILE *comm = fopen(path, "re");
        if (!comm) {
            if (errno == ENOENT || errno == ESRCH)
                continue;
            rc = 2;
            break;
        }
        bool readable = fgets(name, sizeof(name), comm) != NULL;
        int saved_errno = errno;
        fclose(comm);
        if (!readable) {
            if (saved_errno == ENOENT || saved_errno == ESRCH)
                continue;
            rc = 2;
            break;
        }
        if (!strncmp(name, "rmtfs", 5) || !strncmp(name, "rmt_storage", 11) ||
            !strncmp(name, "tftp", 4) || !strncmp(name, "qcril", 5)) {
            rc = 0;
            break;
        }
    }
    closedir(proc);
    return rc;
}

static int recovery(int argc, char **argv)
{
    static const struct {
        const char *name;
        const char *sha256;
        unsigned int limit;
        mode_t mode;
    } boot_files[] = {
        {"busybox", BUSYBOX_SHA, 8 << 20, 0700},
        {"tar", TAR_SHA, 8 << 20, 0700},
        {"mke2fs", MKE2FS_SHA, 8 << 20, 0700},
        {"e2fsck", E2FSCK_SHA, 8 << 20, 0700},
        {"efs-shadow", NULL, 65536, 0600},
        {"install.manifest", NULL, 4096, 0600},
        {"SHA256SUMS", NULL, 8192, 0600}
    };
    char root[PATH_MAX], path[PATH_MAX];
    struct statfs fs;
    struct stat st;
    if ((argc != 4 && (argc != 5 || strcmp(argv[4], "retry"))) ||
        !*argv[1] || strspn(argv[1], "0123456789") != strlen(argv[1]) ||
        !*argv[2] || strspn(argv[2], "0123456789") != strlen(argv[2]) ||
        strlen(argv[2]) > 6)
        die("usage: update-binary API_VERSION OUTFD ZIP");
    ui_fd = atoi(argv[2]);
    if (ui_fd < 3 || fcntl(ui_fd, F_GETFD) < 0)
        die("invalid Recovery status descriptor");
    if (geteuid() || lstat("/tmp", &st) || !S_ISDIR(st.st_mode) || st.st_uid ||
        statfs("/tmp", &fs) || (fs.f_type != TMPFS_MAGIC && fs.f_type != RAMFS_MAGIC))
        die("Recovery requires a root-owned RAM-backed /tmp");
    if (snprintf(root, sizeof(root), "/tmp/marble-installer.%ld", (long)getpid()) >= (int)sizeof(root))
        die("cannot name private workspace");
    umask(077);
    if (mkdir(root, 0700))
        die("cannot create private workspace");
    workspace = root;
    atexit(boot_cleanup);

    struct archive *a = zip_open(argv[3]);
    struct archive_entry *entry;
    size_t count = 0, seen = 0;
    int status;
    while ((status = archive_read_next_header(a, &entry)) == ARCHIVE_OK) {
        const char *name = archive_entry_pathname(entry);
        if (++count > 40 || !valid_zip_name(name))
            die("unexpected ZIP name or entry count");
        for (size_t i = 0; i < sizeof(boot_files) / sizeof(boot_files[0]); ++i) {
            if (strcmp(name, boot_files[i].name))
                continue;
            la_int64_t size = archive_entry_size(entry);
            if (seen & (1U << i) || size <= 0 || size > boot_files[i].limit ||
                archive_entry_is_encrypted(entry) || archive_entry_filetype(entry) != AE_IFREG)
                die("invalid or repeated bootstrap member");
            path_in_work(path, name);
            int fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, boot_files[i].mode);
            if (fd < 0)
                die("cannot create bootstrap member");
            zip_data(a, fd, boot_files[i].sha256, size);
            if (close(fd))
                die("cannot close bootstrap member");
            seen |= 1U << i;
        }
    }
    if (status != ARCHIVE_EOF || seen != (1U << (sizeof(boot_files) / sizeof(boot_files[0]))) - 1 ||
        archive_read_free(a) != ARCHIVE_OK)
        die("incomplete installer bootstrap");
    path_in_work(path, "installer.sh");
    int fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (fd < 0)
        die("cannot create installer script");
    full_write(fd, installer_script, sizeof(installer_script));
    if (close(fd))
        die("cannot close installer script");
    path_in_work(path, "zipread");
    int original = open("/proc/self/exe", O_RDONLY | O_CLOEXEC);
    fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0700);
    if (fd < 0 || original < 0)
        die("cannot stage ZIP reader");
    char buffer[65536];
    ssize_t n;
    while ((n = read(original, buffer, sizeof(buffer))) > 0)
        full_write(fd, buffer, n);
    if (n < 0 || close(fd) || close(original))
        die("cannot copy ZIP reader");

    char busybox[PATH_MAX], script[PATH_MAX];
    path_in_work(busybox, "busybox");
    path_in_work(script, "installer.sh");
    char *const arguments[] = {busybox, "sh", script, root, argv[2], argv[3], NULL};
    char *const environment[] = {"PATH=/sbin:/system/bin:/bin", "LC_ALL=C", NULL};
    execve(busybox, arguments, environment);
    die("cannot start verified BusyBox");
    return 1;
}

int main(int argc, char **argv)
{
    const char *name = strrchr(argv[0], '/');
    name = name ? name + 1 : argv[0];
    if (!strcmp(name, "zipread") && argc == 2 && !strcmp(argv[1], "tarcheck"))
        return tar_check();
    if (!strcmp(name, "zipread"))
        return zip_command(argc, argv);
    if (!strcmp(name, "flock"))
        return flock_command(argc, argv);
    if (!strcmp(name, "mountpoint"))
        return mountpoint_command(argc, argv);
    if (!strcmp(name, "pgrep"))
        return pgrep_command(argc, argv);
    return recovery(argc, argv);
}
