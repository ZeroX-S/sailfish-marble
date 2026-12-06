#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <string.h>
#include <sys/inotify.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include <pulse/rtclock.h>
#include <pulse/timeval.h>
#include <pulse/xmalloc.h>
#include <pulsecore/core.h>
#include <pulsecore/card.h>
#include <pulsecore/core-rtclock.h>
#include <pulsecore/device-port.h>
#include <pulsecore/log.h>

#include "marble-jack.h"

#define INPUT_DIR "/dev/input"
#define JACK_NAME "ukee-mtp-snd-card Headset Jack"
#define CARD_NAME "ukee-mtp-snd-card"
#define HEADPHONES "[Out] Headphones"
#define HEADSET_MIC "[In] HeadsetMic"
#define JACK_SWITCHES ((1UL << SW_HEADPHONE_INSERT) | (1UL << SW_MICROPHONE_INSERT) | \
                       (1UL << SW_LINEOUT_INSERT) | (1UL << SW_JACK_PHYSICAL_INSERT))

struct marble_jack {
    pa_core *core;
    int fd, notify_fd;
    pa_io_event *evdev_io, *notify_io;
    pa_time_event *settle, *retry;
    pa_hook_slot *initial_hook;
    enum marble_jack_state state;
    void (*changed)(void *, enum marble_jack_state);
    void *userdata;
};

static void detach(struct marble_jack *jack);
static bool snapshot(struct marble_jack *jack);
static void scan(struct marble_jack *jack);

static bool is_marble(pa_card *card)
{
    const char *name = pa_proplist_gets(card->proplist, "alsa.card_name");
    return name && !strcmp(name, CARD_NAME);
}

static bool has_profile(pa_device_port *port, const pa_card_profile *profile)
{
    return pa_hashmap_get(port->profiles, profile->name) == profile;
}

static void update_card(pa_card *card, enum marble_jack_state jack, bool initial)
{
    pa_device_port *out = pa_hashmap_get(card->ports, HEADPHONES);
    pa_device_port *in = pa_hashmap_get(card->ports, HEADSET_MIC);
    bool headphones = jack != MARBLE_JACK_UNPLUGGED;
    bool microphone = jack == MARBLE_JACK_HEADSET;

    if (!out || !in)
        return;

    /* PulseAudio 17 infers type from exact UCM names; it lacks HeadsetMic. */
    in->type = PA_DEVICE_PORT_TYPE_MIC;

    /* Engage playback before the capture port. Disengage the capture port
     * first so switching away from TRRS can retain the active playback route. */
    if (!microphone)
        pa_device_port_set_available(in, PA_AVAILABLE_NO);
    pa_device_port_set_available(out, headphones ? PA_AVAILABLE_YES : PA_AVAILABLE_NO);
    if (microphone)
        pa_device_port_set_available(in, PA_AVAILABLE_YES);

    /* UCM's ALSA-only jack callback normally updates profile availability.
     * With evdev, we must update it here, including before initial publication.
     * Keep the two directions paired if the stock switch module cannot match
     * the other direction while changing profiles. */
    pa_card_profile *profile, *target = NULL;
    void *state;
    PA_HASHMAP_FOREACH(profile, card->profiles, state) {
        if (strncmp(profile->name, "HiFi", 4) || profile->n_sinks != 1 || profile->n_sources != 1)
            continue;

        bool wired_out = has_profile(out, profile);
        bool wired_in = has_profile(in, profile);
        pa_available_t availability = (wired_out && !headphones) || (wired_in && !microphone)
            ? PA_AVAILABLE_NO : PA_AVAILABLE_YES;
        if (initial)
            profile->available = availability;
        else
            pa_card_profile_set_available(profile, availability);

        if (wired_out == headphones && wired_in == microphone)
            target = profile;
    }
    if (target && card->active_profile != target && strcmp(card->active_profile->name, "off") &&
        (initial || !card->profile_is_sticky) && pa_card_set_profile(card, target, false) < 0)
        pa_log_warn("Marble jack: could not activate %s", target->name);
}

static pa_hook_result_t initial_profile(pa_core *core, pa_card *card, struct marble_jack *jack)
{
    (void) core;
    if (is_marble(card)) {
        /* UCM probes may have kept the mainloop busy since module load. */
        if (jack->fd >= 0 && !snapshot(jack))
            detach(jack);
        scan(jack);
        update_card(card, jack->state, true);
    }
    return PA_HOOK_OK;
}

static void publish(struct marble_jack *jack, enum marble_jack_state state)
{
    if (state == jack->state)
        return;
    jack->state = state;
    uint32_t index;
    pa_card *card;
    PA_IDXSET_FOREACH(card, jack->core->cards, index)
        if (is_marble(card))
            update_card(card, state, false);
    pa_log_info("Marble jack: %s", state == MARBLE_JACK_HEADSET ? "TRRS" :
                state == MARBLE_JACK_HEADPHONE ? "TRS" : "unplugged");
    jack->changed(jack->userdata, state);
}

static void detach(struct marble_jack *jack)
{
    if (jack->fd < 0)
        return;
    jack->core->mainloop->io_free(jack->evdev_io);
    jack->evdev_io = NULL;
    close(jack->fd);
    jack->fd = -1;
    pa_core_rttime_restart(jack->core, jack->settle, PA_USEC_INVALID);
}

static bool snapshot(struct marble_jack *jack)
{
    unsigned long bits = 0;
    int result;
    do {
        result = ioctl(jack->fd, EVIOCGSW(sizeof(bits)), &bits);
    } while (result < 0 && errno == EINTR);
    if (result < 0)
        return false;

    enum marble_jack_state state = MARBLE_JACK_UNPLUGGED;
    if (bits & (1UL << SW_HEADPHONE_INSERT))
        state = bits & (1UL << SW_MICROPHONE_INSERT) ? MARBLE_JACK_HEADSET : MARBLE_JACK_HEADPHONE;
    publish(jack, state);
    return true;
}

static void settled(pa_mainloop_api *api, pa_time_event *ev, const struct timeval *tv, void *userdata)
{
    struct marble_jack *jack = userdata;
    (void) api;
    (void) tv;
    pa_core_rttime_restart(jack->core, ev, PA_USEC_INVALID);
    if (jack->fd >= 0 && !snapshot(jack)) {
        detach(jack);
        scan(jack);
    }
}

static void evdev_ready(pa_mainloop_api *api, pa_io_event *ev, int fd, pa_io_event_flags_t flags,
                        void *userdata)
{
    struct marble_jack *jack = userdata;
    (void) api;
    (void) ev;

    if (!(flags & (PA_IO_EVENT_HANGUP | PA_IO_EVENT_ERROR))) {
        struct input_event events[32];
        ssize_t n = read(fd, events, sizeof(events));
        if (n < 0 && (errno == EAGAIN || errno == EINTR))
            return;
        if (n > 0) {
            for (size_t i = 0; i < (size_t)n / sizeof(events[0]); i++) {
                if (events[i].type == EV_SYN &&
                    (events[i].code == SYN_REPORT || events[i].code == SYN_DROPPED)) {
                    /* Sample both bits together after the codec has settled.
                     * This also recovers from SYN_DROPPED without stale deltas. */
                    pa_core_rttime_restart(jack->core, jack->settle,
                                           pa_rtclock_now() + 30 * PA_USEC_PER_MSEC);
                    break;
                }
            }
            return;
        }
    }
    detach(jack);
    scan(jack);
}

static void scan(struct marble_jack *jack)
{
    if (jack->fd >= 0)
        return;

    DIR *dir = opendir(INPUT_DIR);
    if (dir) {
        struct dirent *entry;
        while ((entry = readdir(dir))) {
            if (strncmp(entry->d_name, "event", 5))
                continue;
            const char *suffix = entry->d_name + 5;
            if (!*suffix || suffix[strspn(suffix, "0123456789")])
                continue;
            int fd = openat(dirfd(dir), entry->d_name, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW);
            if (fd < 0)
                continue;

            char name[128] = { 0 };
            unsigned long switches = 0;
            if (ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name) >= 0 && !strcmp(name, JACK_NAME) &&
                ioctl(fd, EVIOCGBIT(EV_SW, sizeof(switches)), &switches) > 0 &&
                (switches & JACK_SWITCHES) == JACK_SWITCHES) {
                jack->fd = fd;
                if (snapshot(jack)) {
                    jack->evdev_io = jack->core->mainloop->io_new(jack->core->mainloop, fd,
                                                                 PA_IO_EVENT_INPUT, evdev_ready, jack);
                    pa_log_info("Marble jack: monitoring " INPUT_DIR "/%s", entry->d_name);
                    break;
                }
                jack->fd = -1;
            }
            close(fd);
        }
        closedir(dir);
    }
    if (jack->fd < 0)
        publish(jack, MARBLE_JACK_UNPLUGGED);
}

static void notify_ready(pa_mainloop_api *api, pa_io_event *ev, int fd, pa_io_event_flags_t flags,
                         void *userdata)
{
    (void) api;
    (void) ev;
    if (flags & PA_IO_EVENT_INPUT) {
        char buffer[4096];
        if (read(fd, buffer, sizeof(buffer)) > 0)
            scan(userdata);
    }
}

static void retry(pa_mainloop_api *api, pa_time_event *ev, const struct timeval *tv, void *userdata)
{
    struct marble_jack *jack = userdata;
    (void) api;
    (void) tv;
    /* Catch late creation of /dev/input or permission changes missed by inotify. */
    scan(jack);
    pa_core_rttime_restart(jack->core, ev, pa_rtclock_now() + 2 * PA_USEC_PER_SEC);
}

struct marble_jack *marble_jack_new(pa_core *core,
                                   void (*changed)(void *, enum marble_jack_state), void *userdata)
{
    struct marble_jack *jack = pa_xnew0(struct marble_jack, 1);
    jack->fd = -1;
    jack->core = core;
    jack->changed = changed;
    jack->userdata = userdata;
    jack->initial_hook = pa_hook_connect(&core->hooks[PA_CORE_HOOK_CARD_CHOOSE_INITIAL_PROFILE],
                                       PA_HOOK_LATE, (pa_hook_cb_t) initial_profile, jack);
    jack->settle = pa_core_rttime_new(core, PA_USEC_INVALID, settled, jack);
    jack->retry = pa_core_rttime_new(core, pa_rtclock_now() + 2 * PA_USEC_PER_SEC, retry, jack);
    jack->notify_fd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
    if (jack->notify_fd >= 0) {
        if (inotify_add_watch(jack->notify_fd, INPUT_DIR, IN_CREATE | IN_MOVED_TO | IN_ATTRIB) >= 0) {
            jack->notify_io = core->mainloop->io_new(core->mainloop, jack->notify_fd,
                                                    PA_IO_EVENT_INPUT, notify_ready, jack);
        } else {
            close(jack->notify_fd);
            jack->notify_fd = -1;
        }
    }
    scan(jack);

    uint32_t index;
    pa_card *card;
    PA_IDXSET_FOREACH(card, core->cards, index)
        if (is_marble(card))
            update_card(card, jack->state, false);
    return jack;
}

void marble_jack_free(struct marble_jack *jack)
{
    publish(jack, MARBLE_JACK_UNPLUGGED);
    detach(jack);
    pa_hook_slot_free(jack->initial_hook);
    jack->core->mainloop->time_free(jack->settle);
    jack->core->mainloop->time_free(jack->retry);
    if (jack->notify_io)
        jack->core->mainloop->io_free(jack->notify_io);
    if (jack->notify_fd >= 0)
        close(jack->notify_fd);
    pa_xfree(jack);
}
