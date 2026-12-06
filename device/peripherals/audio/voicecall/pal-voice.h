#ifndef MARBLE_PAL_VOICE_H
#define MARBLE_PAL_VOICE_H

#include <stdbool.h>
#include <PalApi.h>

enum marble_voice_route {
    MARBLE_VOICE_EARPIECE,
    MARBLE_VOICE_SPEAKERPHONE,
    MARBLE_VOICE_WIRED_HEADPHONE,
    MARBLE_VOICE_WIRED_HEADSET,
};

struct marble_voice {
    pal_stream_handle_t *stream;
    int slot;
    enum marble_voice_route route;
    bool muted;
    bool volume_set;
    float volume;
};

void marble_voice_close(struct marble_voice *voice);
void marble_voice_update(struct marble_voice *voice, int slot, enum marble_voice_route route,
                         bool muted, float volume);

#endif
