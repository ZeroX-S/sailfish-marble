// SPDX-License-Identifier: MIT
// QML scene confined to the unnamed Wayland connection passed by the parent.
#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlError>
#include <QQmlEngine>
#include <QOpenGLContext>
#include <QOpenGLFunctions>
#include <QQuickItem>
#include <QQuickView>
#include <QTimer>
#include <QByteArray>
#include <unistd.h>
#include <cstdio>
#include <cstdlib>

static const char page[] = R"QML(
import QtQuick 2.6
Item {
    width: 1080
    height: 2400
    property int step: 0
    property var colors: ["#ff0000", "#00ff00", "#0000ff", "#ffff00"]
    Repeater {
        model: 4
        Rectangle {
            width: 540
            height: 1200
            x: (index % 2) * 540
            y: Math.floor(index / 2) * 1200
            color: colors[(index + step) % 4]
        }
    }
    onStepChanged: console.log("marble_scene=applied|step=" + step)
}
)QML";

int main(int argc,char **argv)
{
    if(!getuid()||!getenv("WAYLAND_SOCKET")||getenv("WAYLAND_DISPLAY")||
       qgetenv("QT_QPA_PLATFORM")!="wayland")return 1;
    setbuf(stdout,nullptr);
    QGuiApplication app(argc,argv);
    QQuickView view;
    view.setFlags(Qt::Window|Qt::FramelessWindowHint);
    view.resize(1080,2400);
    view.setResizeMode(QQuickView::SizeRootObjectToView);
    QQmlComponent component(view.engine());
    auto source=QUrl("qrc:/marble-private/Scene.qml");
    component.setData(page,source);
    if(!component.isReady()){fprintf(stderr,"%s\n",qPrintable(component.errorString()));return 2;}
    QObject *object=component.create();
    if(!object)return 3;
    view.setContent(source,&component,object);
    if(view.status()!=QQuickView::Ready||!view.rootObject())return 4;
    int step=0;
    bool pending=false;
    QObject::connect(&view,&QQuickWindow::beforeRendering,&view,[&](){
        static bool verified;
        if(verified)return;
        auto *ctx=QOpenGLContext::currentContext();
        if(!ctx)std::_Exit(5);
        QByteArray name((const char*)ctx->functions()->glGetString(GL_RENDERER));
        if(!name.contains("zink")||!name.contains("Turnip")||!name.contains("725"))std::_Exit(6);
        printf("qt_renderer=%s|version=%s|qpa=%s\n",name.constData(),qVersion(),
               qPrintable(QGuiApplication::platformName()));
        verified=true;
    },Qt::DirectConnection);
    QObject::connect(&view,&QQuickWindow::frameSwapped,&app,[&](){
        if(pending)return;
        if(view.width()!=1080||view.height()!=2400||view.rootObject()->property("step").toInt()!=step)
            std::_Exit(7);
        pending=true;
        printf("qt_swapped=%d|width=1080|height=2400\n",step);
        QTimer::singleShot(95,&app,[&](){
            if(step==7){app.quit();return;}
            pending=false;
            if(!view.rootObject()->setProperty("step",++step))std::_Exit(8);
        });
    },Qt::QueuedConnection);
    QTimer::singleShot(9000,&app,[&](){app.exit(9);});
    view.show();
    int rc=app.exec();
    if(!rc&&step==7&&pending)printf("qt_sequence=pass|states=8\n");
    else return rc?rc:10;
    return 0;
}
