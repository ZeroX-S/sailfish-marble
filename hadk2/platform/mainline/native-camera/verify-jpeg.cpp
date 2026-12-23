#include <QCoreApplication>
#include <QFile>
#include <QImageReader>
#include <cstdio>

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    if (argc != 2)
        return 2;

    QFile file(QString::fromLocal8Bit(argv[1]));
    if (!file.open(QIODevice::ReadOnly) || file.size() < 2 ||
        !file.seek(file.size() - 2) || file.read(2) != QByteArray::fromHex("ffd9") ||
        !file.seek(0)) {
        std::fprintf(stderr, "marble_camera_jpeg=blocked|reason=incomplete-jpeg\n");
        return 1;
    }

    QImageReader reader(&file, "jpeg");
    reader.setAutoTransform(false);
    const QSize geometry = reader.size();
    if (geometry != QSize(640, 480) && geometry != QSize(1280, 960) &&
        geometry != QSize(1280, 720) && geometry != QSize(1920, 1080) &&
        geometry != QSize(1920, 1440)) {
        std::fprintf(stderr, "marble_camera_jpeg=blocked|geometry=%dx%d\n", geometry.width(), geometry.height());
        return 1;
    }
    const QImage photo = reader.read();
    if (photo.isNull() || photo.size() != geometry) {
        std::fprintf(stderr, "marble_camera_jpeg=blocked|error=%s\n", qPrintable(reader.errorString()));
        return 1;
    }
    std::printf("marble_camera_jpeg=ready|geometry=%dx%d|decoded=yes\n", geometry.width(), geometry.height());
    return 0;
}
