#include <hardware/fingerprint.h>
#include <errno.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <endian.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include "test-wire.h"

/* BoringSSL ABI provided by the original slot-B libcrypto.so. */
typedef struct evp_md_st EVP_MD;
extern const EVP_MD *EVP_sha256(void);
extern unsigned char *HMAC(const EVP_MD *, const void *, size_t,
    const unsigned char *, size_t, unsigned char *, unsigned int *);
extern int __system_property_get(const char *, char *);

static int mac(const hw_auth_token_t *hat, unsigned char out[32])
{
    unsigned char key[32];
    unsigned int n = 0;
    if (!fixture_key(key)) return 0;
    return HMAC(EVP_sha256(), key, sizeof(key), (const unsigned char *)hat, 37, out, &n) && n == 32;
}
static uint64_t pending_challenge;
static uint32_t enrolled_gid;
static int enrolled;
static void mark(const char *path)
{
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd >= 0) close(fd);
}
struct event { fingerprint_notify_t notify; fingerprint_msg_t msg; };
static void *deliver(void *data)
{
    struct event *e = data;
    usleep(80000);
    e->notify(&e->msg);
    free(e);
    return NULL;
}
/* A physical capture finishes after the HAL call has returned. */
static int capture(fingerprint_device_t *dev, const fingerprint_msg_t *msg)
{
    struct event *e = malloc(sizeof(*e));
    if (!e) return -ENOMEM;
    *e = (struct event){ dev->notify, *msg };
    pthread_t thread;
    if (pthread_create(&thread, NULL, deliver, e)) { free(e); return -EIO; }
    pthread_detach(thread);
    return 0;
}
static int select_group(fingerprint_device_t *d, uint32_t id, const char *path)
{
    (void)d;
    (void)id; return path ? 0 : -EINVAL;
}
static int set_notify(fingerprint_device_t *d, fingerprint_notify_t cb)
{
    d->notify = cb;
    return cb ? 0 : -EINVAL;
}
static int close_device(hw_device_t *d) { (void)d; return 0; }
static uint64_t challenge(fingerprint_device_t *d)
{
    (void)d;
    int fd = open("/dev/urandom", O_RDONLY);
    if (fd < 0) return 0;
    if (read(fd, &pending_challenge, sizeof(pending_challenge)) != sizeof(pending_challenge))
        pending_challenge = 0;
    close(fd);
    mark("/data/vendor/gf_data/qemu-pre");
    return pending_challenge;
}
static uint64_t auth_id(fingerprint_device_t *d) { (void)d; return TEST_AUTH; }
static int done(fingerprint_device_t *d) { (void)d; return 0; }
static int post(fingerprint_device_t *d)
{
    (void)d;
    pending_challenge = 0;
    mark("/data/vendor/gf_data/qemu-post");
    return 0;
}
static int authenticate(fingerprint_device_t *d, uint64_t challenge_id, uint32_t gid)
{
    if (!enrolled || gid != enrolled_gid) return -EINVAL;
    fingerprint_msg_t msg = {.type = FINGERPRINT_AUTHENTICATED};
    msg.data.authenticated.finger.gid = gid;
    msg.data.authenticated.finger.fid = 17;
    hw_auth_token_t *hat = &msg.data.authenticated.hat;
    hat->challenge = challenge_id;
    hat->user_id = TEST_SID;
    hat->authenticator_id = TEST_AUTH;
    hat->authenticator_type = htobe32(2);
    hat->timestamp = htobe64(TEST_TIME);
    if (!mac(hat, hat->hmac)) return -EIO;
    mark("/data/vendor/gf_data/qemu-auth");
    return capture(d, &msg);
}
static int enumerate(fingerprint_device_t *d) {
    fingerprint_msg_t msg = {.type = FINGERPRINT_TEMPLATE_ENUMERATING};
    if (enrolled) {
        msg.data.enumerated.finger.fid = 17;
        msg.data.enumerated.finger.gid = enrolled_gid;
    }
    d->notify(&msg);
    return 0;
}
static int check_enroll(fingerprint_device_t *dev, const hw_auth_token_t *hat, uint32_t gid, uint32_t timeout)
{
    (void)timeout;
    int fd = open(TEST_MARKER, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd < 0) return -EIO;
    unsigned char digest[32];
    int valid = hat && hat->version == 0 && pending_challenge && hat->challenge == pending_challenge &&
        hat->user_id == TEST_SID && hat->authenticator_id == TEST_AUTH &&
        hat->authenticator_type == htobe32(TEST_TYPE) && hat->timestamp == htobe64(TEST_TIME) &&
        mac(hat, digest) && !memcmp(hat->hmac, digest, sizeof(digest));
    const char result = valid ? '1' : '0';
    if (write(fd, &result, 1) != 1) valid = 0;
    close(fd);
    fingerprint_msg_t msg = {0};
    if (!valid) return -EINVAL; /* Xiaomi's session converts this to onError. */
    enrolled_gid = gid;
    enrolled = 1;
    msg.type = FINGERPRINT_TEMPLATE_ENROLLING;
    msg.data.enroll.finger.gid = gid;
    msg.data.enroll.finger.fid = 17;
    return capture(dev, &msg);
}
static fingerprint_device_t device = {
    .authenticate = authenticate, .get_authenticator_id = auth_id, .pre_enroll = challenge, .enumerate = enumerate,
    .enroll = check_enroll, .post_enroll = post, .cancel = done,
    .common = {.tag = HARDWARE_DEVICE_TAG, .version = 0x201, .close = close_device},
    .set_notify = set_notify, .set_active_group = select_group
};
static int open_device(const hw_module_t *module, const char *id, hw_device_t **out)
{
    (void)id;
    char value[92]; /* Bionic PROP_VALUE_MAX. */
    if (!__system_property_get("ro.build.version.release", value) || strcmp(value, "15") ||
        !__system_property_get("ro.build.version.security_patch", value) || strcmp(value, "2025-09-01") ||
        !__system_property_get("ro.vendor.build.security_patch", value) || strcmp(value, "2025-08-01")) return -ENODEV;
    const char *paths[] = {"/data/misc/qsee", "/persist/data", "/data/vendor/tzstorage",
                           "/data/vendor/time", "/mnt/vendor/persist/data/sfs",
                           "/mnt/vendor/persist/data/tz", "/mnt/vendor/persist/time",
                           "/data/vendor/qtee"};
    for (size_t i = 0; i < sizeof(paths) / sizeof(paths[0]); i++) {
        struct stat st;
        if (stat(paths[i], &st) || !S_ISDIR(st.st_mode) || st.st_uid != 1000 || st.st_gid != 1000 ||
            access(paths[i], R_OK | W_OK | X_OK) || (i >= 4 && (st.st_mode & 0777) != 0700))
            return -EACCES;
    }
    mark("/data/vendor/gf_data/qemu-private-layout");
    device.common.module = (hw_module_t *)module;
    *out = &device.common;
    return 0;
}
static hw_module_methods_t methods = {.open = open_device};
fingerprint_module_t HAL_MODULE_INFO_SYM = {.common = {
    .tag = HARDWARE_MODULE_TAG, .module_api_version = 0x201,
    .id = FINGERPRINT_HARDWARE_MODULE_ID, .name = "QEMU session lifecycle fixture",
    .author = "Marble fingerprint test", .methods = &methods
}};
