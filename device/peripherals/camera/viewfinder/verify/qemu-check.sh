#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
finish() {
    rc=$?
    trap - 0
    if [ "$rc" -ne 0 ]; then
        printf 'qemu_capture_v3=failed|step=%s|status=%s\n' "${step:-boot}" "$rc"
        tail -80 /tmp/app.log || :
        tail -60 /tmp/revoked.log || :
        tail -100 /tmp/booster.log || :
        tail -60 /tmp/invoker.log || :
        tail -40 /tmp/lockscreen.log || :
        tail -40 /tmp/lockscreen-booster.log || :
        tail -60 /tmp/overlap.log || :
        tail -100 /tmp/video-app.log || :
        tail -85 /tmp/video-fallback.log || :
        for geometry_log in /tmp/geometry-*.log /tmp/landscape-*.log; do
            if [ -e "$geometry_log" ]; then tail -40 "$geometry_log"; fi
        done
        journalctl -b -u 'marble-droidmedia-codec@*.service' -n 30 --no-pager || :
        tail -40 /tmp/pulseaudio.log || :
        ps ax -o pid,ppid,user,args | grep -E 'jolla-camera|booster-silica-media|firejail' || :
        tail -30 /tmp/weston.log || :
    fi
    journalctl --no-pager -o short-monotonic -u marble-camera-hal.service -u sailjaild
    systemctl --force poweroff
}
trap finish 0
set -x
pack=/opt/camera-capture-v3
step=install
cat /etc/sailfish-release
uname -a
cat /proc/sys/kernel/random/boot_id
if grep -qw marble.seed /proc/cmdline; then
    step=seed
    sha256sum /usr/lib64/libEGL* /usr/lib64/libGLESv2* > /etc/marble-qemu-graphics.sha256
    /opt/camera-viewfinder-v2/install-viewfinder.sh --install
    /bin/busybox ash "$pack/install-capture.sh" --dry-run
    "$pack/install-capture.sh" --install
    (cd /usr/libexec/marble-camera-capture-v3 && sha256sum -c SHA256SUMS)
    sha256sum /usr/libexec/marble-camera-capture-v3/camera/dispatch-camera \
        /usr/libexec/marble-camera-capture-v3/camera/camera-frame-probe \
        /usr/lib64/gstreamer-1.0/libgstmarblecamera.so
    rpm -Uvh /opt/capture-codecs/*.rpm
    systemctl enable marble-droidmedia-codec.socket
    # The next boot uses the actual installed enable link. Exclude unrelated
    # phone jobs on this disposable guest disk, including the serial getty.
    for units in /etc/systemd/system /usr/lib/systemd/system; do
        for want in "$units"/multi-user.target.wants/*; do
            [ -L "$want" ] || continue
            [ "${want##*/}" != marble-camera-hal.service ] || continue
            unlink "$want"
        done
    done
    sync
    printf 'qemu_preinstalled=passed\n'
    exit 0
fi
step=boot-prewarm
systemctl is-enabled --quiet marble-camera-hal.service
test -L /etc/systemd/system/multi-user.target.wants/marble-camera-hal.service
systemctl show marble-camera-hal.service -p ActiveState -p SubState -p After -p TriggeredBy
for tick in $(seq 60); do
    journalctl -u marble-camera-hal.service --no-pager -o cat > /tmp/boot-camera.log
    grep -q '^marble_camera_worker=prewarmed$' /tmp/boot-camera.log && break
    sleep 0.25
done
cat /tmp/boot-camera.log
grep -q '^marble_camera_worker=prewarmed$' /tmp/boot-camera.log
grep -q '^fixture_cold_start=begin|delay_seconds=10$' /tmp/boot-camera.log
grep -q '^fixture_cold_start=end$' /tmp/boot-camera.log
if grep -E 'fixture_device=open|marble_camera_grant=|marble_camera_frame_stream=' /tmp/boot-camera.log; then exit 1; fi
worker_pid=$(sed -n 's/^marble_camera_frame_module=ready|.*|pid=//p' /tmp/boot-camera.log)
kill -0 "$worker_pid"
printf 'qemu_boot_prewarm=passed|pid=%s|device_opens=0\n' "$worker_pid"
systemctl is-enabled --quiet marble-camera-hal.socket
systemctl is-active --quiet marble-camera-hal.socket
test ! -e /run/marble-camera-frame-0.ready
test ! -e /run/marble-camera-frame-1.ready
rpm -q jolla-camera sailjail qt5-qtmultimedia-plugin-mediaservice-gstcamerabin
sha256sum -c /etc/marble-qemu-graphics.sha256
. /var/lib/environment/nemo/80-marble-camera.conf
export QT_GSTREAMER_CAMERABIN_SRC QT_GSTREAMER_CAMERABIN_VIDEOSRC
gst-inspect-1.0 marblecamsrc | head -55

as_user() {
    /usr/local/libexec/run-as-sailfish /usr/bin/env HOME=/home/defaultuser USER=defaultuser \
        XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
}
camera_environment() {
    as_user env LIBGL_ALWAYS_SOFTWARE=true GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink MESA_VK_WSI_DEBUG=sw \
        VK_DRIVER_FILES=/opt/qemu-cpu-vulkan/lvp.json VK_ICD_FILENAMES=/opt/qemu-cpu-vulkan/lvp.json LP_NUM_THREADS=2 \
        QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=../../display/wayland-0 QT_WAYLAND_DISABLE_WINDOWDECORATION=1 \
        CAMERA_STARTUP_LOG=1 GST_DEBUG=2,marblecamera:4,camerabin:5,multifilesink:6,filesink:6,encodebin:4,droid*:4,qtmux:5 QT_LOGGING_TO_CONSOLE=1 \
        "$@"
}
start_camera() {
    camera_environment sailjail -p jolla-camera -- /usr/bin/jolla-camera > "$1" 2>&1
}
start_booster() {
    camera_environment sailjail "--profile=$1" -- /usr/libexec/mapplauncherd/booster-silica-media \
        "--application=$1" > "$2" 2>&1
}
invoke_camera() {
    camera_environment invoker --verbose --type=silica-media -A -- "/usr/bin/$1"
}
wait_for_booster() {
    booster_socket=/run/user/100000/mapplauncherd/_$1/silica-media/socket
    for tick in $(seq 32); do
        [ ! -S "$booster_socket" ] || break
        sleep 0.25
    done
    test -S "$booster_socket"
}
camera_log() { journalctl -u marble-camera-hal.service --no-pager -o cat; }
wait_for() {
    pattern=$1 file=$2 count=$3 ticks=$4
    for tick in $(seq "$ticks"); do
        if [ "$(grep -c "$pattern" "$file" 2>/dev/null || :)" -ge "$count" ] 2>/dev/null; then return 0; fi
        sleep 0.25
    done
    return 1
}
capture_screen() {
    image_name=$1 colour=$2
    capture_dir=/tmp/screen-$image_name
    mkdir -p "$capture_dir"
    env XDG_RUNTIME_DIR=/run/display WAYLAND_DISPLAY=wayland-0 XDG_PICTURES_DIR="$capture_dir" \
        LD_LIBRARY_PATH=/marble-native-weston/lib /marble-native-weston/bin/weston-screenshooter
    set -- "$capture_dir"/*.png
    /check-display "$colour" "$1"
    emit "$image_name.png" "$1"
}
emit() {
    set +x
    printf 'evidence_begin=%s\n' "$1"
    base64 "$2"
    printf 'evidence_end=%s\n' "$1"
    set -x
}

new_photo() {
    colour=$1 name=$2 dims=$3
    find /home/defaultuser/Pictures -type f -name '*.jpg' | sort > /tmp/before-shutter
    /focus-fixture --snap
    photo=
    for tick in $(seq 24); do
        sleep 0.25
        if [ "$tick" = 12 ] && [ -z "$photo" ]; then /focus-fixture --shutter; fi
        photo=$(find /home/defaultuser/Pictures -type f -name '*.jpg' | awk '
            BEGIN { while ((getline old < "/tmp/before-shutter") > 0) seen[old]=1 }
            !($0 in seen) { print; exit }
        ')
        [ -z "$photo" ] || break
    done
    test -n "$photo"
    test "$(od -An -tx1 -N 2 "$photo" | tr -d '[:space:]')" = ffd8
    test "$(tail -c 2 "$photo" | od -An -tx1 | tr -d '[:space:]')" = ffd9
    test "$(ffprobe -v error -select_streams v -show_entries stream=width,height -of csv=p=0:s=x "$photo")" = "$dims"
    /check-display "$colour" "$photo"
    printf 'jolla_camera_still=%s|size=%s|bytes=%s\n' "$name" "$dims" "$(wc -c < "$photo")"
    emit "$name.jpg" "$photo"
}
led_state() { cat /fixture-leds/led:switch_0/brightness; }
wait_led() {
    for tick in $(seq 80); do
        [ "$(led_state)" = "$1" ] && return
        sleep 0.05
    done
    return 1
}

step=login
mkdir -p /run/user/100000/dbus /run/display
chown -R 100000:100000 /run/user/100000 /run/display
mkdir -p /run/systemd/boot-status
printf 'BOOTSTATE=USER\nSESSION_TARGET=basic.target\n' > /run/systemd/boot-status/bootstate
systemctl start systemd-logind systemd-user-sessions
systemctl start --no-block marble-test-login.service
for i in $(seq 10); do
    loginctl list-sessions --no-legend | grep -q defaultuser && break
    sleep 1
done
loginctl list-sessions --no-legend | grep defaultuser
as_user mkdir -p /home/defaultuser/Pictures/Camera /home/defaultuser/Videos /run/user/100000/mapplauncherd
as_user systemctl --user start dbus.socket
as_user gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.GetId
systemctl start sailjaild
systemctl start --no-block ohmd
as_user systemctl --user start --no-block ohm-session-agent.service

step=unauthorized
# Base profile, same Sailfish uid. Expose the socket pathname to exercise
# server-side authorization independently of Sailjail's pathname isolation.
as_user firejail --private-bin=marble-deny-client --whitelist=/usr/share/jolla-camera \
    --profile=/etc/sailjail/permissions/Base.permission -- /usr/bin/marble-deny-client
camera_log | grep 'marble_camera_grant=denied-executable|uid=100000'
if camera_log | grep -q 'fixture_device=open'; then exit 1; fi

step=idle-retention
idle_seconds=91
if grep -qw marble.quick /proc/cmdline; then idle_seconds=2; fi
idle_start=$(cut -d ' ' -f1 /proc/uptime)
sleep "$idle_seconds"
idle_end=$(cut -d ' ' -f1 /proc/uptime)
kill -0 "$worker_pid"
camera_log > /tmp/idle.log
test "$(grep -c '^marble_camera_frame_module=ready' /tmp/idle.log)" -eq 1
if grep -E 'fixture_device=open|marble_camera_worker=retired' /tmp/idle.log; then exit 1; fi
awk -v start="$idle_start" -v end="$idle_end" -v pid="$worker_pid" -v duration="$idle_seconds" 'BEGIN {
    printf "qemu_prewarm_idle=passed|pid=%s|seconds=%.2f|device_opens=0\n", pid, end - start
    exit end - start < duration - 1
}'

step=direct-preview
as_user sailjail -v --dry-run -p jolla-camera -- /usr/bin/jolla-camera
start_display() {
    as_user env MARBLE_PREVIEW_TOUCH=1 LD_LIBRARY_PATH=/marble-native-weston/lib XDG_RUNTIME_DIR=/run/display \
        /marble-native-weston/bin/weston --debug --backend=headless-backend.so --width="$1" --height="$2" --use-pixman \
        --socket=wayland-0 --modules=/marble-native-weston/lib/weston/preview-seat.so --shell=kiosk-shell.so --idle-time=0 \
        > /tmp/weston.log 2>&1 &
    for i in $(seq 12); do [ ! -S /run/display/wayland-0 ] || break; sleep 0.5; done
    test -S /run/display/wayland-0
}
start_display 480 640
start_camera /tmp/app.log &
for i in $(seq 28); do
    grep -q 'NV12 frame 3' /tmp/app.log && break
    if [ "$i" = 4 ]; then /focus-fixture; fi
    sleep 1
done
grep 'NV12 frame 3' /tmp/app.log
camera_log | grep 'marble_camera_grant=Camera|.*launch=direct'
direct_pid=$(pidof jolla-camera)
test "$(basename "$(readlink "/proc/$direct_pid/exe")")" = jolla-camera
/focus-fixture
sleep 0.75
capture_screen direct-red red
kill -TERM "$direct_pid"
for tick in $(seq 24); do
    camera_log | grep -q 'fixture_device=close|id=0|' && break
    sleep 0.25
done
camera_log | grep 'fixture_device=close|id=0|pid='"$worker_pid"
if grep -q 'Camera stream interrupted' /tmp/app.log; then exit 1; fi
printf 'qemu_direct_sailjail=passed\n'

step=boosted-preview
start_booster jolla-camera /tmp/booster.log &
wait_for_booster jolla-camera
invoke_camera jolla-camera > /tmp/invoker.log 2>&1 &
for tick in $(seq 36); do
    grep -q 'NV12 frame 3 bytes=' /tmp/invoker.log /tmp/booster.log && break
    if [ "$tick" = 12 ]; then /focus-fixture; fi
    sleep 0.25
done
grep 'NV12 frame 3 bytes=' /tmp/invoker.log /tmp/booster.log
camera_log > /tmp/boosted.log
grep 'marble_camera_grant=Camera|.*launch=boosted$' /tmp/boosted.log
app_pid=$(sed -n 's/^marble_camera_grant=Camera|uid=[0-9]*|pid=\([0-9]*\)|launch=boosted$/\1/p' /tmp/boosted.log | sort -u)
test "$(basename "$(readlink "/proc/$app_pid/exe")")" = booster-silica-media
tr '\000' '\n' < "/proc/$app_pid/cmdline" | head -4
for ancestor in "$app_pid" "$(awk '/^PPid:/{print $2}' "/proc/$app_pid/status")"; do
    printf 'qemu_booster_ancestor=%s|exe=%s|argv=' "$ancestor" "$(readlink "/proc/$ancestor/exe")"
    tr '\000' ' ' < "/proc/$ancestor/cmdline"
    echo
done
# Invoker normally forwards its own standard streams to the boosted child.
app_output=/tmp/invoker.log
if ! grep -q 'NV12 frame 3 bytes=' "$app_output"; then app_output=/tmp/booster.log; fi
app_identity=$(awk '{print $22}' "/proc/$app_pid/stat")
grep -E '^(Name|Uid|NoNewPrivs|Seccomp):' "/proc/$app_pid/status"
grep -q '^Seccomp:[[:space:]]*2' "/proc/$app_pid/status"
grep -E '/(libgstmarblecamera|libgstcamerabin|libgstvideotexturebackend|libvulkan_lvp|libgallium)' "/proc/$app_pid/maps" | awk '{print $NF}' | sort -u
/focus-fixture
sleep 1
capture_screen rear-red red

step=front-switch
printf 'camera_ui_action=switch|from=0|to=1\n'
switch_time=$(cut -d ' ' -f1 /proc/uptime)
/focus-fixture 414 554
wait_for 'NV12 frame 1 bytes=' "$app_output" 2 25
camera_log | grep 'fixture_device=open|id=1|'
journalctl -u marble-camera-hal.service --no-pager -o short-monotonic | awk -v start="$switch_time" '
    /marble_camera_frame=ready\|id=1\|/ {
        now=$0; sub(/^\[[[:space:]]*/, "", now); sub(/\].*/, "", now); now+=0
        if (now >= start && !ready) ready=now
    }
    END {
        if (!ready || ready-start>=1) exit 1
        printf "qemu_warm_switch=passed|id=1|seconds=%.3f\n", ready-start
    }
'
sleep 0.75
capture_screen front-blue blue
step=front-still
printf 'camera_ui_action=shutter|id=1\n'
new_photo blue front-still 1920x1440
test "$(led_state)" = 0
step=rear-switch
printf 'camera_ui_action=switch|from=1|to=0\n'
/focus-fixture 414 554
wait_for 'NV12 frame 1 bytes=' "$app_output" 3 25
sleep 0.75
capture_screen rear-return-red red
test "$(awk '{print $22}' "/proc/$app_pid/stat")" = "$app_identity"

step=shutter
printf 'camera_ui_action=shutter|id=0\n'
new_photo red rear-still 1920x1440
test "$(led_state)" = 0
if camera_log | grep -q 'marble_camera_led=on'; then exit 1; fi
printf 'qemu_still_flash_off=passed\n'

step=still-flash
as_user dconf write /apps/jolla-camera/back/image/flash 4
sleep 0.75
new_photo red rear-flash 1920x1440
wait_led 0
camera_log | grep 'marble_camera_led=on|mode=F'
camera_log | grep 'marble_camera_led=off|mode=F'
as_user dconf write /apps/jolla-camera/back/image/flash 2
printf 'qemu_still_flash_pulse=passed\n'

step=revoked-grant
# Revoke while the real boosted process is still alive. A fresh invoker
# launch can be rejected by the stock launcher before reaching the socket.
cp "$app_output" /tmp/authorized-app.log
permission=org.sailfishos.sailjaild1
sailjail_db() {
    gdbus call --system --dest "$permission" --object-path /org/sailfishos/sailjaild1 \
        --method "$permission.$1" 100000 "$2" ${3:+"$3"}
}
initial_grants=$(sailjail_db GetGrantedPermissions jolla-camera | sed 's/^(//;s/,)$//')
sailjail_db SetGrantedPermissions jolla-camera "['Audio', 'Pictures', 'Videos']"
grants=$(sailjail_db GetGrantedPermissions jolla-camera)
printf 'qemu_camera_revoked_grants=%s\n' "$grants"
case $grants in *Camera*) exit 1;; esac
printf 'camera_ui_action=switch-with-revoked-grant|pid=%s\n' "$app_pid"
/focus-fixture 414 554
for tick in $(seq 24); do
    if camera_log | grep "marble_camera_grant=denied-permission|uid=100000|pid=$app_pid|launch=boosted$"; then break; fi
    if [ "$tick" -eq 8 ]; then /focus-fixture 414 554; fi
    sleep 0.25
done
camera_log | grep "marble_camera_grant=denied-permission|uid=100000|pid=$app_pid|launch=boosted$"
kill -TERM "$app_pid"
start_camera /tmp/revoked.log &
for tick in $(seq 24); do
    if camera_log | grep 'marble_camera_grant=denied-permission|uid=100000|.*launch=direct$'; then break; fi
    if [ "$tick" -eq 10 ]; then /focus-fixture; fi
    sleep 0.25
done
camera_log | grep 'marble_camera_grant=denied-permission|uid=100000|.*launch=direct$'
if grep -q 'NV12 frame' /tmp/revoked.log; then exit 1; fi
revoked_pid=$(camera_log | sed -n 's/^marble_camera_grant=denied-permission|uid=100000|pid=\([0-9]*\)|launch=direct$/\1/p' | head -1)
if [ -d "/proc/$revoked_pid" ]; then kill -TERM "$revoked_pid"; fi
printf 'qemu_camera_revoke=passed|launch=boosted,direct\n'

step=disconnect
camera_log > /tmp/sessions.log
cat /tmp/sessions.log
test "$(grep -c '^marble_camera_frame_module=ready' /tmp/sessions.log)" -eq 1
opens=$(sed -n 's/^fixture_device=open|id=\([01]\)|pid=.*/\1/p' /tmp/sessions.log | tr -d '\n')
closes=$(sed -n 's/^fixture_device=close|id=\([01]\)|pid=.*/\1/p' /tmp/sessions.log | tr -d '\n')
test "$opens" = "$closes"
case "$opens" in 00*1*0*) ;; *) exit 1 ;; esac
test "$(sed -n 's/^fixture_device=open|id=[01]|pid=//p' /tmp/sessions.log | sort -u)" = "$worker_pid"
if grep -Ei 'Camera stream interrupted|Too many incoming connections|stage=(flush|close)|marble_camera_notify=error' /tmp/authorized-app.log /tmp/sessions.log; then exit 1; fi
grep -E 'NV12 frame [13]|image-done|Starting capture' /tmp/authorized-app.log | tail -25
printf 'qemu_boosted_sailjail=passed\n'

step=lockscreen
prior_closes=${#closes}
sailjail_db SetGrantedPermissions jolla-camera "$initial_grants"
start_booster jolla-camera-lockscreen /tmp/lockscreen-booster.log &
wait_for_booster jolla-camera-lockscreen
invoke_camera jolla-camera-lockscreen > /tmp/lockscreen.log 2>&1 &
for tick in $(seq 36); do
    grep -q 'NV12 frame 3 bytes=' /tmp/lockscreen.log /tmp/lockscreen-booster.log && break
    if [ "$tick" -eq 12 ]; then /focus-fixture; fi
    sleep 0.25
done
grep 'NV12 frame 3 bytes=' /tmp/lockscreen.log /tmp/lockscreen-booster.log
camera_log | grep 'marble_camera_grant=Camera|.*launch=boosted-lockscreen$'
lockscreen_pid=$(camera_log | sed -n 's/^marble_camera_grant=Camera|uid=100000|pid=\([0-9]*\)|launch=boosted-lockscreen$/\1/p' | head -1)
test "$(basename "$(readlink "/proc/$lockscreen_pid/exe")")" = booster-silica-media
lock_grants=$(sailjail_db GetGrantedPermissions jolla-camera-lockscreen | sed 's/^(//;s/,)$//')
sailjail_db SetGrantedPermissions jolla-camera-lockscreen "['Audio', 'Pictures', 'Videos']"
# The existing app retains its Firejail profile. Reopening must still consult
# the live Sailjail permission database.
/focus-fixture 414 554
for tick in $(seq 26); do
    if camera_log | grep "marble_camera_grant=denied-permission|uid=100000|pid=$lockscreen_pid|launch=boosted-lockscreen$"; then break; fi
    sleep 0.25
done
camera_log | grep "marble_camera_grant=denied-permission|uid=100000|pid=$lockscreen_pid|launch=boosted-lockscreen$"
sailjail_db SetGrantedPermissions jolla-camera-lockscreen "$lock_grants"
printf 'qemu_lockscreen_revoke=passed\n'
kill -TERM "$lockscreen_pid"
for tick in $(seq 24); do
    camera_log > /tmp/lockscreen-session.log
    [ "$(grep -c 'fixture_device=close' /tmp/lockscreen-session.log)" -gt "$prior_closes" ] && break
    sleep 0.25
done
test "$(grep -c 'fixture_device=close' /tmp/lockscreen-session.log)" -eq "$((prior_closes + 1))"
test "$(sed -n 's/^fixture_device=open|id=[01]|pid=//p' /tmp/lockscreen-session.log | sort -u)" = "$worker_pid"
printf 'qemu_boosted_lockscreen=passed\n'

check_movie() {
    video=$1
    test -s "$video"
    ffprobe -v error -count_frames -show_entries stream=codec_name,width,height,nb_read_frames,start_time,duration \
        -of compact "$video" > /tmp/video-probe
    cat /tmp/video-probe
    awk -F'|' '/codec_name=h264/ {
        for (i=1; i<=NF; i++) if ($i ~ /^nb_read_frames=/) { split($i,a,"="); ok=a[2]>60 }
    } END { exit !ok }' /tmp/video-probe
    grep -F 'codec_name=aac' /tmp/video-probe
    awk -F'|' '/codec_name=h264|codec_name=aac/ {
        codec=start=duration=0
        for (i=1; i<=NF; i++) {
            split($i,a,"=")
            if (a[1]=="codec_name") codec=a[2]
            if (a[1]=="start_time") start=a[2]+0
            if (a[1]=="duration") duration=a[2]+0
        }
        start_at[codec]=start
        end_at[codec]=start+duration
        if (duration<3) bad=1
    } END {
        start_skew=start_at["h264"]-start_at["aac"]
        end_skew=end_at["h264"]-end_at["aac"]
        printf "recording_av_skew_start=%.3f|end=%.3f\n",start_skew,end_skew
        exit (bad || start_skew<-.25 || start_skew>.25 || end_skew<-.25 || end_skew>.25)
    }' /tmp/video-probe
    for ts in dts_time pts_time; do
        ffprobe -v error -select_streams v -show_entries "packet=$ts" -of csv=p=0 "$video" |
            awk '!/^[0-9.-]+$/{bad=1}
                NR>1 && ($1+0)<=last {bad=1} {last=$1+0} END {exit (bad || NR<=60)}'
    done
    # A decoded frame with red fixture pixels and a non-silent decoded tone.
    ffmpeg -v error -i "$video" -frames:v 1 -threads 1 -y /tmp/video-first.png
    /check-display red /tmp/video-first.png
    ffmpeg -v info -i "$video" -map 0:a -af volumedetect -f null - > /tmp/video-audio 2>&1
    grep -E 'max_volume: -([0-4]?[0-9])\.[0-9]+ dB' /tmp/video-audio
}
step=video-pulse
systemctl start marble-droidmedia-codec.socket
as_user pulseaudio -n --daemonize=no --exit-idle-time=-1 --log-target=stderr \
    -L module-native-protocol-unix -L 'module-null-sink sink_name=capture_input rate=48000 channels=2' \
    > /tmp/pulseaudio.log 2>&1 &
for tick in $(seq 40); do
    if as_user pactl info >/tmp/pulse-info 2>&1; then break; fi
    sleep 0.1
done
cat /tmp/pulse-info
as_user pactl set-default-source capture_input.monitor
as_user gst-launch-1.0 -q audiotestsrc is-live=true freq=440 volume=0.35 ! \
    audioconvert ! pulsesink device=capture_input > /tmp/pulse-tone.log 2>&1 &
as_user dconf write /apps/jolla-camera/captureMode "'video'"
as_user dconf write /apps/jolla-camera/deviceId "'0'"
as_user dconf write /apps/jolla-camera/back/video/aspectRatio 1
as_user dconf write /apps/jolla-camera/back/video/flash 2

step=video-start
start_camera /tmp/video-app.log &
wait_for 'NV12 frame 3 bytes=' /tmp/video-app.log 1 60
vidpid=$(pidof jolla-camera)
test -n "$vidpid"
as_user dconf write /apps/jolla-camera/back/video/flash 32
sleep 0.75
/focus-fixture
/focus-fixture --snap
wait_for "Received start-capture" /tmp/video-app.log 1 26
grep -F 'H.264 encoder available from droidvenc' /tmp/video-app.log
wait_led 1
test "$(cat /fixture-leds/led:torch_0/brightness)" = 25
test "$(cat /fixture-leds/led:torch_3/brightness)" = 25
as_user pactl list short source-outputs
sleep 4
test "$(led_state)" = 1

step=video-finalize
/focus-fixture --snap
wait_led 0
wait_for 'Resetting video elements state' /tmp/video-app.log 1 80
video=$(find /home/defaultuser/Videos -type f -name '*.mp4' | head -1)
test -s "$video"
check_movie "$video"
capture_screen video-return-red red
grep -E 'video-done|droidvenc|droidaenc|mp4mux|pulsesrc' /tmp/video-app.log | tail -35
journalctl -b -u 'marble-droidmedia-codec@*.service' -n 30 --no-pager
emit recording.mp4 "$video"
printf 'qemu_video_audio=passed\n'

step=torch-crash
/focus-fixture --snap
wait_led 1
kill -KILL "$vidpid"
wait_led 0
camera_log | grep 'marble_camera_led=off|mode=T'
printf 'qemu_torch_crash=passed\n'
as_user dconf write /apps/jolla-camera/captureMode "'image'"

step=video-openh264
# Remove only the guest-only software codec override. The production
# droidmedia package with its original unit and libraries stays installed.
rm /etc/systemd/system/marble-droidmedia-codec@.service.d/10-hvf-encoder.conf
systemctl daemon-reload
systemctl stop 'marble-droidmedia-codec@*.service'
as_user dconf write /apps/jolla-camera/captureMode "'video'"
as_user dconf write /apps/jolla-camera/back/video/flash 2
start_camera /tmp/video-fallback.log &
wait_for 'NV12 frame 3 bytes=' /tmp/video-fallback.log 1 60
grep -F 'H.264 encoder available from marbleopenh264enc' /tmp/video-fallback.log
fallback_pid=$(pidof jolla-camera)
test -n "$fallback_pid"
find /home/defaultuser/Videos/Camera -maxdepth 1 -type f -name '*.mp4' > /tmp/existing-movies
/focus-fixture
/focus-fixture --snap
wait_for 'Received start-capture' /tmp/video-fallback.log 1 30
sleep 4
/focus-fixture --snap
wait_for 'Resetting video elements state' /tmp/video-fallback.log 1 80
fallback_file=$(find /home/defaultuser/Videos/Camera -maxdepth 1 -type f -name '*.mp4' | awk '
    BEGIN { while ((getline old < "/tmp/existing-movies") > 0) seen[old]=1 }
    !($0 in seen) { print; exit }
')
check_movie "$fallback_file"
emit recording-openh264.mp4 "$fallback_file"
kill -TERM "$fallback_pid"
printf 'qemu_video_openh264=passed\n'
as_user dconf write /apps/jolla-camera/captureMode "'image'"

step=launch-during-prewarm
systemctl restart marble-camera-hal.service
invocation=$(systemctl show marble-camera-hal.service -p InvocationID --value)
test -n "$invocation"
start_camera /tmp/overlap.log &
wait_for 'NV12 frame 3 bytes=' /tmp/overlap.log 1 60
if grep -q 'Camera stream interrupted' /tmp/overlap.log; then exit 1; fi
journalctl "_SYSTEMD_INVOCATION_ID=$invocation" --no-pager -o short-monotonic > /tmp/overlap-camera.log
cat /tmp/overlap-camera.log
awk '
    {
        t=$0; sub(/^\[[[:space:]]*/, "", t); sub(/\].*/, "", t); t += 0
    }
    /fixture_cold_start=begin/ { start=t }
    /marble_camera_grant=Camera.*launch=direct$/ { grant=t }
    /fixture_cold_start=end/ { end=t }
    /marble_camera_frame=ready/ { ready=t }
    END {
        if (!(start && start <= grant && grant < end && ready >= end && ready - grant > 8)) exit 1
        printf "qemu_launch_during_prewarm=passed|grant_to_first_frame=%.3fs\n", ready - grant
    }
' /tmp/overlap-camera.log
overlap_pid=$(sed -n 's/^.*marble_camera_grant=Camera|uid=100000|pid=\([0-9]*\)|launch=direct$/\1/p' /tmp/overlap-camera.log)
kill -TERM "$overlap_pid"

if grep -qw marble.geometry /proc/cmdline; then
    step=stock-viewfinder-geometries
    for tick in $(seq 30); do
        [ ! -d "/proc/$overlap_pid" ] && break
        sleep 0.1
    done
    test ! -d "/proc/$overlap_pid"
    for shape in 960x1280 720x1280; do
        display_pid=$(pidof weston)
        test -n "$display_pid"
        kill -TERM "$display_pid"
        for tick in $(seq 30); do
            [ ! -S /run/display/wayland-0 ] && break
            sleep 0.1
        done
        test ! -S /run/display/wayland-0
        start_display "${shape%x*}" "${shape#*x}"
        case "$shape" in
            960x1280) ratio=0; negotiated=1280x960 ;;
            720x1280) ratio=1; negotiated=1280x720 ;;
        esac
        for facing in back front; do
            as_user dconf write "/apps/jolla-camera/$facing/image/aspectRatio" "$ratio"
        done
        as_user dconf write /apps/jolla-camera/deviceId "'0'"
        start_camera "/tmp/geometry-$shape.log" &
        wait_for "NV12 frame 3 bytes=.*size=$negotiated" "/tmp/geometry-$shape.log" 1 70
        display_camera=$(pidof jolla-camera)
        as_user dconf write /apps/jolla-camera/deviceId "'1'"
        wait_for "NV12 frame 3 bytes=.*size=$negotiated" "/tmp/geometry-$shape.log" 2 28
        grep -E 'NV12 frame [13] bytes=' "/tmp/geometry-$shape.log"
        test "$(pidof jolla-camera)" = "$display_camera"
        kill -TERM "$display_camera"
        printf 'qemu_stock_viewfinder=passed|geometry=%s|caps=%s|ids=0,1\n' "$shape" "$negotiated"
    done
    step=stock-landscape
    kill -TERM "$(pidof weston)"
    for tick in $(seq 30); do
        [ ! -S /run/display/wayland-0 ] && break
        sleep 0.1
    done
    test ! -S /run/display/wayland-0
    start_display 640 480
    for facing in back front; do
        as_user dconf write "/apps/jolla-camera/$facing/image/aspectRatio" 0
        as_user dconf write "/apps/jolla-camera/$facing/image/flash" 2
    done
    for id in 0 1; do
        as_user dconf write /apps/jolla-camera/deviceId "'$id'"
        start_camera "/tmp/landscape-$id.log" &
        wait_for 'NV12 frame 3 bytes=' "/tmp/landscape-$id.log" 1 70
        landscape_pid=$(pidof jolla-camera)
        /focus-fixture
        case "$id" in
            0) new_photo red rear-landscape 1920x1440 ;;
            1) new_photo blue front-landscape 1920x1440 ;;
        esac
        kill -TERM "$landscape_pid"
        for tick in $(seq 30); do
            [ ! -d "/proc/$landscape_pid" ] && break
            sleep 0.1
        done
        test ! -d "/proc/$landscape_pid"
    done
fi
step=fixture-modes
rm /fixture-android/cold-start
/probe-modes native > /tmp/native-modes
/probe-modes fallback > /tmp/fallback-modes
grep '^fixture_mode_check=passed' /tmp/native-modes /tmp/fallback-modes
step=restart-burst
for cycle in $(seq 10); do
    systemctl restart marble-camera-hal.service
    systemctl is-active --quiet marble-camera-hal.service
    test "$(systemctl show marble-camera-hal.service -p Result --value)" = success
    printf 'qemu_camera_restart=%s\n' "$cycle"
done
if camera_log | grep -Ei 'start-limit-hit|start request repeated too quickly'; then exit 1; fi

step=rollback
"$pack/rollback-capture.sh"
test ! -e /usr/libexec/marble-camera-capture-v3
test "$(readlink /usr/lib64/gstreamer-1.0/libgstmarblecamera.so)" = /usr/libexec/marble-camera-viewfinder-v2/integration/libgstmarblecamera.so
systemctl is-enabled --quiet marble-camera-hal.service
systemctl is-active --quiet marble-camera-hal.service
printf 'qemu_v3_rollback=passed\n'
printf 'qemu_capture_v3=passed\n'
