#ifndef MARBLE_PAL_VOICE_H
#define MARBLE_PAL_VOICE_H

#include <stdbool.h>
#include <PalApi.h>

struct marble_voice {
    pal_stream_handle_t *stream;
    int slot;
    bool speaker;
    bool muted;
    bool volume_set;
    float volume;
};

void marble_voice_close(struct marble_voice *voice);
void marble_voice_update(struct marble_voice *voice, int slot, bool speaker, bool muted, float volume);

#endif
