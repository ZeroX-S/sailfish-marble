// SPDX-License-Identifier: LGPL-2.1-only
#pragma once
#include "plugin.h"
#include "deviceadaptor.h"
#include "deviceadaptorringbuffer.h"
#include "datatypes/timedunsigned.h"
#include <QLocalSocket>
#include <QTimer>

class MarbleAmbientLight : public DeviceAdaptor {
    Q_OBJECT
public:
    static DeviceAdaptor *factoryMethod(const QString& id) { return new MarbleAmbientLight(id); }
    explicit MarbleAmbientLight(const QString& id);
    ~MarbleAmbientLight() override;
    void init() override {}
    bool startAdaptor() override { return isValid(); }
    void stopAdaptor() override { stopSensor(); }
    bool startSensor() override;
    void stopSensor() override;
    bool standby() override;
    bool resume() override;
private:
    void update();
    void connectSource();
    void endSource(bool retry);
    void receive();
    DeviceAdaptorRingBuffer<TimedUnsigned> buffer{1};
    QLocalSocket socket;
    QTimer first, reconnect;
    bool requested=false, suspended=false, active=false;
    quint64 opened=0, previous=0;
    unsigned attempts=0;
};
class MarbleLightPlugin : public Plugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "com.nokia.SensorService.Plugin/1.0")
private:
    void Register(class Loader&) override;
};
