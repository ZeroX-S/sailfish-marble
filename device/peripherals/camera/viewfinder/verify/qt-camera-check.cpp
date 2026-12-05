#include <QCoreApplication>
#include <QCameraInfo>
#include <QQmlComponent>
#include <QQmlEngine>
#include <cstdio>
int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QCamera camera; // CaptureView constructs its Camera before querying availableCameras.
    QQmlEngine engine;
    QQmlComponent component(&engine);
    component.setData("import QtQml 2.2\nimport QtMultimedia 5.4\nQtObject { property int cameras: QtMultimedia.availableCameras.length }", QUrl());
    QObject *qml = component.create();
    if (!qml) { fprintf(stderr, "%s\n", qPrintable(component.errorString())); return 1; }
    int count = qml->property("cameras").toInt();
    delete qml;
    printf("qml_available_cameras=%d\n", count);
    const auto devices = QCameraInfo::availableCameras();
    for (const auto &d : devices)
        printf("qt_camera=%s|position=%d|orientation=%d\n", qPrintable(d.deviceName()), int(d.position()), d.orientation());
    return count != 2 || devices.size() != 2 || devices[0].position() != QCamera::BackFace ||
        devices[1].position() != QCamera::FrontFace;
}
