#include <QAbstractVideoSurface>
#include <QCamera>
#include <QCameraImageCapture>
#include <QImage>
#include <QCoreApplication>
#include <QTimer>
#include <QVideoFrame>
#include <QVideoSurfaceFormat>
#include <cstdio>

class PreviewSurface : public QAbstractVideoSurface {
public:
    QList<QVideoFrame::PixelFormat> supportedPixelFormats(QAbstractVideoBuffer::HandleType type) const override
    {
        if (type == QAbstractVideoBuffer::NoHandle) return { QVideoFrame::Format_NV12 };
        return {};
    }
    bool present(const QVideoFrame &input) override
    {
        QVideoFrame f(input);
        if (f.size() != QSize(640,480) || f.pixelFormat() != QVideoFrame::Format_NV12 ||
            !f.map(QAbstractVideoBuffer::ReadOnly)) return false;
        const int y = f.bits()[0];
        f.unmap();
        if (y > 32 && y != previous) ++frames;
        previous = y;
        if (frames == 3) {
            printf("qt_surface=ready|frames=3|format=NV12|last_y=%d\n", y);
            fflush(stdout);
        }
        return true;
    }
    int frames = 0, previous = -1;
};

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    PreviewSurface surface;
    QCamera camera(QCamera::BackFace);
    camera.setCaptureMode(QCamera::CaptureStillImage);
    camera.setViewfinder(&surface);
    QObject::connect(&camera, &QCamera::statusChanged, &app, [](QCamera::Status s) {
        fprintf(stderr, "qt_camera_status=%d\n", int(s));
    });
    QCameraImageCapture capture(&camera);
    QTimer poll;
    bool requested = false, saved = false;
    QObject::connect(&poll, &QTimer::timeout, &app, [&]() {
        if (!requested && surface.frames >= 3 && capture.isReadyForCapture()) {
            requested = true;
            capture.capture(QStringLiteral("/tmp/qt-surface-still.jpg"));
        }
    });
    QObject::connect(&capture, &QCameraImageCapture::imageSaved, &app, [&](int, const QString &path) {
        QImage photo(path);
        saved = photo.size() == QSize(640,480);
        printf("qt_still=%dx%d\n", photo.width(), photo.height());
        app.quit();
    });
    poll.start(50);
    camera.start();
    QTimer::singleShot(20000, &app, &QCoreApplication::quit);
    app.exec();
    camera.stop();
    fprintf(stderr, "qt_camera_error=%s\n", qPrintable(camera.errorString()));
    fprintf(stderr, "qt_still_requested=%d|saved=%d|error=%s\n", int(requested), int(saved),
        qPrintable(capture.errorString()));
    return surface.frames < 3 || !saved;
}
