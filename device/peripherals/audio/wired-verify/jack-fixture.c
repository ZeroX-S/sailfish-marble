#include <assert.h>
#include <fcntl.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static void emit(int fd, int type, int code, int value)
{
    struct input_event event = { .type = type, .code = code, .value = value };
    assert(write(fd, &event, sizeof(event)) == sizeof(event));
}

static void set_state(int fd, int state)
{
    assert(state >= 0 && state <= 2);
    emit(fd, EV_SW, SW_JACK_PHYSICAL_INSERT, state != 0);
    emit(fd, EV_SW, SW_HEADPHONE_INSERT, state != 0);
    emit(fd, EV_SW, SW_MICROPHONE_INSERT, state == 2);
    emit(fd, EV_SYN, SYN_REPORT, 0);
}

int main(int argc, char **argv)
{
    assert(argc == 4);
    int fd = open("/dev/uinput", O_WRONLY | O_CLOEXEC);
    assert(fd >= 0);
    assert(ioctl(fd, UI_SET_EVBIT, EV_SW) == 0);
    assert(ioctl(fd, UI_SET_SWBIT, SW_HEADPHONE_INSERT) == 0);
    assert(ioctl(fd, UI_SET_SWBIT, SW_MICROPHONE_INSERT) == 0);
    assert(ioctl(fd, UI_SET_SWBIT, SW_JACK_PHYSICAL_INSERT) == 0);
    if (strcmp(argv[3], "wrong-caps"))
        assert(ioctl(fd, UI_SET_SWBIT, SW_LINEOUT_INSERT) == 0);
    struct uinput_user_dev setup = { .id = { .bustype = BUS_VIRTUAL } };
    snprintf(setup.name, sizeof(setup.name), "ukee-mtp-snd-card %s Jack",
             !strcmp(argv[3], "wrong-name") ? "USB_3_5" : "Headset");
    assert(write(fd, &setup, sizeof(setup)) == sizeof(setup));
    assert(ioctl(fd, UI_DEV_CREATE) == 0);
    set_state(fd, atoi(argv[2]));
    printf("UINPUT_READY %s state=%s\n", argv[3], argv[2]);
    fflush(stdout);

    FILE *commands = fopen(argv[1], "r+");
    assert(commands);
    int state;
    while (fscanf(commands, "%d", &state) == 1 && state != 9)
        set_state(fd, state);
    fclose(commands);
    assert(ioctl(fd, UI_DEV_DESTROY) == 0);
    close(fd);
    return 0;
}
