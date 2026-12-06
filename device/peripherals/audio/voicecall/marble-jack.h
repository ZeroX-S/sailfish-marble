#ifndef MARBLE_JACK_H
#define MARBLE_JACK_H

#include <pulsecore/core.h>

enum marble_jack_state {
    MARBLE_JACK_UNPLUGGED,
    MARBLE_JACK_HEADPHONE,
    MARBLE_JACK_HEADSET,
};

struct marble_jack;

struct marble_jack *marble_jack_new(pa_core *core,
                                   void (*changed)(void *, enum marble_jack_state), void *userdata);
void marble_jack_free(struct marble_jack *jack);

#endif
