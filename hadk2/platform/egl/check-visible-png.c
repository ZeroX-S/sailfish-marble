#include <png.h>
#include <stdint.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    if (argc != 2)
        return 2;
    png_image image = { .version = PNG_IMAGE_VERSION };
    if (!png_image_begin_read_from_file(&image, argv[1]))
        return 2;
    if (image.width != 1080 || image.height != 2400) {
        png_image_free(&image);
        return 2;
    }
    image.format = PNG_FORMAT_RGB;
    const size_t size = PNG_IMAGE_SIZE(image);
    uint8_t *pixels = malloc(size);
    int status = 2;
    if (pixels && png_image_finish_read(&image, NULL, pixels, 0, NULL)) {
        status = 1;
        for (size_t i = 0; i < size; i += 3) {
            uint8_t red = pixels[i], green = pixels[i + 1], blue = pixels[i + 2];
            /* Ignore black and the compositor's diagnostic background. */
            if ((red || green || blue) && !(red == 0x17 && green == 0x2a && blue == 0x34)) {
                status = 0;
                break;
            }
        }
    }
    free(pixels);
    png_image_free(&image);
    return status;
}
