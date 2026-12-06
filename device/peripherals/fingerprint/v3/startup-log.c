#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <stdarg.h>
#include <syslog.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

/* The journal stream inherited from run-hal can attribute children to the
 * launcher. Syslog supplies the sender credentials and a stable identifier. */
static const char *source = "logdw";
static int use_syslog;
static void emit(const char *fmt, ...)
{
    char message[192];
    va_list args;
    va_start(args, fmt);
    vsnprintf(message, sizeof(message), fmt, args);
    va_end(args);
    if (use_syslog) syslog(LOG_NOTICE, "%s %s", source, message);
    else fprintf(stderr, "%s %s\n", source, message);
}

static int integer(const char *s, const char **next, long *value)
{
    char *end;
    const char *digits = *s == '-' ? s + 1 : s;
    if (*digits < '0' || *digits > '9') return 0;
    errno = 0;
    *value = strtol(s, &end, 10);
    *next = end;
    return !errno && *value >= INT_MIN && *value <= INT_MAX;
}

static void numeric(const char *label, const char *s)
{
    long value, err;
    const char *end;
    if (!integer(s, &end, &value)) return;
    if (!*end || !strcmp(end, ".")) emit("%s=%ld", label, value);
    else if (!strncmp(end, ", errno = ", 10) &&
             integer(end + 10, &end, &err) && !*end)
        emit("%s=%ld errno=%ld", label, value, err);
}

static void vendor_code(const char *tag, const char *message)
{
    static const struct { const char *tag, *prefix, *label; } fields[] = {
        {"", "Gatekeeper DAC /dev/qseecom errno=", "gk_dac_qseecom_errno"},
        {"", "Gatekeeper DAC /dev/smcinvoke errno=", "gk_dac_smcinvoke_errno"},
        {"", "Gatekeeper DAC /dev/dma_heap/qcom,qseecom errno=", "gk_dac_heap_errno"},
        {"", "Gatekeeper DAC /dev/dma_heap/qcom,qseecom-ta errno=", "gk_dac_ta_heap_errno"},
        {"", "Gatekeeper DAC /dev/ion errno=", "gk_dac_ion_errno"},
        {"GatekeeperHalDevice", "ret: ", "gatekeeper_ret"},
        {"GatekeeperHalDevice", "resp->status: ", "gatekeeper_response_status"},
        {"GatekeeperSerialize", "Decode failed: ", "gatekeeper_decode"},
        {"KeymasterUtils", "rsp_header->status: ", "keymaster_response_status"},
        {"KeymasterUtils", "Loading keymaster app failed: ", "keymaster_load"},
        {"QSEECOMAPI", "Error::send command ioctl failed. ret = ", "qsee_send_cmd"},
        {"QSEECOMAPI", "Error::ioctl call query if app is loaded failed with ret = ", "qsee_query"},
        {"QSEECOMAPI", "Error::QSEECOM_IOCTL_SET_MEM_PARAM_REQ failed with ret = ", "qsee_set_mem"},
        {"QSEECOMAPI", "Error::Load image request failed ret = ", "qsee_load"},
        {"QSEECOMAPI", "Error::ION mem alloc failed with ret = ", "qsee_alloc"}
    };
    for (size_t i = 0; i < sizeof(fields) / sizeof(fields[0]); i++) {
        size_t len = strlen(fields[i].prefix);
        if ((!tag || !strcmp(tag, fields[i].tag)) && !strncmp(message, fields[i].prefix, len)) {
            numeric(fields[i].label, message + len);
            return;
        }
    }
}

static void fingerprint_log(const char *tag, const char *message)
{
    static const struct { const char *tag, *message, *label; } phases[] = {
        {"[GF_HAL][gf_hal_device]", "[gf_hal_netlink_recv] bind done", "goodix_netlink_bound"},
        {"[GF_HAL][gf_hal_device]", "[gf_hal_netlink_recv] send init msg to kernel", "goodix_netlink_init_sent"},
        {"[GF_HAL][gf_hal]", "[gf_hal_enroll] enter", "goodix_enroll_enter"},
        {"[GF_HAL][gf_hal]", "[gf_hal_enroll] exit", "goodix_enroll_exit"},
        {"[GF_HAL][gf_hal]", "[gf_hal_irq] enter", "goodix_irq_enter"},
        {"[GF_HAL][gf_hal]", "[gf_hal_irq] exit", "goodix_irq_exit"},
        {"[GF_HAL][gf_hal_common]", "[hal_enroll_timer_thread] enter", "goodix_enroll_timeout"},
        {"[GF_HAL][gf_hal_milan]", "goodix_perf_lock_init: get Perf lock callback Success ", "goodix_perf_callbacks_ready"},
        {"[GF_HAL][gf_hal_milan]", "goodix_perf_lock_init: Failed getting perf property ", "goodix_perf_property_missing"},
        {"[GF_HAL][gf_hal_milan]", "[irq_down_enroll_or_authenticate] enter", "goodix_milan_finger_down"},
        {"[gf_ca_entry]", "[gf_ca_invoke_command] exit", "goodix_tee_exit"}
    };
    static const struct {
        const char *tag, *prefix, *separator, *label;
    } fields[] = {
        {"[GF_HAL][gf_hal_device]", "[gf_hal_device_enable] g_netlink_route=", NULL, "goodix_netlink_protocol"},
        {"[GF_HAL][gf_hal_device]", "[gf_hal_netlink_recv] send message value=", NULL, "goodix_netlink_event"},
        {"[GF_HAL][gf_hal_device]", "[gf_hal_netlink_recv] socket failed. err=", ", errno=", "goodix_netlink_socket_errno"},
        {"[GF_HAL][gf_hal_device]", "[gf_hal_netlink_recv] bind failed. err=", ", errno=", "goodix_netlink_bind_errno"},
        {"[GF_HAL][gf_hal_device]", "[gf_hal_netlink_recv] sendmsg failed. err=", ", erron=", "goodix_netlink_send_errno"},
        {"[GF_HAL][gf_hal_device]", "[gf_hal_netlink_recv] recvmsg failed, ret=", NULL, "goodix_netlink_recv"},
        {"[GF_HAL][gf_hal]", "[gf_hal_enroll] exit. err=", ", errno=", "goodix_enroll_status"},
        {"[GF_HAL][gf_hal]", "[gf_hal_irq] exit. err=", ", errno=", "goodix_irq_status"},
        {"[GF_HAL][gf_hal_common]", "[gf_hal_notify_error_info] err code : ", NULL, "goodix_notify_error"},
        {"[gf_ca_entry]", "[gf_ta_send_modified_cmd_req] begin token ", ", cmd_id=", "goodix_tee_command"},
        {"[gf_ca_entry]", "[gf_ta_send_modified_cmd_req] QSEECom_send_modified_cmd failed with retval = ", NULL, "goodix_tee_transport"},
        {"[gf_ca_entry]", "[gf_ca_invoke_command] ta execution failed, errno=", NULL, "goodix_tee_status"},
        {"android.hardware.biometrics.fingerprint-service.xiaomi", "enroll failed: ", NULL, "fingerprint_enroll_status"}
    };
    for (size_t i = 0; i < sizeof(phases) / sizeof(phases[0]); i++) {
        if (!strcmp(tag, phases[i].tag) && !strcmp(message, phases[i].message)) {
            emit("%s", phases[i].label);
            return;
        }
    }
    for (size_t i = 0; i < sizeof(fields) / sizeof(fields[0]); i++) {
        size_t len = strlen(fields[i].prefix);
        if (strcmp(tag, fields[i].tag) || strncmp(message, fields[i].prefix, len)) continue;
        const char *value = message + len;
        if (fields[i].separator) {
            value = strstr(value, fields[i].separator);
            if (!value) return;
            value += strlen(fields[i].separator);
        }
        numeric(fields[i].label, value);
        return;
    }

    if (strcmp(tag, "android.hardware.biometrics.fingerprint-service.xiaomi")) return;
    long code, vendor, ignored, remaining;
    const char *end;
    if (!strncmp(message, "onAcquired(", 11) || !strncmp(message, "onError(", 8)) {
        int acquired = message[2] == 'A';
        if (integer(message + (acquired ? 11 : 8), &end, &code) &&
            !strncmp(end, ", ", 2) && integer(end + 2, &end, &vendor) && !strcmp(end, ")"))
            emit("%s=%ld vendor=%ld", acquired ? "fingerprint_acquired" : "fingerprint_error", code, vendor);
    } else if (!strncmp(message, "onEnrollResult(fid=", 19) &&
               integer(message + 19, &end, &ignored) &&
               !strncmp(end, ", gid=", 6) && integer(end + 6, &end, &ignored) &&
               !strncmp(end, ", rem=", 6) && integer(end + 6, &end, &remaining) && !strcmp(end, ")")) {
        emit("fingerprint_enroll_remaining=%ld", remaining);
    }
}

static void record(const char *tag, const char *m)
{
    vendor_code(tag, m);
    if (tag) fingerprint_log(tag, m);
    static const char open_error[] = "[gf_hal_open] exit. err=";
    static const char *const firmware[] = {
        "[gf_ca_open_session] Loading /vendor/firmware_mnt/image/gfmar failed: ret=",
        "[gf_ca_open_session] Loading /firmware/image/gfmar failed: ret="
    };
    if (!strcmp(m, "[gf_hal_open] enter")) emit("gf_hal_open entered");
    else if (!strcmp(m, "[gf_hal_open] exit")) emit("gf_hal_open=0");
    else if (!strncmp(m, open_error, sizeof(open_error)-1)) {
        const char *error = strstr(m, ", errno=");
        if (error) numeric("gf_hal_open", error + 8);
    } else if (!strcmp(m, "[gf_hal_device_open] exit")) emit("Goodix device and uinput initialized");
    else if (!strcmp(m, "[gf_ca_open_session] enter")) emit("Goodix CA session entered");
    else if (!strcmp(m, "[gf_ca_open_session] Loading gfmar Succeed.")) emit("QSEECom_start_app(gfmar)=0");
    else if (strstr(m, "HIDL return status not checked")) emit("unchecked HIDL transport status");
    else if (strstr(m, "Failed to register") || strstr(m, "Could not register")) emit("vendor HIDL registration failed");
    else if (!strcmp(m, "QSEECom_start_app failed") || strstr(m, "Loading keymaster app failed")) emit("QTI keymaster TA load failed");
    else if (strstr(m, "VINTF manifest")) emit("HIDL manifest lookup failed");
    else if (strstr(m, "SELinux")) emit("SELinux runtime error");
    else if (strstr(m, "qseecom listener services process entry")) emit("qseecomd entered");
    else if (strstr(m, "qseecom listener service threads starting")) emit("qseecomd starting listener threads");
    else if (strstr(m, "Register listener ioctl failed")) emit("QSEE listener registration ioctl failed");
    else if (strstr(m, "capset") && strstr(m, "fail")) emit("qseecomd capability setup failed");
    else if (strstr(m, "RPMB_INIT failed")) emit("qseecomd RPMB_INIT failed");
    else if (strstr(m, "SSD_INIT failed")) emit("qseecomd SSD_INIT failed");
    else if (strstr(m, "permission reset failed")) emit("qseecomd privilege transition failed");
    else if (strstr(m, "keymaster start fail")) emit("keymaster TA start failed");
    else if (strstr(m, "get key success")) emit("keymaster retrieval succeeded");
    else if (strstr(m, "dlopen failed") && strstr(m, "libsecureui.so")) emit("qseecomd optional libsecureui.so unavailable");
    else if (strstr(m, "CANNOT LINK EXECUTABLE") || strstr(m, "cannot locate symbol") ||
             strstr(m, "dlopen failed")) emit("vendor loader error");
    else {
        for (size_t i = 0; i < sizeof(firmware)/sizeof(firmware[0]); i++) {
            size_t n = strlen(firmware[i]);
            if (!strncmp(m, firmware[i], n)) {
                numeric(i ? "QSEECom_start_app(gfmar) fallback ret" : "QSEECom_start_app(gfmar) primary ret", m+n);
                const char *e = strstr(m+n, ", errno=");
                if (e) numeric("QSEECom_start_app errno", e+8);
            }
        }
    }
}

int main(int argc, char **argv)
{
    openlog("marble-fingerprint-log", LOG_PID | LOG_NDELAY, LOG_DAEMON);
    use_syslog = access("/dev/log", W_OK) == 0;
    if (argc == 3 && !strcmp(argv[1], "--stream")) {
        if (strcmp(argv[2], "qsee") && strcmp(argv[2], "keymint") &&
            strcmp(argv[2], "gatekeeper") && strcmp(argv[2], "fingerprint")) return 2;
        source = argv[2];
        char line[4096];
        size_t len = 0;
        int c, discard = 0;
        while ((c = getchar()) != EOF) {
            if (c == '\n') {
                if (!discard) { line[len] = 0; record(NULL, line); }
                explicit_bzero(line, len);
                len = 0;
                discard = 0;
            } else if (!c || len == sizeof(line)-1) discard = 1;
            else if (!discard) line[len++] = (char)c;
        }
        if (!discard && len) { line[len] = 0; record(NULL, line); }
        explicit_bzero(line, sizeof(line));
        return ferror(stdin) ? 1 : 0;
    }
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    if (argc != 2 || strlen(argv[1]) >= sizeof(addr.sun_path)) return 2;
    strcpy(addr.sun_path, argv[1]);
    int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0 || bind(fd, (struct sockaddr *)&addr, sizeof(addr)) || chmod(argv[1], 0666)) return 1;
    setvbuf(stdout, NULL, _IOLBF, 0);
    emit("listening");
    for (;;) {
        char buf[4096];
        ssize_t n = recv(fd, buf, sizeof(buf)-1, MSG_TRUNC);
        if (n < 0) { if (errno == EINTR) continue; return 1; }
        /* Main, radio, system and crash use text parcels. Events and stats
         * have a binary payload at the same offset. */
        if (n > 13 && (size_t)n < sizeof(buf) &&
            (buf[0] == 0 || buf[0] == 1 || buf[0] == 3 || buf[0] == 4)) {
            char *tag_end = memchr(buf + 12, 0, (size_t)n - 12);
            if (tag_end && tag_end + 1 < buf + n) {
                char *message = tag_end + 1;
                char *end = memchr(message, 0, (size_t)(buf + n - message));
                if (end == buf + n - 1) {
                    while (end > message && (end[-1] == '\n' || end[-1] == '\r')) *--end = 0;
                    record(buf + 12, message);
                }
            }
        }
        explicit_bzero(buf, sizeof(buf));
    }
}
