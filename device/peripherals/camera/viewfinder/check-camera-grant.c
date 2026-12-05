#define _GNU_SOURCE
#include <gio/gio.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <unistd.h>

static const char camera[] = "/usr/bin/jolla-camera";
static const char lockscreen[] = "/usr/bin/jolla-camera-lockscreen";
static const char booster[] = "/usr/libexec/mapplauncherd/booster-silica-media";
static const char firejail[] = "/usr/bin/firejail";
static const char profiles[] = "--profile=/etc/sailjail/permissions/";

static int decision(const struct ucred *peer, const char *result, const char *launch)
{
    fprintf(stderr, "marble_camera_grant=%s|uid=%u|pid=%ld|launch=%s\n", result,
        (unsigned)peer->uid, (long)peer->pid, launch);
    return strcmp(result, "Camera") != 0;
}

static int process(pid_t pid)
{
    char path[64];
    snprintf(path, sizeof(path), "/proc/%ld", (long)pid);
    return open(path, O_PATH | O_DIRECTORY | O_CLOEXEC);
}

static bool same_inode(const struct stat *a, const struct stat *b)
{
    return a->st_dev == b->st_dev && a->st_ino == b->st_ino;
}

static bool installed_binary(int actual, const char *path, struct stat *identity)
{
    int expected = open(path, O_RDONLY | O_CLOEXEC);
    if (expected < 0) return false;
    struct stat reference;
    bool same = false;
    if (fstat(actual, identity) || fstat(expected, &reference) || !S_ISREG(identity->st_mode) ||
        identity->st_size != reference.st_size || reference.st_uid || (reference.st_mode & 0022)) goto done;
    if (!same_inode(identity, &reference)) {
        /* Firejail private-bin can copy the installed file. */
        unsigned char pkg[4096], peer[4096];
        for (off_t offset = 0; offset < reference.st_size;) {
            ssize_t n = pread(expected, pkg, sizeof(pkg), offset);
            if (n <= 0 || pread(actual, peer, (size_t)n, offset) != n || memcmp(pkg, peer, (size_t)n))
                goto done;
            offset += n;
        }
    }
    same = true;
done:
    close(expected);
    return same;
}

static bool executable(int proc, const char *path)
{
    int fd = openat(proc, "exe", O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    struct stat identity;
    bool matches = installed_binary(fd, path, &identity);
    close(fd);
    return matches;
}

static FILE *proc_file(int proc, const char *name)
{
    int fd = openat(proc, name, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return NULL;
    FILE *file = fdopen(fd, "r");
    if (!file) close(fd);
    return file;
}

static pid_t sandbox_parent(int proc, uid_t uid)
{
    FILE *file = proc_file(proc, "status");
    if (!file) return -1;
    char line[256];
    int parent = -1, nnp = 0, seccomp = 0;
    unsigned real = 0, effective = 0;
    while (fgets(line, sizeof(line), file)) {
        if (sscanf(line, "PPid: %d", &parent) == 1 ||
            sscanf(line, "NoNewPrivs: %d", &nnp) == 1 ||
            sscanf(line, "Seccomp: %d", &seccomp) == 1) continue;
        if (strncmp(line, "Uid:", 4) == 0) {
            if (sscanf(line + 4, "%u %u", &real, &effective) != 2) break;
        }
    }
    fclose(file);
    return real == uid && effective == uid && nnp == 1 && seccomp == 2 ? parent : -1;
}

static bool command_line(int proc, char *buf, size_t size)
{
    FILE *file = proc_file(proc, "cmdline");
    if (!file) return false;
    size_t n = fread(buf, 1, size, file);
    fclose(file);
    return n > 0 && n < size && buf[0] != '\0' && buf[n - 1] == '\0';
}

static bool mapped_camera(int proc, const char *path)
{
    char inside[128];
    snprintf(inside, sizeof(inside), "root%s", path);
    int fd = openat(proc, inside, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    struct stat identity;
    bool installed = installed_binary(fd, path, &identity);
    close(fd);
    if (!installed) return false;

    FILE *file = proc_file(proc, "maps");
    if (!file) return false;
    char line[4096], mode[5];
    unsigned major_id, minor_id;
    unsigned long long inode;
    bool mapped = false;
    while (fgets(line, sizeof(line), file)) {
        if (sscanf(line, "%*s %4s %*s %x:%x %llu", mode, &major_id, &minor_id, &inode) == 4 &&
            mode[2] == 'x' && makedev(major_id, minor_id) == identity.st_dev && inode == identity.st_ino) {
            mapped = true;
            break;
        }
    }
    fclose(file);
    return mapped;
}

static bool jail_command(int proc, const char *application, bool *camera_profile)
{
    char args[8192] = {0};
    if (!command_line(proc, args, sizeof(args)) || strcmp(args, firejail)) return false;
    const bool locked = strcmp(application, "--application=jolla-camera-lockscreen") == 0;
    bool org = false, name = false, app_profile = false, bin = false, base = false;
    const char *arg = args + sizeof(firejail);
    for (; *arg && strcmp(arg, "--"); arg += strlen(arg) + 1) {
        if (!strcmp(arg, "--template=OrganizationName:com.jolla")) org = true;
        else if (!strcmp(arg, "--template=ApplicationName:camera")) name = true;
        else if (!strcmp(arg, "--private-bin=jolla-camera") ||
                 (locked && !strcmp(arg, "--private-bin=jolla-camera-lockscreen"))) bin = true;
        else if (!strcmp(arg, "--profile=/etc/sailjail/permissions/jolla-camera.profile") ||
                 (locked && !strcmp(arg, "--profile=/etc/sailjail/permissions/jolla-camera-lockscreen.profile")))
            app_profile = true;
        else if (g_str_has_prefix(arg, profiles)) {
            const char *profile = arg + sizeof(profiles) - 1;
            if (!strcmp(profile, "Camera.permission")) *camera_profile = true;
            if (!strcmp(profile, "Base.permission")) base = true;
            if (strchr(profile, '/') || (!g_str_has_suffix(profile, ".permission") &&
                strcmp(profile, "booster-silica-media.profile"))) return false;
        } else if (strcmp(arg, "--quiet") && strcmp(arg, "--debug") &&
                   !g_str_has_prefix(arg, "--mkdir=") && !g_str_has_prefix(arg, "--whitelist=") &&
                   !g_str_has_prefix(arg, "--dbus-user.own=")) return false;
    }
    if (!org || !name || !bin || !app_profile || !base || strcmp(arg, "--")) return false;
    arg += sizeof("--");
    return !strcmp(arg, booster) && !strcmp(arg + sizeof(booster), application);
}

/* SO_PEERCRED establishes the socket peer. For a no-exec launch, corroborate the
 * argv with the installed booster, its Firejail ancestry and the mapped app. */
static const char *boosted_application(int proc, uid_t uid, bool *camera_profile)
{
    if (!executable(proc, booster)) return NULL;
    pid_t parent = sandbox_parent(proc, uid);
    if (parent <= 0) return NULL;
    int launcher = process(parent);
    if (launcher < 0) return NULL;
    int jail = -1;
    const char *id = NULL;
    char argv[4096] = {0}, launcher_argv[4096] = {0};

    pid_t grandparent = sandbox_parent(launcher, uid);
    if (grandparent <= 0 || !executable(launcher, booster) ||
        !command_line(launcher, launcher_argv, sizeof(launcher_argv)) ||
        strcmp(launcher_argv, booster)) goto done;
    const char *application = launcher_argv + sizeof(booster);
    bool locked = !strcmp(application, "--application=jolla-camera-lockscreen");
    if (!locked && strcmp(application, "--application=jolla-camera")) goto done;
    jail = process(grandparent);
    struct stat sandbox_ns, launcher_ns, host_ns;
    if (jail < 0 || !executable(jail, firejail) ||
        fstatat(proc, "ns/mnt", &sandbox_ns, 0) || fstatat(launcher, "ns/mnt", &launcher_ns, 0) ||
        stat("/proc/self/ns/mnt", &host_ns) || !same_inode(&sandbox_ns, &launcher_ns) ||
        same_inode(&sandbox_ns, &host_ns) || !jail_command(jail, application, camera_profile) ||
        !command_line(proc, argv, sizeof(argv))) goto done;

    if ((!strcmp(argv, camera) || (locked && !strcmp(argv, lockscreen))) &&
        (mapped_camera(proc, camera) || (locked && mapped_camera(proc, lockscreen))))
        id = locked ? lockscreen : camera;
done:
    if (jail >= 0) close(jail);
    close(launcher);
    return id;
}

static bool has_camera_grant(GDBusConnection *bus, uid_t uid, const char *app)
{
    const char *name = "org.sailfishos.sailjaild1";
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_sync(bus, name, "/org/sailfishos/sailjaild1",
        name, "GetGrantedPermissions", g_variant_new("(us)", (guint32)uid, app),
        G_VARIANT_TYPE("(as)"), G_DBUS_CALL_FLAGS_NONE, 3000, NULL, &error);
    if (!reply) {
        fprintf(stderr, "Camera permission lookup failed for %s: %s\n", app, error->message);
        g_clear_error(&error);
        return false;
    }
    GVariantIter *permissions;
    const char *perm;
    bool granted = false;
    g_variant_get(reply, "(as)", &permissions);
    while (g_variant_iter_loop(permissions, "&s", &perm)) {
        if (!strcmp(perm, "Camera")) granted = true;
    }
    g_variant_iter_free(permissions);
    g_variant_unref(reply);
    return granted;
}

int main(void)
{
    struct ucred peer;
    socklen_t len = sizeof(peer);
    if (getsockopt(STDIN_FILENO, SOL_SOCKET, SO_PEERCRED, &peer, &len) ||
        len != sizeof(peer) || peer.pid <= 0) return 1;
    if (peer.uid == 0) return decision(&peer, "denied-root", "unknown");

    int proc = process(peer.pid);
    if (proc < 0) return decision(&peer, "denied-executable", "unknown");
    bool direct = executable(proc, camera);
    bool camera_profile = false;
    const char *app = direct ? camera : boosted_application(proc, peer.uid, &camera_profile);
    close(proc);
    if (!app) return decision(&peer, "denied-executable", "unknown");
    const char *launch = direct ? "direct" : app == lockscreen ? "boosted-lockscreen" : "boosted";

    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, NULL);
    if (!bus) return decision(&peer, "denied-lookup", launch);
    bool granted = has_camera_grant(bus, peer.uid, "jolla-camera") &&
        (app != lockscreen || has_camera_grant(bus, peer.uid, "jolla-camera-lockscreen"));
    g_object_unref(bus);
    if (!granted) return decision(&peer, "denied-permission", launch);
    if (!direct && !camera_profile) return decision(&peer, "denied-sandbox", launch);
    return decision(&peer, "Camera", launch);
}
