/* SPDX-License-Identifier: GPL-2.0-only */
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <linux/uinput.h>
#include <pwd.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/reboot.h>
#include <unistd.h>

static volatile sig_atomic_t stopping;

static void on_signal(int signo)
{
    (void)signo;
    stopping = 1;
}

static void must(bool condition, const char *message)
{
    if (!condition) {
        perror(message);
        exit(1);
    }
}

static int exec_as_defaultuser(char **argv)
{
    const struct passwd *user = getpwnam("defaultuser");
    must(user != NULL, "defaultuser");
    must(initgroups(user->pw_name, user->pw_gid) == 0, "initgroups");
    must(setgid(user->pw_gid) == 0 && setuid(user->pw_uid) == 0, "setuid");
    must(setenv("HOME", user->pw_dir, 1) == 0, "HOME");
    must(setenv("USER", user->pw_name, 1) == 0, "USER");
    must(chdir(user->pw_dir) == 0, "home directory");
    execvp(argv[0], argv);
    perror(argv[0]);
    return 1;
}

int main(int argc, char **argv)
{
    if (argc == 2 && !strcmp(argv[1], "--poweroff")) {
        reboot(RB_POWER_OFF);
        perror("poweroff");
        return 1;
    }
    if (argc >= 3 && !strcmp(argv[1], "--user"))
        return exec_as_defaultuser(argv + 2);
    bool fifo = argc == 2 && !strcmp(argv[1], "fifo");
    if (!fifo && !(argc == 2 && !strcmp(argv[1], "constant")))
        return 2;

    setvbuf(stdout, NULL, _IOLBF, 0);
    struct sigaction sa = { .sa_handler = on_signal };
    sigaction(SIGTERM, &sa, NULL);

    const char *path = fifo ? "/dev/uinput-marble-test" : "/dev/uinput";
    int fd = open(path, O_RDWR | O_CLOEXEC);
    must(fd >= 0, path);
    must(ioctl(fd, UI_SET_EVBIT, EV_FF) == 0, "UI_SET_EVBIT FF");
    if (fifo) {
        must(ioctl(fd, UI_SET_FFBIT, FF_PERIODIC) == 0, "UI_SET_FFBIT periodic");
        must(ioctl(fd, UI_SET_FFBIT, FF_CUSTOM) == 0, "UI_SET_FFBIT custom");
    }
    must(ioctl(fd, UI_SET_FFBIT, FF_CONSTANT) == 0, "UI_SET_FFBIT constant");
    struct uinput_user_dev setup = {
        .id = { .bustype = BUS_VIRTUAL, .vendor = 0x1234, .product = 0x520 },
        .ff_effects_max = 1,
    };
    strcpy(setup.name, fifo ? "qcom-hv-haptics" : "marble-test-generic-constant");
    must(write(fd, &setup, sizeof(setup)) == sizeof(setup), "uinput_user_dev");
    must(ioctl(fd, UI_DEV_CREATE) == 0, "UI_DEV_CREATE");
    printf("capture_ready mode=%s\n", argv[1]);

    enum { FREE, UPLOADED, PLAYING, STOPPED } state = FREE;
    unsigned int uploads = 0, plays = 0, stops = 0, erases = 0;
    while (!stopping) {
        struct input_event event;
        ssize_t count = read(fd, &event, sizeof(event));
        if (count < 0 && errno == EINTR)
            continue;
        must(count == sizeof(event), "read uinput");

        if (event.type == EV_UINPUT && event.code == UI_FF_UPLOAD) {
            struct uinput_ff_upload upload = { .request_id = event.value };
            must(ioctl(fd, UI_BEGIN_FF_UPLOAD, &upload) == 0, "UI_BEGIN_FF_UPLOAD");
            errno = EPROTO;
            must(state == FREE && upload.effect.id == 0, "one hardware slot");
            if (fifo) {
                must(upload.effect.type == FF_PERIODIC &&
                     upload.effect.u.periodic.waveform == FF_CUSTOM &&
                     upload.effect.u.periodic.custom_len == 24, "FIFO upload ABI");
            } else {
                must(upload.effect.type == FF_CONSTANT &&
                     upload.effect.u.constant.level > 0, "FF_CONSTANT fallback");
            }
            must(ioctl(fd, UI_END_FF_UPLOAD, &upload) == 0, "UI_END_FF_UPLOAD");
            state = UPLOADED;
            printf("capture_upload mode=%s n=%u type=%u ms=%u\n", argv[1],
                   ++uploads, upload.effect.type, upload.effect.replay.length);
        } else if (event.type == EV_FF) {
            errno = EPROTO;
            must(event.code == 0, "unexpected EV_FF id");
            if (event.value == 1) {
                must(state == UPLOADED, "EV_FF play must follow upload");
                state = PLAYING;
                printf("capture_play mode=%s n=%u t=%lld.%06lld\n", argv[1], ++plays,
                       (long long)event.time.tv_sec, (long long)event.time.tv_usec);
            } else {
                must(event.value == 0 && (state == PLAYING || state == STOPPED),
                     "EV_FF stop must follow play");
                if (state == PLAYING)
                    printf("capture_stop mode=%s n=%u t=%lld.%06lld\n", argv[1], ++stops,
                           (long long)event.time.tv_sec, (long long)event.time.tv_usec);
                state = STOPPED;
            }
        } else if (event.type == EV_UINPUT && event.code == UI_FF_ERASE) {
            struct uinput_ff_erase erase = { .request_id = event.value };
            must(ioctl(fd, UI_BEGIN_FF_ERASE, &erase) == 0, "UI_BEGIN_FF_ERASE");
            errno = EPROTO;
            must(state == STOPPED && erase.effect_id == 0, "erase must follow stop");
            must(ioctl(fd, UI_END_FF_ERASE, &erase) == 0, "UI_END_FF_ERASE");
            state = FREE;
            printf("capture_erase mode=%s n=%u\n", argv[1], ++erases);
        }
    }
    must(ioctl(fd, UI_DEV_DESTROY) == 0, "UI_DEV_DESTROY");
    close(fd);
    printf("capture_summary mode=%s uploads=%u plays=%u stops=%u erases=%u\n",
           argv[1], uploads, plays, stops, erases);
    return !(state == FREE && uploads && uploads == plays && plays == stops && stops == erases);
}
