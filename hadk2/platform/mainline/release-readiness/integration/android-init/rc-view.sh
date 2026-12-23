#!/bin/sh
# Stage exact Android init rule inputs. Do not read service data, partitions,
# account files or Android process environments.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
root=/run/marble-halium/root
for rel in system/bin/on-post-data.sh vendor/etc/init/android.hardware.boot@1.2-service.rc vendor/etc/init/ipacm.rc vendor/etc/init/android.hardware.sensors@2.1-service-multihal.rc vendor/etc/init/android.hardware.gnss-aidl-service-qti.rc vendor/etc/init/android.hardware.audio.service_64.rc vendor/etc/init/vendor.qti.camera.provider@2.7-service_64.rc system/etc/init/hw/init.rc system/etc/init/init.halium.rc system/etc/init/init.disabled.rc;do
 f=$root/$rel
 [ -f "$f" ] && [ ! -L "$f" ] || exit 72
 [ "$(stat -c %s "$f")" -lt 100000 ]
 echo "rc=$rel|$(stat -c %u:%g:%a:%s "$f")|$(sha256sum "$f"|cut -c1-64)"
 base64 "$f"
 echo "rc_end=$rel"
done
for rel in /run/marble-halium/android.conf /etc/marble-halium/codec2-software/android.conf;do
 echo "config=$rel"
 base64 "$rel"
 echo "config_end=$rel"
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
