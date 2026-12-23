// SPDX-License-Identifier: MIT
// Run only with Qt minimal and private synthetic input. No compositor or PCM client.
#include <QGuiApplication>
#include <QKeyEvent>
#include <QTimer>
#include <QWindow>
#include <QVector>
#include <cstdio>
#include <linux/input.h>
#include <fcntl.h>
#include <unistd.h>

struct Listener final : QObject {
    QVector<int> events;
    bool eventFilter(QObject *,QEvent *event) override {
        if (event->type()==QEvent::KeyPress || event->type()==QEvent::KeyRelease) {
            const auto *key=static_cast<QKeyEvent *>(event);
            const int sign=event->type()==QEvent::KeyPress ? 1 : -1;
            events.append(sign*key->key());
            std::printf("qt_key=0x%x|pressed=%d|repeat=%d\n",key->key(),sign>0,key->isAutoRepeat());
            return true;
        }
        return false;
    }
};

static void sendKey(int fd, int key, int value) {
    input_event events[2]={};
    events[0].type=EV_KEY;events[0].code=key;events[0].value=value;
    events[1].type=EV_SYN;events[1].code=SYN_REPORT;
    if(write(fd,events,sizeof(events))!=sizeof(events))_exit(21);
}
int main(int argc,char **argv) {
    if(argc!=4)return 2;
    if(qgetenv("QT_QPA_PLATFORM")!="minimal")return 3;
    int minus=open(argv[1],O_RDWR|O_NONBLOCK|O_CLOEXEC);
    int plus=open(argv[2],O_RDWR|O_NONBLOCK|O_CLOEXEC);
    if(minus<0 || plus<0)return 4;
    QByteArray spec="/dev/fd/"+QByteArray::number(minus)+":/dev/fd/"+QByteArray::number(plus)+":keymap="+QByteArray(argv[3])+":grab=0:repeat-delay=0:repeat-rate=0:disable-zap";
    qputenv("QT_QPA_EVDEV_KEYBOARD_PARAMETERS",spec);
    QGuiApplication app(argc,argv);
    QWindow w;w.resize(40,40);w.show();w.requestActivate();
    Listener spy; app.installEventFilter(&spy);
    QTimer::singleShot(120,[=]() {sendKey(minus,KEY_VOLUMEDOWN,1);sendKey(minus,KEY_VOLUMEDOWN,0);});
    QTimer::singleShot(280,[=]() {sendKey(plus,KEY_VOLUMEUP,1);sendKey(plus,KEY_VOLUMEUP,0);});
    QTimer::singleShot(400,[=]() {sendKey(plus,KEY_POWER,1);sendKey(plus,KEY_POWER,0);});
    QTimer::singleShot(650,&app,&QGuiApplication::quit);
    app.exec();
    const QVector<int> expected{Qt::Key_VolumeDown,-Qt::Key_VolumeDown,Qt::Key_VolumeUp,-Qt::Key_VolumeUp};
    std::printf("qt_key_fixture_count=%d\n",spy.events.size());
    return spy.events==expected ? 0 : 5;
}
