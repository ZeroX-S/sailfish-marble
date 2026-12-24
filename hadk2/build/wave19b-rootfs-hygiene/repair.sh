#!/bin/sh
set -eu
export LC_ALL=C
umask 077
if pgrep -x zypper >/dev/null || pgrep -x packagekitd >/dev/null; then
    echo "Package manager busy" >&2
    exit 1
fi
snapshot=/tmp/wave19b-pre-stat.txt
(set -C; : > "$snapshot")
root_device=$(stat -c '%d' /)
shared='/ /usr /usr/lib /usr/lib/systemd /usr/lib/systemd/system /usr/libexec /usr/share /usr/share/licenses'
cache='/var/cache/zypp/packages/jolla /var/cache/zypp/packages/jolla/non-oss /var/cache/zypp/packages/jolla/non-oss/noarch /var/cache/zypp/packages/jolla/oss /var/cache/zypp/packages/jolla/oss/aarch64 /var/cache/zypp/packages/jolla/oss/noarch'
sidecars='/etc/mce/._91-marble-dt2w.conf /etc/mce/._91-marble-dt2w.ini /etc/modprobe.d/._90-marble-ir-quarantine.conf'
configs='/etc/mce/91-marble-dt2w.conf /etc/mce/91-marble-dt2w.ini /etc/modprobe.d/90-marble-ir-quarantine.conf'
archives='/var/lib/adaptation-marble-halium-camera-ui/wave11g/jolla-camera-1.3.19-1.13.1.jolla.aarch64.rpm
/var/lib/adaptation-marble-halium-camera-ui/wave11g/jolla-camera-1.3.19-1.13.1.jolla.marble2.aarch64.rpm
/var/lib/adaptation-marble-halium-power/wave11h/adaptation-marble-halium-battery-0.1-56.1.aarch64.rpm
/var/lib/adaptation-marble-halium-power/wave11h/adaptation-marble-halium-battery-0.1-56.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-audio-0.1-55.2.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-battery-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-bluetooth-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-camera-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-devmode-0.1-55.1.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-hwc2-session-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-ims-0.1-55.1.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-modem-0.1-55.2.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-nfc-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-physical-radio-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-pulseaudio-dbus-0.1-54.1.noarch.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-sensors-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-torch-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-vibrator-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-wlan-station-0.2-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXJqeDc2/rpm/adaptation-marble-halium-wlan-uplink-0.1-55.noarch.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-audio-0.1-55.2.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-battery-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-bluetooth-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-camera-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-devmode-0.1-55.1.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-hwc2-session-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-ims-0.1-55.1.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-modem-0.1-55.2.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-nfc-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-physical-radio-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-pulseaudio-dbus-0.1-54.1.noarch.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-sensors-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-torch-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-vibrator-0.1-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-wlan-station-0.2-55.aarch64.rpm
/var/lib/marble-halium/r56-slot-a-recovery.XXSwEJXP/rpm/adaptation-marble-halium-wlan-uplink-0.1-55.noarch.rpm'
check() {
    p=$1
    object=$2
    expected=$3
    [ ! -L "$p" ]
    if [ "$object" = directory ]; then [ -d "$p" ]; else [ -f "$p" ]; fi
    [ "$(readlink -f "$p")" = "$p" ]
    [ "$(stat -c '%d:%a:%u:%g' "$p")" = "$root_device:$expected" ]
    stat -c '%a %u:%g %F %y %n' "$p" >> "$snapshot"
}

for p in $shared; do check "$p" directory 755:501:20; done
for p in $cache; do check "$p" directory 755:501:50; done
for p in $archives; do check "$p" file 644:501:20; done
for p in $configs; do check "$p" file 644:0:0; done
rpm -q filesystem >/dev/null
for p in $sidecars; do
    check "$p" file 644:501:20
    [ "$(od -An -tx1 -N4 "$p" | tr -d '[:space:]')" = 00051607 ]
    if owner=$(rpm -qf "$p" 2>&1); then exit 1; fi
    [ "$owner" = "file $p is not owned by any package" ]
done
for p in /usr/share/marble-voice /usr/share/marble-voice/routes /usr/share/marble-voice/routes/earpiece.bin /usr/share/marble-voice/routes/headset.bin /usr/share/marble-voice/routes/speaker.bin /usr/share/licenses/marble-fingerprint; do
    [ "$(readlink -f "$p")" = "$p" ]
    [ "$(stat -c '%d' "$p")" = "$root_device" ]
    stat -c '%a %u:%g %F %y %n' "$p" >> "$snapshot"
done
before=$(sha256sum $archives $configs)
if pgrep -x zypper >/dev/null || pgrep -x packagekitd >/dev/null; then
    echo "Package manager busy" >&2
    exit 1
fi
chown 0:0 $shared $cache $archives
rm -f -- $sidecars
[ "$before" = "$(sha256sum $archives $configs)" ]
for p in $shared $cache; do [ "$(stat -c '%a %u:%g' "$p")" = '755 0:0' ]; done
for p in $archives $configs; do [ "$(stat -c '%a %u:%g' "$p")" = '644 0:0' ]; done
for p in $sidecars; do [ ! -e "$p" ] && [ ! -L "$p" ] || exit 1; done
stat -c '%a %u:%g %n' $shared $configs
printf 'LIVE_REPAIR=pass|stock_dirs=8|removed_sidecars=3|hashed_retained_rpms=36|cache_dirs=6|unchanged_configs=3\n'
