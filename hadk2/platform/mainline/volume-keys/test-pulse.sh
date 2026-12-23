#!/bin/sh
# Only inside a private user runtime and separate D-Bus session. No hardware modules.
set -eu
ulimit -c 0
d=$PWD
case "$d" in /run/marble-voltest.????????) ;; *) exit 3;;esac
[ "$HOME" = "$d" ] && [ "$XDG_RUNTIME_DIR" = "$d/run" ] || exit 3
[ "$(id -u)" = 100000 ]
export PULSE_RUNTIME_PATH="$d/run/pulse" PULSE_STATE_PATH="$d/state" XDG_CONFIG_HOME="$d/config"
mkdir -p "$PULSE_RUNTIME_PATH" "$PULSE_STATE_PATH" "$XDG_CONFIG_HOME"
mkdir -p parameters/modes/ihf parameters/algs/mainvolume
cp ihf parameters/algs/mainvolume/ihf
ln -s ../../algs/mainvolume/ihf parameters/modes/ihf/mainvolume
{
 echo '.fail'
 echo "load-module module-native-protocol-unix socket=$d/run/pulse/native"
 sed "s#@BASE@#$d#g" policy.pa
 echo 'load-module module-dbus-protocol'
 echo 'load-module module-null-sink sink_name=fixture rate=48000 channels=2'
 echo 'set-default-sink fixture'
} > server.pa
pulseaudio --dl-search-path="$d:/usr/lib64/pulse-17.0/modules" --daemonize=no --exit-idle-time=-1 --disable-shm --use-pid-file=no --log-level=info --log-target=stderr -nF "$d/server.pa" >server.log 2>&1 &
daemon=$!
cleanup() {
    if [ -f pid ]; then kill "$(cat pid)" 2>/dev/null || :;fi
    kill "$daemon" 2>/dev/null || :
    wait "$daemon" || :
    grep -iE 'warn|error|fail|restore|x-maemo' server.log|tail -19 || :
}
trap cleanup EXIT
export PULSE_SERVER="unix:$d/run/pulse/native"
for n in $(seq 1 40);do [ -S "$d/run/pulse/dbus-socket" ] && [ -S "$d/run/pulse/native" ] && break; sleep 0.1;done
dbus() {
    dbus-send --peer="unix:path=$d/run/pulse/dbus-socket" --print-reply /com/meego/mainvolume2 org.freedesktop.DBus.Properties."$@"
}
get_step() { dbus Get string:com.Meego.MainVolume2 string:CurrentStep |awk '/uint32/{print $NF}'; }
set_step() { dbus Set string:com.Meego.MainVolume2 string:CurrentStep "variant:uint32:$1" >/dev/null; }
[ "$(pactl list short sinks |awk '{print $2}')" = fixture ]
pactl list short modules|awk '{print $2}'
[ "$(pactl list short modules|wc -l)" -eq 8 ]
echo "initial_step=$(get_step)"
dd if=/dev/zero of=silence.raw bs=19200 count=85 2>/dev/null
pacat --playback --raw --server="$PULSE_SERVER" --device=fixture --rate=48000 --format=s16le --channels=2 --client-name=marble-key-fixture silence.raw &
echo "$!" > pid
sleep 0.4
pactl list sink-inputs|grep -E 'media.role|application.name|Volume:'
for n in 0 1 2 3 4 5 6 7 8 9 10 11 10 9 8 7 6 5 4 3 2 1 0;do
    set_step "$n"
    sleep 0.07
    echo "requested=$n|step=$(get_step)|volume=$(pactl list sink-inputs|awk '/Volume: front-left:/{print $3;exit}')"
done
dbus GetAll string:com.Meego.MainVolume2 |grep -E 'uint32|state|active|foreground|background|inactive'
[ "$(get_step)" = 0 ]
kill "$(cat pid)" || :
wait "$(cat pid)" || :
rm pid
for role in phone voip alarm event camera-shutter music media video game x-maemo;do
    pacat --playback --raw --server="$PULSE_SERVER" --device=fixture --rate=48000 --format=s16le --channels=2 --client-name=marble-key-fixture --property="media.role=$role" silence.raw &
    echo "$!" > pid
    sleep 0.25
    echo "role_in=$role"
    pactl list sink-inputs|grep -E 'media.role|Volume:'
    kill "$(cat pid)" || :
    wait "$(cat pid)" || :
    rm pid
done
