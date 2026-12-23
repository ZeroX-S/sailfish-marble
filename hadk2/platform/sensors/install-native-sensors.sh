#!/usr/bin/env bash
set -euo pipefail

[[ $# -eq 3 ]]
platform=$(cd "$(dirname "$0")" && pwd)
slpi=$(realpath "$1")
ssc=$(realpath "$2")
root=$(realpath "$3")
test "$root" != /
grep -Fxq ID=sailfishos "$root/etc/sailfish-release"
(cd "$slpi" && sha256sum -c SHA256SUMS)
(cd "$ssc" && sha256sum -c SHA256SUMS)
cmp "$slpi/kernel.release" "$ssc/kernel.release"
test -x "$slpi/probe-native-slpi.sh"
test -x "$ssc/probe-native-ssc.sh"
test -x "$root/usr/sbin/sensorfwd"
test ! -e "$root/marble-native-slpi"
test ! -e "$root/marble-native-ssc"
cp -a "$slpi" "$root/marble-native-slpi"
cp -a "$ssc" "$root/marble-native-ssc"
install -Dm 0644 "$platform/marble-native-sensors.service" "$root/etc/systemd/system/marble-native-sensors.service"
install -Dm 0755 "$platform/netboot-native-sensors.sh" "$root/usr/local/libexec/marble-native-sensors"
install -Dm 0644 "$platform/marble-qt-sensors.conf" "$root/etc/xdg/QtProject/Sensors.conf"
