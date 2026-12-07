#include <QCoreApplication>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QString>
#include <QTranslator>
#include <QUrl>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    if (argc != 3)
        return 2;

    QTranslator translator;
    if (!translator.load(QString::fromLocal8Bit(argv[1])) || !app.installTranslator(&translator))
        return 2;

    // qmlscene shows the root window, which requires an EGL context on Qt 5.6.
    // Run the real QML and its event loop without showing a window.
    QQmlApplicationEngine engine;
    engine.load(QUrl::fromLocalFile(QString::fromLocal8Bit(argv[2])));
    if (engine.rootObjects().isEmpty())
        return 1;
    return app.exec();
}
