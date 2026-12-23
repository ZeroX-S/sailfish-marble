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
rpm -V adaptation-marble-halium-fingerprint sailfish-fpd sailfish-fpd-slave-binder jolla-devicelock-daemon-encsfa nemo-qml-plugin-devicelock
ghost_result=0
ghost_check=$(rpm -V jolla-devicelock-plugin-encsfa) || ghost_result=$?
if [ "$ghost_result" -eq 0 ];then
 [ -z "$ghost_check" ]
elif [ "$ghost_result" -eq 1 ] && [ "$ghost_check" = '......G..  g /usr/lib64/qt5/plugins/devicelock/encpartition' ];then
 # The stock %ghost selector is generated as a link to the active encsfa backend.
 [ -L /usr/lib64/qt5/plugins/devicelock/encpartition ]
 [ "$(readlink /usr/lib64/qt5/plugins/devicelock/encpartition)" = encsfa ]
 [ "$(stat -c '%u:%g' /usr/lib64/qt5/plugins/devicelock/encpartition)" = 0:0 ]
 [ "$(rpm -q --qf '[%{FILENAMES} %{FILEFLAGS}\n]' jolla-devicelock-plugin-encsfa | awk '$1=="/usr/lib64/qt5/plugins/devicelock/encpartition" {print $2}')" = 64 ]
 printf 'fingerprint_package_runtime_exception=stock-ghost-encpartition-selector|target=encsfa|group=root\n'
else
 printf '%s\n' "$ghost_check";exit 1
fi
printf 'fingerprint_readiness=ready|backend_and_user_access=verified|template_enumeration=0|enrollment=0|matching=0|PIN_changes=0|physical_acceptance=pending-user\n'
