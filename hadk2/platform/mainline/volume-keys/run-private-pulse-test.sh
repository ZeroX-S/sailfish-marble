set -eu
d=$(mktemp -d /run/marble-voltest.XXXXXXXX)
trap 'rm -rf "$d"' EXIT
tar -C "$d" -xf "$PROBE"
mkdir "$d/run"
chown -R defaultuser:defaultuser "$d"
chmod 0700 "$d" "$d/run"
old=$(pidof pulseaudio)
cd "$d"
/usr/libexec/marble-official/busybox timeout -k 1 17 runuser -u defaultuser -- env -i PATH=/usr/bin:/usr/sbin:/bin:/sbin HOME="$d" XDG_RUNTIME_DIR="$d/run" LC_ALL=C dbus-run-session -- /bin/sh ./test-pulse.sh
[ "$(pidof pulseaudio)" = "$old" ]
echo 'real_audio_daemon_unchanged=1'
