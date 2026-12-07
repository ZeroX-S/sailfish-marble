#include <QCoreApplication>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QScopedPointer>
#include <QTextStream>

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QQmlEngine engine;
    QQmlComponent component(&engine);
    component.setData(R"qml(
import QtQml 2.0
import org.nemomobile.devicelock 1.0

DeviceLockAuthenticationInput {
    property bool passed: false
    property bool requested: false

    active: true
    registered: true

    onAuthenticationStarted: {
        if (feedback === AuthenticationInput.EnterSecurityCode)
            enterSecurityCode("864209")
    }

    onAuthenticationEnded: {
        passed = confirmed
        Qt.quit()
    }

    property Timer poll: Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (!requested && DeviceLock.state === DeviceLock.Locked) {
                requested = true
                DeviceLock.unlock()
            }
        }
    }

    property Timer deadline: Timer {
        interval: 15000
        running: true
        onTriggered: Qt.quit()
    }
}
)qml", QUrl("file:///run/marble-usb-unlock.qml"));
    QScopedPointer<QObject> probe(component.create());
    if (!probe) {
        QTextStream(stderr) << component.errorString();
        return 1;
    }
    QObject::connect(&engine, &QQmlEngine::quit, &app, &QCoreApplication::quit);
    app.exec();
    if (!probe->property("passed").toBool()) {
        QTextStream(stderr) << "Device Lock did not confirm the fixture PIN\n";
        return 1;
    }
    QTextStream(stdout) << "MARBLE_USB_DEVICELOCK_PIN_ACCEPTED\n";
    return 0;
}
