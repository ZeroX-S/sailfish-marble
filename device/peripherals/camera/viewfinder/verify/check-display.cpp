#include <QImage>
#include <cstdio>
#include <cstring>

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    QImage image(argv[2]);
    if (image.isNull()) return 1;
    const bool blue = std::strcmp(argv[1], "blue") == 0;
    int matches = 0, samples = 0;
    for (int y = image.height() * 3 / 8; y < image.height() * 5 / 8; y += 4) {
        for (int x = image.width() * 3 / 8; x < image.width() * 5 / 8; x += 4) {
            QRgb pixel = image.pixel(x, y);
            int delta = qRed(pixel) - qBlue(pixel);
            matches += (blue ? -delta : delta) > 80;
            ++samples;
        }
    }
    printf("compositor_preview=%s|size=%dx%d|matching=%d/%d\n", argv[1],
        image.width(), image.height(), matches, samples);
    return samples == 0 || matches * 10 < samples * 7;
}
