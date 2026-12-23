// SPDX-License-Identifier: MIT
// Bounded, non-visual check. Emit only counts/timestamp deltas, never samples.
#include <QtCore/QCoreApplication>
#include <QtCore/QTimer>
#include <QtSensors/qsensor.h>
#include <cstdio>
#include <unistd.h>
#include <array>
#include <memory>
struct Sensor {
    const char *name, *backend;
    std::unique_ptr<QSensor> instance;
    bool catalog=false, matched=false, started=false;
    quint64 first=0,last=0;
    unsigned callbacks=0,inc=0;
    Sensor(const char *name, const char *backend):name(name),backend(backend){}
};
int main(int argc,char **argv) {
    if (!getuid()) return 2;
    QCoreApplication app(argc,argv);
    std::array<Sensor,8> sensors={{
        {"QAccelerometer","sensorfw.accelerometer"}, {"QGyroscope","sensorfw.gyroscope"},
        {"QMagnetometer","sensorfw.magnetometer"}, {"QCompass","sensorfw.compass"},
        {"QLightSensor","sensorfw.lightsensor"}, {"QAmbientLightSensor","sensorfw.als"},
        {"QProximitySensor","sensorfw.proximitysensor"}, {"QOrientationSensor","sensorfw.orientationsensor"}
    }};
    for (Sensor &s : sensors) {
        s.catalog=QSensor::sensorsForType(s.name).contains(s.backend);
        s.instance.reset(new QSensor(s.name));
        s.matched=s.instance->connectToBackend() && s.instance->identifier()==s.backend;
        if(!s.matched) continue;
        QObject::connect(s.instance.get(),&QSensor::readingChanged,&app,[&s]{
            ++s.callbacks;
            auto *reading=s.instance->reading();
            if(!reading || reading->timestamp()<=s.last) return;
            s.last=reading->timestamp(); if(!s.first)s.first=s.last;
            ++s.inc;
        });
        s.started=s.instance->start();
    }
    QTimer::singleShot(6000,&app,&QCoreApplication::quit);
    app.exec();
    for(auto &s:sensors) {
        if(s.started)s.instance->stop();
        std::printf("sensor|%s|backend=%s|catalog=%d|matched=%d|started=%d|callbacks=%u|increasing=%u|span=%llu|active_after=%d\n",
            s.name,s.backend,s.catalog,s.matched,s.started,s.callbacks,s.inc,
            static_cast<unsigned long long>(s.last-s.first),s.instance->isActive());
    }
    return 0;
}
