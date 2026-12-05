#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
as_user() {
    /usr/local/libexec/run-as-sailfish /usr/bin/env HOME=/home/defaultuser USER=defaultuser \
        XDG_RUNTIME_DIR=/run/user/100000 \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
}
check_graphics() {
    sha256sum -cs /worker9a/graphics.sha256
    while IFS=' ' read -r path expected; do
        [ "$(readlink "$path")" = "$expected" ] || return 1
    done < /worker9a/graphics-links.txt
}
codec_journal() {
    journalctl --no-pager -u "marble-droidmedia-codec@*.service" -n 100
}
install_codecs() {
    cat /etc/os-release
    uname -r
    check_graphics
    rpm -V sailjail firejail sailjail-permissions
    set -- /worker9a/rpms/*.rpm
    rpm -Uv --test "$@"
    rpm -Uv "$@"
    rpm -q marble-droidmedia gstreamer1.0-droid worker9a-mock-harbour-silisili
    rpm -V marble-droidmedia gstreamer1.0-droid worker9a-mock-harbour-silisili
    systemctl daemon-reload
    systemctl enable --now marble-droidmedia-codec.socket
    systemctl is-active marble-droidmedia-codec.socket
    printf 'codec_rpm_transaction_and_mock=passed\n'
}
start_session() {
    install -d -o 100000 -g 100000 /run/user/100000 /run/user/100000/dbus /home/defaultuser/Videos
    mkdir -p /run/systemd/boot-status
    printf 'BOOTSTATE=USER\nSESSION_TARGET=basic.target\n' > /run/systemd/boot-status/bootstate
    systemctl start systemd-logind systemd-user-sessions
    systemctl start --no-block marble-test-login.service
    for i in 1 2 3 4 5 6 7 8 9 10; do
        loginctl list-sessions --no-legend | grep -q defaultuser && break
        sleep 1
    done
    as_user systemctl --user start dbus.socket
    systemctl start sailjaild
}
check_codecs() {
    systemctl is-active marble-droidmedia-codec.socket
    install -d -o 100000 -g 100000 /home/defaultuser/Videos
    gdbus call --system --dest org.sailfishos.sailjaild1 --object-path /org/sailfishos/sailjaild1 \
        --method org.sailfishos.sailjaild1.SetLaunchAllowed 100000 worker9a-codec-test 1
    for x in h264 vp9; do
        install -m 0644 -o 100000 -g 100000 "/worker9a/$x.mp4" /home/defaultuser/Videos/
    done
    for factory in droidvdec droidadec droidvenc droidaenc; do
        gst-inspect-1.0 "$factory" > "/tmp/$factory.txt" 2>&1
        printf 'gst_factory_available=%s\n' "$factory"
    done
    for factory in droidcamsrc droideglsink droidbufferpool; do
        status=0
        gst-inspect-1.0 "$factory" >/tmp/factory-check 2>&1 || status=$?
        test "$status" -eq 255 || test "$status" -eq 1
        printf 'gst_android_factory_absent=%s|status=%d\n' "$factory" "$status"
    done
    if grep -q DroidMediaQueueBuffer /tmp/droidvdec.txt; then exit 1; fi
    for caps in video/x-vp9 video/x-h265 video/x-h264; do
        grep -F "$caps" /tmp/droidvenc.txt
    done
    as_user env GST_DEBUG_NO_COLOR=1 \
        GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink LIBGL_ALWAYS_SOFTWARE=1 \
        VK_DRIVER_FILES=/opt/qemu-cpu-vulkan/lvp.json VK_ICD_FILENAMES=/opt/qemu-cpu-vulkan/lvp.json \
        sailjail -v -p worker9a-codec-test -- /usr/bin/worker9a-codec-test
    test -s /home/defaultuser/Videos/test.aac
    /usr/bin/ffprobe -v error -count_frames -show_entries stream=codec_name,nb_read_frames -of compact \
        /home/defaultuser/Videos/test.aac | grep -E '^stream\|codec_name=aac\|nb_read_frames=[1-9][0-9]*$'
    /usr/bin/ffprobe -v error -count_frames -show_entries stream=codec_name,nb_read_frames -of compact \
        /home/defaultuser/Videos/test.webm | grep -F 'codec_name=vp9|nb_read_frames=9'
    /worker9a/mock-broker-test /worker9a/mock-broker
    check_graphics
    rpm -V sailjail firejail sailjail-permissions
    printf 'codec_sailjail_and_routes=passed\n'
}
rollback_codecs() {
    systemctl disable --now marble-droidmedia-codec.socket
    systemctl stop 'marble-droidmedia-codec@*.service'
    rpm -e --test worker9a-mock-harbour-silisili gstreamer1.0-droid marble-droidmedia
    rpm -e worker9a-mock-harbour-silisili gstreamer1.0-droid marble-droidmedia
    test ! -e /usr/lib64/libhybris-common.so.1
    test ! -e /usr/lib64/libdroidmedia.so
    test ! -e /usr/lib64/gstreamer-1.0/libgstdroid.so
    check_graphics
    printf 'codec_rpm_rollback=passed\n'
}
case ${1:-standalone} in
    seed) install_codecs ;;
    session) start_session ;;
    check) check_codecs; codec_journal ;;
    rollback) rollback_codecs ;;
    standalone)
        trap 'codec_journal || :; systemctl --force poweroff' EXIT
        install_codecs
        start_session
        check_codecs
        rollback_codecs
        ;;
    *) exit 2 ;;
esac
