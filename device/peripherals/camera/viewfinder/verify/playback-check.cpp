#include <QAbstractVideoFilter>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QtQml/qqml.h>
#include <QUrl>
#include <QVideoSurfaceFormat>

class PlaybackRunnable : public QVideoFilterRunnable
{
public:
    QVideoFrame run(QVideoFrame *frame, const QVideoSurfaceFormat &format, RunFlags) override
    {
        if (frame->size() != QSize(640, 360) || format.frameSize() != frame->size())
            qFatal("orientation_filter=invalid_size|size=%dx%d", frame->width(), frame->height());
        if (frame->pixelFormat() != QVideoFrame::Format_RGB32
                || format.pixelFormat() != frame->pixelFormat()
                || frame->handleType() != QAbstractVideoBuffer::NoHandle
                || !frame->map(QAbstractVideoBuffer::ReadOnly))
            qFatal("orientation_filter=invalid_frame");
        const auto *row = reinterpret_cast<const QRgb *>(frame->bits()
            + (frame->height() / 4) * frame->bytesPerLine());
        const QRgb pixel = row[frame->width() / 4];
        frame->unmap();
        if (qAlpha(pixel) != 255 || qRed(pixel) - qMax(qGreen(pixel), qBlue(pixel)) < 85)
            qFatal("orientation_filter=invalid_rgb");
        if (m_last.isValid() && m_last.elapsed() < 300)
            qFatal("orientation_filter=unthrottled");
        m_last.start();
        if (++m_samples == 2)
            qInfo("orientation_filter=passed|format=RGB32|samples=2");
        return *frame;
    }

private:
    QElapsedTimer m_last;
    int m_samples = 0;
};

class PlaybackFilter : public QAbstractVideoFilter
{
    Q_OBJECT
public:
    using QAbstractVideoFilter::QAbstractVideoFilter;
    QVideoFilterRunnable *createFilterRunnable() override { return new PlaybackRunnable; }
};

class NullPlaybackFilter : public QAbstractVideoFilter
{
    Q_OBJECT
public:
    using QAbstractVideoFilter::QAbstractVideoFilter;
    QVideoFilterRunnable *createFilterRunnable() override
    {
        if (!isActive())
            qFatal("orientation_filter=inactive_runnable");
        return nullptr;
    }
};

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    QGuiApplication app(argc, argv);
    qmlRegisterType<PlaybackFilter>("Marble.Verify", 1, 0, "PlaybackFilter");
    qmlRegisterType<NullPlaybackFilter>("Marble.Verify", 1, 0, "NullPlaybackFilter");
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("testVideo", QUrl::fromLocalFile(QString::fromLocal8Bit(argv[1])));
    engine.loadData(R"(
        import QtQuick 2.6
        import QtQuick.Window 2.2
        import QtMultimedia 5.6
        import Marble.Verify 1.0
        Window {
            visibility: Window.FullScreen
            color: "black"
            MediaPlayer {
                id: player
                source: testVideo
                onError: console.log("orientation_playback_error=" + errorString)
                onPlaying: console.log("orientation_playback=playing")
            }
            VideoOutput {
                anchors.fill: parent
                source: player
                orientation: 0
                autoOrientation: false
                filters: [ nullFilter, inactiveFilter, playbackFilter ]
            }
            NullPlaybackFilter { id: nullFilter }
            NullPlaybackFilter { id: inactiveFilter; active: false }
            PlaybackFilter { id: playbackFilter }
            Component.onCompleted: player.play()
        }
    )");
    return engine.rootObjects().isEmpty() ? 1 : app.exec();
}

#include "playback-check.moc"
