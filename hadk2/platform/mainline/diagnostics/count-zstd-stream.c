/* Count a Zstandard stream, or explicitly emit it to standard output. */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <zstd.h>

static int compression_error(size_t result)
{
    if (!ZSTD_isError(result))
        return 0;
    fprintf(stderr, "Zstandard: %s\n", ZSTD_getErrorName(result));
    return 1;
}

int main(int argc, char **argv)
{
    const int emit = argc == 2 && strcmp(argv[1], "--emit") == 0;
    if (argc != 1 && !emit) {
        fputs("Usage: count-zstd-stream [--emit]\n", stderr);
        return 2;
    }

    const uint64_t progress_interval = UINT64_C(4) << 30;
    const size_t input_size = ZSTD_CStreamInSize();
    const size_t output_size = ZSTD_CStreamOutSize();
    uint64_t input_total = 0, compressed_total = 0;
    uint64_t next_report = progress_interval;
    ZSTD_CCtx *context = ZSTD_createCCtx();
    void *input = malloc(input_size);
    void *output = malloc(output_size);
    int result = 1;

    if (!context || !input || !output) {
        fputs("Could not allocate the Zstandard stream buffers\n", stderr);
        goto finish;
    }
    if (compression_error(ZSTD_CCtx_setParameter(context, ZSTD_c_compressionLevel, 1)) ||
        compression_error(ZSTD_CCtx_setParameter(context, ZSTD_c_checksumFlag, 1)))
        goto finish;

    for (;;) {
        size_t received = fread(input, 1, input_size, stdin);
        if (ferror(stdin)) {
            perror("Read input stream");
            goto finish;
        }
        const ZSTD_EndDirective directive = feof(stdin) ? ZSTD_e_end : ZSTD_e_continue;
        ZSTD_inBuffer incoming = {input, received, 0};
        size_t remaining;

        input_total += received;
        do {
            ZSTD_outBuffer outgoing = {output, output_size, 0};
            remaining = ZSTD_compressStream2(context, &outgoing, &incoming, directive);
            if (compression_error(remaining))
                goto finish;
            compressed_total += outgoing.pos;
            if (emit && fwrite(output, 1, outgoing.pos, stdout) != outgoing.pos) {
                perror("Write compressed stream");
                goto finish;
            }
        } while (incoming.pos < incoming.size || (directive == ZSTD_e_end && remaining != 0));

        if (input_total >= next_report) {
            fprintf(stderr, "marble_zstd_count_progress|read_bytes=%" PRIu64 "|compressed_bytes=%" PRIu64 "\n",
                    input_total, compressed_total);
            next_report += progress_interval;
        }
        if (directive == ZSTD_e_end)
            break;
    }

    if (emit && fflush(stdout) == EOF) {
        perror("Finish compressed stream");
        goto finish;
    }
    fprintf(emit ? stderr : stdout,
            "marble_zstd_count=ready|version=%s|read_bytes=%" PRIu64 "|compressed_bytes=%" PRIu64 "\n",
            ZSTD_versionString(), input_total, compressed_total);
    result = 0;

finish:
    ZSTD_freeCCtx(context);
    free(input);
    free(output);
    return result;
}
