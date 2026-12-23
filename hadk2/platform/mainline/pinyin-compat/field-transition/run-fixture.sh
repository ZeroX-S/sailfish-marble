#!/bin/sh
# Only the synthetic editor is visible to this process. No session D-Bus,
# Wayland, key events, keyboard restart, network request or home directory.
set -eu
d=$(mktemp -d /run/marble-field-test.XXXXXXXX)
trap 'rm -rf -- "$d"' EXIT
tar -xf "$PROBE" -C "$d"
chmod 0700 "$d/check-fields"
chown -R defaultuser:defaultuser "$d"
set --
if [ -d "$d/handlers" ];then set -- "$d/handlers";fi
rc=0
/usr/libexec/marble-official/busybox timeout -k 1 12 runuser -u defaultuser -- env -i HOME="$d" XDG_RUNTIME_DIR="$d" PATH=/usr/bin:/bin LC_ALL=C QT_QPA_PLATFORM=minimal QSG_RENDER_LOOP=basic QT_IM_MODULE=compose QML_DISABLE_DISK_CACHE=1 "$d/check-fields" "$@" || rc=$?
echo "field_fixture_exit=$rc"
rpm -V adaptation-marble-pinyin-compat jolla-keyboard jolla-keyboard-keypad jolla-keyboard-layout-chinese
exit "$rc"
