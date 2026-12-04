#!/bin/sh
# Run in Lima after the two kbuild recipes, the PAL PCM and torch RPM builds.
set -eu
cd /var/lib/marble-hadk/build-peripherals-p1p2
s=$PWD/sources/device/peripherals
p=$PWD/pack/payload
k=5.10.245-gki-g992742f9cdcc
m=$p/lib/modules/$k/extra/marble
vendor=../android-source/vendor/xiaomi/marble
mkdir -p "$m"
find audio-kernel companions -name '*.ko' -exec install -m 0644 {} "$m" \;
put() { install -Dm 0644 "$1" "$p/$2"; }
exe() { install -Dm 0755 "$1" "$p/$2"; }
# Select the complete, archived handset SLPI image including both PD manifests.
(cd slpitest && sha256sum -c SHA256SUMS >/dev/null)
for f in slpitest/image/*; do put "$f" "lib/firmware/${f##*/}"; done
put "$vendor/proprietary/vendor/firmware/aw882xx_acf.bin" lib/firmware/aw882xx_acf.bin
for f in "$vendor"/proprietary/vendor/etc/acdbdata/ukee_mtp/*; do put "$f" "lib/firmware/acdbdata/ukee_mtp/${f##*/}"; done
# Keep the board's variant-specific NVM files with the original firmware names.
mkdir -p fw-image
mount -o loop,ro,nosuid,nodev,noexec "$vendor/radio/bluetooth.img" fw-image
trap 'umount fw-image' EXIT
for f in fw-image/image/hp*; do put "$f" "lib/firmware/qca/${f##*/}"; done
umount fw-image
trap - EXIT

put "$s/99-marble-peripherals.rules" etc/udev/rules.d/99-marble-peripherals.rules
put "$s/bluetooth/config/95-marble-peripherals.conf" etc/modules-load.d/95-marble-peripherals.conf
mkdir -p "$p/etc/modprobe.d"
{
    echo '# Explicit kmod requests follow the base CNSS and ADSP barrier.'
    for f in "$m"/*.ko; do name=${f##*/}; echo "blacklist ${name%.ko}"; done
    echo 'softdep swr_haptics_dlkm pre: qcom-hv-haptics pinctrl_lpi_dlkm wcd9xxx_dlkm'
} > "$p/etc/modprobe.d/95-marble-peripherals.conf"
cp -R sources/systemd/marble-peripherals/. "$p/etc/systemd/"
put "$s/audio/96-ukee.conf" usr/share/marble-peripherals/96-ukee.conf
test "$(git -C droid-hal-configs rev-parse HEAD)" = 9dbdf14a36c784df1e0a2c4bba09b5bfe4768d75
for f in x-maemo-route.table x-maemo-stream-restore.table x-maemo-sink-volume.table mainvolume-listening-time-notifier.conf; do
    put "droid-hal-configs/sparse/etc/pulse/$f" "etc/pulse/$f"
done
params=var/lib/nemo-pulseaudio-parameters
put "droid-hal-configs/sparse/$params/algs/mainvolume/ihf" "$params/algs/mainvolume/ihf"
put "$s/audio/marble.pa" etc/pulse/marble.pa
put "$s/audio/conf.d/95-marble.conf" etc/alsa/conf.d/95-marble.conf
u=usr/share/alsa/ucm2
put upstream-ucm.conf "$u/ucm.conf"
put upstream-generic.conf "$u/lib/generic.conf"
put "$s/audio/ucm2/Marble.conf" "$u/Marble/Marble.conf"
put "$s/audio/ucm2/Marble.conf" "$u/conf.d/ukee-mtp-snd-ca/ukee-mtp-snd-card.conf"
put "$s/audio/ucm2/HiFi.conf" "$u/Marble/HiFi.conf"
put libasound_module_pcm_marble_pal.so usr/lib64/alsa-lib/libasound_module_pcm_marble_pal.so
(cd pal && sha256sum -c SHA256SUMS >/dev/null)
for f in pal/lib/*.so; do put "$f" "usr/lib64/marble-audioreach/${f##*/}"; done
for f in card-defs.xml mixer_paths_ukee_mtp.xml resourcemanager_ukee_mtp.xml usecaseKvManager.xml; do put "inputs/$f" "etc/$f"; done
cc -Wall -Wextra -Werror -O2 $(pkg-config --cflags gio-2.0) "$s/audio/probe-ngfd.c" \
    $(pkg-config --libs gio-2.0) -o probe-ngfd
exe probe-ngfd usr/libexec/marble/probe-ngfd
exe pal/bin/probe-audioreach-acdb usr/libexec/marble/probe-audioreach-acdb
exe "$s/audio/probe-ukee-audioreach-graphs.sh" usr/libexec/marble/probe-ukee-audioreach-graphs.sh

put "$s/nfc/config/pn54x.conf" etc/nfcd/plugins/pn54x.conf
put "$s/nfc/marble-libncicore.conf" etc/libncicore.conf
put ../marble-native-nfc/nfcd-pn54x-plugin/build/release/pn54x.so usr/lib64/nfcd/plugins/pn54x.so
put ../marble-native-nfc/libncicore/build/release/libncicore.so.1.2.0 usr/lib64/marble-nfc/libncicore.so.1
exe "$s/torch/probe-native-torch.sh" usr/libexec/marble/probe-native-torch.sh
exe "$s/sensors/start-slpi.sh" usr/libexec/marble/start-slpi
put "$s/sensors/config/95-marble.conf" etc/sensorfw/sensord.conf.d/95-marble.conf
put "$s/sensors/marble-qt-sensors.conf" etc/xdg/QtProject/Sensors.conf
for f in inputs/sensor-latest/*.so; do put "$f" "usr/lib64/marble-sensorfw/${f##*/}"; done
exe inputs/sensor-latest/probe-sensorfw-bus usr/libexec/marble/probe-sensorfw-bus
for f in libssc.so.1 libqmi-glib.so.5 libqrtr-glib.so.0 libprotobuf-c.so.1 libmbim-glib.so.4; do
    put "ssctest/lib/$f" "usr/lib64/marble-ssc/$f"
done
exe ssctest/ssc-accelerometer-uinput usr/libexec/marble/ssc-accelerometer-uinput
exe ssctest/ssccli usr/libexec/marble/ssccli
exe ssctest/mapper/bin/qrtr-lookup usr/libexec/marble/qrtr-lookup
put ssctest/mapper/lib/libqrtr.so.1 usr/lib64/marble-ssc/libqrtr.so.1
cp "$s/install-peripherals-p1p2.sh" pack/
(cd base && find lib/modules -name '*.ko' | LC_ALL=C sort | xargs sha256sum
 sha256sum lib/firmware/adsp2.* lib/firmware/adspr.jsn lib/firmware/adspua.jsn) > pack/BASE-SHA256SUMS
(cd pack && find payload rpms -type f | LC_ALL=C sort | xargs sha256sum && sha256sum install-peripherals-p1p2.sh BASE-SHA256SUMS) > pack/SHA256SUMS
