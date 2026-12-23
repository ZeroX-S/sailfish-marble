// Probe the default QtSensors backend and its readback as an application user.
#include <QtCore/QByteArray>
#include <QtCore/QCoreApplication>
#include <QtCore/QEventLoop>
#include <QtCore/QList>
#include <QtCore/QTimer>
#include <QtSensors/qsensor.h>

#include <cstdio>
#include <cstring>
#include <unistd.h>

struct SensorSpec {
    const char *type;
    const char *backend;
    unsigned int minimumSamples;
};

static const SensorSpec sensors[] = {
    {"QAccelerometer", "sensorfw.accelerometer", 2},
    {"QGyroscope", "sensorfw.gyroscope", 2},
    {"QMagnetometer", "sensorfw.magnetometer", 2},
    {"QCompass", "sensorfw.compass", 1},
    {"QLightSensor", "sensorfw.lightsensor", 1},
    {"QAmbientLightSensor", "sensorfw.als", 1},
    {"QProximitySensor", "sensorfw.proximitysensor", 1},
    {"QOrientationSensor", "sensorfw.orientationsensor", 1},
};

static unsigned int readSensor(const SensorSpec &spec)
{
    QSensor sensor(spec.type);
    // The normal default choice is the gate. Selecting the expected backend here
    // would hide a misconfigured Qt default.
    if (!sensor.connectToBackend() || sensor.identifier() != spec.backend) {
        std::printf("marble_qtsensors=blocked|type=%s|reason=wrong-default-backend\n", spec.type);
        return 0;
    }

    QEventLoop loop;
    QTimer deadline;
    deadline.setSingleShot(true);
    QObject::connect(&deadline, &QTimer::timeout, &loop, &QEventLoop::quit);

    unsigned int samples = 0;
    quint64 previous = 0;
    QObject::connect(&sensor, &QSensor::readingChanged, &loop, [&] {
        const QSensorReading *reading = sensor.reading();
        if (!reading || reading->timestamp() <= previous || !reading->valueCount())
            return;
        previous = reading->timestamp();
        ++samples;
        if (samples >= spec.minimumSamples)
            loop.quit();
    });
    if (!sensor.start()) {
        std::printf("marble_qtsensors=blocked|type=%s|reason=backend-start\n", spec.type);
        return 0;
    }
    if (samples < spec.minimumSamples) {
        deadline.start(4000);
        loop.exec();
    }
    sensor.stop();

    const bool ready = samples >= spec.minimumSamples;
    std::printf("marble_qtsensors=%s|type=%s|backend=%s|samples=%u|scope=qt-readback\n",
                ready ? "ready" : "blocked", spec.type, spec.backend, samples);
    return samples;
}

int main(int argc, char **argv)
{
    if (argc != 2 || (std::strcmp(argv[1], "--catalog-only") && std::strcmp(argv[1], "--read"))) {
        std::fprintf(stderr, "usage: %s --catalog-only|--read\n", argv[0]);
        return 2;
    }
    const bool onlyCatalog = !std::strcmp(argv[1], "--catalog-only");
    if (!onlyCatalog && getuid() == 0) {
        std::puts("marble_qtsensors=blocked|reason=application-user-required");
        return 1;
    }

    QCoreApplication app(argc, argv);
    unsigned int passed = 0;
    for (const SensorSpec &spec : sensors) {
        if (onlyCatalog) {
            const bool available = QSensor::sensorsForType(spec.type).contains(spec.backend);
            std::printf("marble_qtsensors=%s|type=%s|backend=%s|scope=plugin-catalog\n",
                        available ? "ready" : "blocked", spec.type, spec.backend);
            if (available)
                ++passed;
        } else if (readSensor(spec) >= spec.minimumSamples) {
            ++passed;
        }
        std::fflush(stdout);
    }
    const unsigned int total = sizeof(sensors) / sizeof(sensors[0]);
    std::printf("marble_qtsensors_check=%s|scope=%s|passed=%u|total=%u\n",
                passed == total ? "ready" : "blocked",
                onlyCatalog ? "plugin-catalog" : "qt-readback", passed, total);
    return passed == total ? 0 : 1;
}
