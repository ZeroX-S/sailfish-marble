// SPDX-License-Identifier: MIT
// Non-visual verification client. Discard any cached reading from an older subscription.
#include <QtCore/QCoreApplication>
#include <QtCore/QTimer>
#include <QtSensors/QLightSensor>
#include <QtSensors/QAmbientLightSensor>
#include <cstdio>
#include <unistd.h>
#include <time.h>
static quint64 stamp()
{
    timespec t;
    clock_gettime(CLOCK_MONOTONIC,&t);
    return quint64(t.tv_sec)*1000000+t.tv_nsec/1000;
}
int main(int argc,char **argv)
{
    if (getuid()!=100000 || argc!=2) return 2;
    QCoreApplication app(argc,argv);
    QLightSensor sensor;
    QAmbientLightSensor ambient;
    unsigned fresh=0,changes=0,old=0;
    quint64 start=stamp(), last=0, lastAmbient=0;
    int ms=QByteArray(argv[1]).toInt();
    if (ms<500 || ms>12000) return 3;
    setvbuf(stdout,nullptr,_IOLBF,0);
    if (!sensor.connectToBackend() || sensor.identifier()!="sensorfw.lightsensor" ||
        !ambient.connectToBackend() || ambient.identifier()!="sensorfw.als")return 4;
    QObject::connect(&sensor,&QSensor::readingChanged,&app,[&](){
        auto *r=sensor.reading();
        if (!r || r->timestamp()<start || r->timestamp()<=last) { ++old; return; }
        last=r->timestamp();
        ++fresh;
        std::printf("qt_lux=%u|t=%llu|level=%.0f\n",fresh,(unsigned long long)last,double(r->lux()));
    });
    QObject::connect(&ambient,&QSensor::readingChanged,&app,[&](){
        auto *r=ambient.reading();
        if (!r || r->timestamp()<start || r->timestamp()<=lastAmbient) { ++old;return; }
        lastAmbient=r->timestamp();
        ++changes;
        std::printf("qt_ambient=%u|t=%llu|level=%d\n",changes,(unsigned long long)lastAmbient,int(r->lightLevel()));
    });
    std::printf("qt_begin=%llu|uid=%d|sensors=2\n",(unsigned long long)start,int(getuid()));
    if (!sensor.start() || !ambient.start())return 5;
    QTimer::singleShot(ms,&app,&QCoreApplication::quit);
    app.exec();
    ambient.stop();
    sensor.stop();
    std::printf("qt_end=%llu|light=%u|ambient=%u|ignored=%u|active=%d,%d\n",
        (unsigned long long)stamp(),fresh,changes,old,sensor.isActive(),ambient.isActive());
    return sensor.isActive()||ambient.isActive()?6:0;
}
