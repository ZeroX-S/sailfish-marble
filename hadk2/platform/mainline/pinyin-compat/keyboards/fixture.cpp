// SPDX-License-Identifier: MIT
// Disposable Qt editor. Neither the compositor nor the real input channel exists here.
#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlPropertyMap>
#include <QScopedPointer>
#include <QTextStream>
#include <QTimer>
#include <QUrl>
#include <unistd.h>

int main(int argc, char **argv)
{
    if (argc != 1 || getuid() != 100000 || qgetenv("QT_QPA_PLATFORM") != "minimal"
            || !qgetenv("WAYLAND_DISPLAY").isEmpty() || !qgetenv("DBUS_SESSION_BUS_ADDRESS").isEmpty()
            || access("/run/keyboard-lab", F_OK) || !access("/dev/input", F_OK))
        return 10;
    QGuiApplication app(argc, argv);
    qmlRegisterType<QObject>("com.meego.maliitquick", 1, 0, "TestEditor");
    QQmlPropertyMap maliit;
    maliit.insert("PreeditDefault", 0);
    maliit.insert("KeyClick", 1);
    QQmlEngine engine;
    engine.rootContext()->setContextProperty("Maliit", &maliit);
    QQmlComponent component(&engine, QUrl("file:///run/Keys.qml"));
    QScopedPointer<QObject> root(component.create());
    if (!root) {
        QTextStream(stderr) << component.errorString();
        return 11;
    }
    for (const auto &prop : {"MInputMethodQuick", "keyboard", "canvas", "geometry"}) {
        const QVariant value = root->property(prop[0] == 'M' ? "editor" : prop);
        if (!value.value<QObject *>()) return 12;
        engine.rootContext()->setContextProperty(prop, value);
    }
    QObject::connect(&engine, &QQmlEngine::quit, &app, &QCoreApplication::quit);
    QTimer::singleShot(7500, &app, [&app]() { app.exit(14); });
    QTimer::singleShot(0, root.data(), SLOT(run()));
    const int status = app.exec();
    const bool passed = root->property("passed").toBool();
    QTextStream(stdout) << "editor_exit=" << status << "|passed=" << int(passed) << endl;
    return status ? status : (passed ? 0 : 13);
}
