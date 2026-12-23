// SPDX-License-Identifier: LGPL-2.1-only
#include "marblelight.h"
#include "sensormanager.h"
#include "datatypes/utils.h"
#include <QFileInfo>

void MarbleLightPlugin::Register(Loader&)
{
    SensorManager::instance().registerDeviceAdaptor<MarbleAmbientLight>("alsadaptor");
}

MarbleAmbientLight::MarbleAmbientLight(const QString& instance) : DeviceAdaptor(instance)
{
    setAdaptedSensor("als","Marble SSC ambient light",&buffer);
    setDescription("Marble SSC ambient light");
    introduceAvailableDataRange(DataRange(0,1000000,1));
    introduceAvailableInterval(DataRange(0,0,0)); // change events, no polling
    if (SensorManager::instance().MCEWatcher())
        suspended=!SensorManager::instance().MCEWatcher()->displayEnabled();
    first.setSingleShot(true);
    reconnect.setSingleShot(true);
    socket.setReadBufferSize(1024);
    connect(&socket,&QLocalSocket::readyRead,this,&MarbleAmbientLight::receive);
    connect(&socket,&QLocalSocket::disconnected,this,[this](){ endSource(true); });
    connect(&socket,static_cast<void(QLocalSocket::*)(QLocalSocket::LocalSocketError)>(&QLocalSocket::error),
            this,[this](QLocalSocket::LocalSocketError){ endSource(true); });
    connect(&first,&QTimer::timeout,this,[this](){ endSource(true); });
    connect(&reconnect,&QTimer::timeout,this,&MarbleAmbientLight::connectSource);
}

MarbleAmbientLight::~MarbleAmbientLight()
{
    stopSensor();
    socket.disconnect(this);
}

void MarbleAmbientLight::update()
{
    const bool run=requested && (!suspended || deviceStandbyOverride());
    auto *entry=getAdaptedSensor();
    if (run==entry->isRunning()) return;
    entry->setIsRunning(run);
    if (run) {
        entry->addReference();
        attempts=0;
        connectSource();
    } else {
        entry->removeReference();
        reconnect.stop();
        endSource(false);
    }
}

bool MarbleAmbientLight::startSensor() { requested=true; update(); return true; }
void MarbleAmbientLight::stopSensor() { requested=false; update(); }
bool MarbleAmbientLight::standby() { suspended=true; update(); return true; }
bool MarbleAmbientLight::resume()
{
    auto *watcher=SensorManager::instance().MCEWatcher();
    suspended=watcher && !watcher->displayEnabled();
    update();
    return true;
}

void MarbleAmbientLight::connectSource()
{
    if (active || !getAdaptedSensor()->isRunning()) return;
    active=true;
    opened=Utils::getTimeStamp();
    previous=0;
    first.start(8000);
    socket.connectToServer("/run/marble-als/light.sock",QIODevice::ReadOnly);
}

void MarbleAmbientLight::endSource(bool retry)
{
    if (!active) return;
    active=false;
    first.stop();
    socket.abort();
    if (retry && getAdaptedSensor()->isRunning() && attempts<3) {
        reconnect.start(500 << attempts);
        ++attempts;
    }
}

void MarbleAmbientLight::receive()
{
    while (active && socket.canReadLine()) {
        QByteArray row=socket.readLine(65);
        if (row.size()>63 || !row.endsWith('\n')) { endSource(true);return; }
        row.chop(1);
        const int sep=row.indexOf(' ');
        if (sep<1 || sep!=row.lastIndexOf(' ')) continue;
        bool tOK=false, vOK=false;
        quint64 t=row.left(sep).toULongLong(&tOK);
        unsigned lux=row.mid(sep+1).toUInt(&vOK);
        quint64 now=Utils::getTimeStamp();
        if (!tOK || !vOK || t==0 || t<opened || t<=previous || t>now ||
            now-t>5000000 || lux>1000000 || row!=QByteArray::number(t)+' '+QByteArray::number(lux))
            continue;
        first.stop();
        previous=t;
        *buffer.nextSlot()=TimedUnsigned(t,lux);
        buffer.commit();
        buffer.wakeUpReaders();
    }
    if (active && socket.bytesAvailable()>=64 && !socket.canReadLine()) endSource(true);
}
