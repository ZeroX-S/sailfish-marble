#!/bin/sh
# Read-only readiness gate. Never enumerates templates or starts enrollment.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u)" = 0 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
[ -c /dev/goodix_fp ]
for unit in marble-fp-hal.service sailfish-fpd.service;do
 systemctl is-active --quiet "$unit"
 printf 'fingerprint_readiness_unit=%s|state=active|restarts=' "$unit"
 systemctl show "$unit" -p NRestarts --value
done
state=$(busctl --system --auto-start=no --timeout=3 call org.sailfishos.fingerprint1 /org/sailfishos/fingerprint1 org.sailfishos.fingerprint1 GetState)
[ "$state" = 's "FPSTATE_IDLE"' ]
printf 'fingerprint_readiness_state=idle\n'
state_user=$(runuser -u defaultuser -- busctl --system --auto-start=no --timeout=3 call org.sailfishos.fingerprint1 /org/sailfishos/fingerprint1 org.sailfishos.fingerprint1 GetState)
[ "$state_user" = 's "FPSTATE_IDLE"' ]
printf 'fingerprint_readiness_user_access=pass|uid=100000\n'
feature_result=0
/usr/bin/ssu-sysinfo --has-hw-feature=Feature_FingerprintSensor || feature_result=$?
printf 'fingerprint_hardware_feature_exit=%s\n' "$feature_result"
[ "$feature_result" -eq 0 ]
for path in /usr/share/jolla-settings/entries/devicelock.json /usr/share/jolla-settings/pages/devicelock/FingerSettingsPage.qml /usr/lib64/qt5/qml/com/jolla/settings/system/FingerEnrollmentPage.qml /usr/lib64/libnemodevicelock.so.0;do
 [ -e "$path" ]
 rpm -qf "$path"
done
rpm -V adaptation-marble-halium-fingerprint sailfish-fpd sailfish-fpd-slave-binder sailfish-devicelock-fpd sailfish-devicelock-libs nemo-qml-plugin-devicelock
systemctl is-active --quiet sailfish-devicelock-encsfa-fpd.service
[ "$(systemctl show --value -p Id nemo-devicelock.service)" = sailfish-devicelock-encsfa-fpd.service ]
[ -L /usr/lib64/qt5/plugins/devicelock/encpartition ]
[ "$(readlink /usr/lib64/qt5/plugins/devicelock/encpartition)" = encsfa-fpd ]
has_sensor=$(runuser -u defaultuser -- dbus-send --address=unix:path=/run/nemo-devicelock/socket --print-reply --dest=org.nemomobile.devicelock /fingerprint/sensor org.freedesktop.DBus.Properties.Get string:org.nemomobile.devicelock.Fingerprint.Sensor string:HasSensor)
printf '%s\n' "$has_sensor" | grep -Fq 'boolean true'
printf 'fingerprint_devicelock_sensor=true|provider=encsfa-fpd\n'
printf 'fingerprint_readiness=ready|backend_and_user_access=verified|template_enumeration=0|enrollment=0|matching=0|PIN_changes=0|physical_acceptance=pending-user\n'
