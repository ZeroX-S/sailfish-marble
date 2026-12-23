"""Apply to a fresh checkout of SensorFW 0.15.3 (d4a92ec)."""
from pathlib import Path

def edit(f, replacements):
    path=Path('sensors/alssensor')/f
    text=path.read_text()
    for old,new in replacements:
        if text.count(old)!=1:
            raise ValueError(f'unexpected source at {path}: {old!r}')
        text=text.replace(old,new)
    path.write_text(text)

edit('alssensor.h', [
    ('#include <QObject>', '#include <QObject>\n#include <QMutex>'),
    ('Unsigned lux() const { return previousValue_; }',
     'Unsigned lux() const { QMutexLocker lock(&readingLock_); return previousValue_; }'),
    ('TimedUnsigned                 previousValue_;',
     'mutable QMutex                readingLock_;\n    TimedUnsigned                 previousValue_;\n    bool                          initialReadingPending_ = true;')
])
edit('alssensor.cpp', [
    ('    if (AbstractSensorChannel::start()) {',
     '''    {
        QMutexLocker lock(&readingLock_);
        initialReadingPending_ = true;
    }
    if (AbstractSensorChannel::start()) {'''),
    ('''    if (value.value_ != previousValue_.value_) {
        previousValue_.value_ = value.value_;

        writeToClients((const void*)(&value), sizeof(value));
    }''',
     '''    // The Binder fallback has no sample timestamp. Zero lux, however,
    // is a valid first sample. The D-Bus value and time must be one snapshot.
    bool publish;
    {
        QMutexLocker lock(&readingLock_);
        if (!value.timestamp_ || value.timestamp_ <= previousValue_.timestamp_)
            return;
        publish = initialReadingPending_ || value.value_ != previousValue_.value_;
        initialReadingPending_ = false;
        previousValue_ = value;
    }
    if (publish)
        writeToClients((const void*)(&value), sizeof(value));''')
])
