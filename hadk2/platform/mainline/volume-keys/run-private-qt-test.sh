set -eu
d=$(mktemp -d /run/marble-qt-input.XXXXXXXX)
trap 'rm -rf "$d"' EXIT
tar -C "$d" -xf "$PROBE"
[ -e /dev/fd ] || { printf 'no_devfd\n'; exit 2; }
mkfifo "$d/down" "$d/up"
chmod 0700 "$d"
chown -R defaultuser:defaultuser "$d"
/usr/libexec/marble-official/busybox timeout -k 1 8 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin HOME="$d" XDG_RUNTIME_DIR="$d" LC_ALL=C QT_QPA_PLATFORM=minimal QT_QPA_GENERIC_PLUGINS=evdevkeyboard QT_LOGGING_RULES='qt.qpa.input=true;qt.qpa.input.keymap=true' "$d/qt-key-fixture" "$d/down" "$d/up" "$d/volume.qmap"
