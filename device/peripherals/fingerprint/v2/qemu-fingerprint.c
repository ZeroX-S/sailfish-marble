/* Transport fixture for QEMU only. Exposes open, set_notify, select-group and close.
 * No authentication, enrollment, or template operations are implemented. */
#include <hardware/fingerprint.h>
#include <errno.h>
#include <string.h>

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
static uint64_t challenge(fingerprint_device_t *d) { (void)d; return 42; }
static int done(fingerprint_device_t *d) { (void)d; return 0; }
static int enumerate(fingerprint_device_t *d) {
    fingerprint_msg_t msg = {.type = FINGERPRINT_TEMPLATE_ENUMERATING};
    d->notify(&msg);
    return 0;
}
static int reject_enroll(fingerprint_device_t *dev, const hw_auth_token_t *hat, uint32_t gid, uint32_t timeout) {
    (void)hat; (void)gid; (void)timeout;
    fingerprint_msg_t msg = {.type=FINGERPRINT_ERROR, .data.error=FINGERPRINT_ERROR_UNABLE_TO_PROCESS};
    dev->notify(&msg);
    return -EINVAL;
}
static fingerprint_device_t device = {
    .get_authenticator_id = challenge, .pre_enroll = challenge, .enumerate = enumerate,
    .enroll = reject_enroll, .post_enroll = done, .cancel = done,
    .common = {.tag = HARDWARE_DEVICE_TAG, .version = 0x201, .close = close_device},
    .set_notify = set_notify, .set_active_group = select_group
};
static int open_device(const hw_module_t *module, const char *id, hw_device_t **out)
{
    (void)id;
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
