// SPDX-License-Identifier: MIT
// Run against the Sailfish release libavcodec, since codec presence varies by build.
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct AVCodec;
struct AVCodecDescriptor;
typedef const struct AVCodec *(*find_codec)(const char *);
typedef const struct AVCodec *(*find_codec_id)(int);
typedef const struct AVCodecDescriptor *(*find_descriptor)(int);
typedef const char *(*codec_name)(int);

int main(void)
{
    static const char *const names[] = {
        "h264", "hevc", "vp9", "av1", "mpeg4", "aac", "mp3", "opus", "vorbis", "flac",
        "libx264", "libopenh264", "libx265", "h264_v4l2m2m", "hevc_v4l2m2m",
        "libvpx-vp9", "libaom-av1", "libdav1d",
    };
    void *library = dlopen("libavcodec.so.62", RTLD_NOW | RTLD_LOCAL);
    if (!library) {
        fprintf(stderr, "%s\n", dlerror());
        return EXIT_FAILURE;
    }
    find_codec decoder = (find_codec)dlsym(library, "avcodec_find_decoder_by_name");
    find_codec encoder = (find_codec)dlsym(library, "avcodec_find_encoder_by_name");
    find_descriptor describe = (find_descriptor)dlsym(library, "avcodec_descriptor_get");
    codec_name name_of = (codec_name)dlsym(library, "avcodec_get_name");
    find_codec_id decode_id = (find_codec_id)dlsym(library, "avcodec_find_decoder");
    find_codec_id encode_id = (find_codec_id)dlsym(library, "avcodec_find_encoder");
    if (!decoder || !encoder || !describe || !name_of || !decode_id || !encode_id) {
        fprintf(stderr, "missing libavcodec discovery functions\n");
        return EXIT_FAILURE;
    }
    for (size_t i = 0; i < sizeof names / sizeof names[0]; i++) {
        printf("codec=%s|decoder=%s|encoder=%s\n", names[i],
               decoder(names[i]) ? "yes" : "no", encoder(names[i]) ? "yes" : "no");
    }
    // Ask by descriptor ID too, so an alternate implementation name still
    // counts. Both codec types live in the video and audio AVCodecID ranges.
    unsigned int found = 0;
    for (int id = 1; id < 0x17000; id++) {
        if (!describe(id))
            continue;
        const char *name = name_of(id);
        if (strcmp(name, "h264") && strcmp(name, "hevc") && strcmp(name, "av1"))
            continue;
        printf("descriptor=%s|id=%#x|decoder=%s|encoder=%s\n", name, id,
               decode_id(id) ? "yes" : "no", encode_id(id) ? "yes" : "no");
        found++;
    }
    if (found != 3) {
        fprintf(stderr, "expected H.264, HEVC and AV1 codec descriptors\n");
        return EXIT_FAILURE;
    }
    return dlclose(library) == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
}
