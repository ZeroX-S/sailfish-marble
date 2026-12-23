#!/usr/bin/env python3
"""Keep the last timestamp across subscriptions. Hide snapshots during inactivity."""
import hashlib,sys,subprocess,tarfile,os
from pathlib import Path
from headers import check,digest
here=Path(__file__).resolve().parent
def update(directory,name,original,replacement):
    path=directory/'sensors/alssensor'/name
    src=path.read_text()
    check(src.count(original)==1,(name,original))
    path.write_text(src.replace(original,replacement))
def materialize(d,directory):
    archive=d.parent/'adaptation-rc1-20261218/als/sensorfw.tar'
    check(digest(archive)=='dd005b26c8dc30d9aab45b4cb75d9f425a4b0d073861d9d3f953575c01f52d16','SensorFW source')
    directory.mkdir()
    with tarfile.open(archive) as t:
        for info in t:
            if not info.isreg() or not info.name.startswith('sensors/alssensor/') or not info.name.endswith(('.h','.cpp')):continue
            check(len(Path(info.name).parts)==3 and '..' not in info.name,'source path')
            path=directory/info.name
            path.parent.mkdir(exist_ok=True,parents=True)
            path.write_bytes(t.extractfile(info).read())
    subprocess.run([sys.executable,'-B',here.parent/'fix-channel.py'],cwd=directory,check=True)
    update(directory,'alssensor.h','return previousValue_;','return subscribed_ ? previousValue_ : TimedUnsigned(0, 0);')
    update(directory,'alssensor.h','bool                          initialReadingPending_ = true;',
           '''bool                          initialReadingPending_ = true;
    bool                          subscribed_ = false;
    quint64                       lastStamp_ = 0;''')
    update(directory,'alssensor.cpp','''    {
        QMutexLocker lock(&readingLock_);
        initialReadingPending_ = true;
    }
    if (AbstractSensorChannel::start()) {''','''    const bool first = AbstractSensorChannel::start();
    {
        QMutexLocker lock(&readingLock_);
        if (first) {
            // No value is cached until a new event is available in this run.
            previousValue_ = TimedUnsigned(0, 0);
            subscribed_ = true;
        }
        initialReadingPending_ = true;
    }
    if (first) {''')
    update(directory,'alssensor.cpp','''    if (AbstractSensorChannel::stop()) {
        alsAdaptor_->stopSensor();''','''    if (AbstractSensorChannel::stop()) {
        {
            QMutexLocker lock(&readingLock_);
            subscribed_ = false;
            previousValue_ = TimedUnsigned(0, 0);
        }
        alsAdaptor_->stopSensor();''')
    update(directory,'alssensor.cpp','''        if (!value.timestamp_ || value.timestamp_ <= previousValue_.timestamp_)
            return;''','''        if (!subscribed_ || !value.timestamp_ || value.timestamp_ <= lastStamp_)
            return;
        lastStamp_ = value.timestamp_;''')
