#!/bin/sh
set -eu

parent_socket=$1
direct_kms=0
if [ "$parent_socket" = --direct-kms ]; then
    direct_kms=1
fi
work=/marble-net/www
run_as=/usr/local/libexec/run-as-sailfish
services=

cleanup()
{
    for pid in $services; do kill "$pid" 2>/dev/null || :; done
}
trap cleanup EXIT
trap 'exit 1' INT TERM

wait_name()
{
    for _ in 1 2 3 4 5; do
        if "$run_as" dbus-send "--$1" --print-reply --dest=org.freedesktop.DBus / \
            org.freedesktop.DBus.NameHasOwner "string:$2" | grep -q 'boolean true'; then
            return 0
        fi
        sleep 1
    done
    printf 'marble_native_lipstick=blocked|bus=%s|name=%s\n' "$1" "$2"
    return 1
}

# The diagnostic root resides in RAM. Its user account and buses already exist.
printf '%s\n' 'marble_native_lipstick=starting'
mkdir -p /var/lib/mce /run/mce /run/nemo-devicelock /run/systemd/boot-status /etc/mce
if [ ! -e /var/run ] && [ ! -L /var/run ]; then
    ln -s /run /var/run
fi
chown 100000:100000 /run/nemo-devicelock
touch /run/systemd/boot-status/init-done
modules=display
proximity_config=0
if [ "$direct_kms" = 1 ] && [ -x /usr/local/libexec/marble-native-power ] &&
    /usr/local/libexec/marble-native-power > "$work/native-power.log" 2>&1; then
    mkdir -p /etc/dsme
    printf '%s\n' dbusproxy.so state.so processwd.so dbusautoconnector.so > /etc/dsme/modules.conf
    BOOTSTATE=USER /usr/sbin/dsme-server -p /usr/lib64/dsme/startup.so --logging=stderr \
        > "$work/native-dsme.log" 2>&1 &
    services="$! $services"
    if wait_name system com.nokia.dsme; then
        modules='display;proximity'
        proximity_config=1
    fi
fi
if grep -q '^marble_native_battery=ready|' "$work/native-battery.log" 2>/dev/null; then
    modules="$modules;battery-udev"
fi
printf '%s\n' '[Modules]' 'ModulePath=/usr/lib64/mce/modules' "Modules=$modules" \
    > /etc/mce/99-marble-ram-display.ini

# The RAM session starts without modem services.
lock=/usr/share/lipstick-jolla-home-qt5/lockscreen/LockScreen.qml
grep -Fq 'PinQueryAgent.simStatus != PinQueryAgent.SimUndefined' "$lock"
sed 's/PinQueryAgent\.simStatus/PinQueryAgent.NoSim/g' "$lock" > "$lock.marble"
mv "$lock.marble" "$lock"
compositor=/usr/share/lipstick-jolla-home-qt5/compositor.qml
test "$(grep -c '^    id: root$' "$compositor")" -eq 1
sed '/^    id: root$/r /dev/stdin' "$compositor" > "$compositor.marble" <<'QML'
    Timer {
        interval: 750
        running: true
        repeat: true
        property string previous
        onTriggered: {
            var state = "home=" + root.homeActive
                      + "|screenLocked=" + root.screenIsLocked
                      + "|deviceLocked=" + root.deviceIsLocked
                      + "|init=" + root.systemInitComplete
                      + "|launcherEnabled=" + launcherLayerItem.edgeFilter.enabled
                      + "|launcherActive=" + launcherLayerItem.active
                      + "|launcherShown=" + launcherLayerItem.exposed
                      + "|angle=" + root.topmostWindowAngle
            if (state !== previous) {
                console.info("marble_native_lipstick_state|" + state)
                previous = state
            }
        }
    }
QML
mv "$compositor.marble" "$compositor"
if [ "$direct_kms" = 1 ]; then
    sed -e '/^import QtQuick 2.6$/a import Qt.labs.folderlistmodel 2.0' \
        -e '/^    id: root$/r /dev/stdin' "$compositor" > "$compositor.marble" <<'QML'
    FolderListModel {
        id: marbleDirectRequests
        folder: "file:///run/marble-user/direct-kms"
        nameFilters: ["*.capture"]
        showDirs: false
    }
    Timer {
        interval: 250
        running: true
        repeat: true
        property int nextCapture: 1
        onTriggered: {
            if (marbleDirectRequests.count >= nextCapture) {
                Lipstick.takeScreenshot("/run/marble-user/direct-kms/direct-" + nextCapture + ".png")
                nextCapture++
            }
        }
    }
QML
    mv "$compositor.marble" "$compositor"
    if [ -f /marble-direct-qt/measure-refresh ]; then
        sed '/^    id: root$/r /dev/stdin' "$compositor" > "$compositor.marble" <<'QML'
    FolderListModel {
        id: marbleRefreshRequests
        folder: "file:///run/marble-user/direct-kms"
        nameFilters: ["refresh.animate"]
        showDirs: false
    }
    Rectangle {
        id: marbleRefreshBlock
        width: 160
        height: 48
        y: root.height / 2
        color: "#53d8ae"
        z: 9999
        visible: marbleRefreshRequests.count > 0
        SequentialAnimation {
            running: marbleRefreshBlock.visible
            loops: Animation.Infinite
            XAnimator {
                target: marbleRefreshBlock
                from: 25
                to: root.width - marbleRefreshBlock.width - 25
                duration: 520
            }
            XAnimator {
                target: marbleRefreshBlock
                from: root.width - marbleRefreshBlock.width - 25
                to: 25
                duration: 520
            }
        }
    }
QML
        mv "$compositor.marble" "$compositor"
    fi
fi
"$run_as" mkdir -p "$HOME/.config"
"$run_as" touch "$HOME/.config/jolla-startupwizard-usersession-done"

"$run_as" /usr/libexec/dconf-service > "$work/lipstick-dconf.log" 2>&1 &
services="$! $services"
QT_QPA_PLATFORM=offscreen "$run_as" /usr/bin/ambienced > "$work/lipstick-ambience.log" 2>&1 &
services="$! $services"
/usr/sbin/mce --force-stderr > "$work/lipstick-mce.log" 2>&1 &
services="$! $services"
"$run_as" /usr/lib64/qt5/plugins/devicelock/encsfa --daemon > "$work/lipstick-lock.log" 2>&1 &
services="$! $services"
wait_name session ca.desrt.dconf
wait_name system com.nokia.mce
wait_name system org.nemomobile.devicelock
if [ "$proximity_config" = 1 ]; then
    # This build has no proximity sensor provider.
    if dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request \
        com.nokia.mce.request.set_config string:/system/osso/dsm/proximity/ps_enabled variant:boolean:false |
        grep -q 'boolean true'; then
        : > /run/marble-native-power-ready
    fi
fi
"$run_as" dconf write /desktop/lipstick-jolla-home/pinned_launcher_hint_count 2
dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request \
    com.nokia.mce.request.set_config string:/system/osso/dsm/display/display_never_blank variant:int32:1 |
    grep -q 'boolean true'
dbus-send --system --print-reply --dest=com.nokia.mce /com/nokia/mce/request \
    com.nokia.mce.request.req_display_state_on >/dev/null

export WAYLAND_DISPLAY=wayland-sailfish-lipstick QT_QPA_PLATFORM=wayland
export QT_IM_MODULE=Maliit
if [ "${GALLIUM_DRIVER:-}" = zink ]; then
    # Lipstick's Qt Wayland server accepts SHM from nested clients.
    # Keep Vulkan rendering and use the WSI readback path for those clients.
    MESA_VK_WSI_DEBUG=sw "$run_as" dbus-update-activation-environment WAYLAND_DISPLAY \
        LD_LIBRARY_PATH QT_QPA_PLATFORM QT_WAYLAND_DISABLE_WINDOWDECORATION QSG_INFO \
        LIBGL_DRIVERS_PATH GALLIUM_DRIVER MESA_LOADER_DRIVER_OVERRIDE VK_DRIVER_FILES VK_ICD_FILENAMES \
        MESA_VK_WSI_DEBUG QT_IM_MODULE
else
    QT_WAYLAND_CLIENT_BUFFER_INTEGRATION=shm QT_QUICK_BACKEND=software MESA_VK_WSI_DEBUG=sw \
        "$run_as" dbus-update-activation-environment WAYLAND_DISPLAY \
        LD_LIBRARY_PATH QT_QPA_PLATFORM QT_WAYLAND_DISABLE_WINDOWDECORATION \
        QT_WAYLAND_CLIENT_BUFFER_INTEGRATION QT_QUICK_BACKEND LIBGL_ALWAYS_SOFTWARE \
        LIBGL_DRIVERS_PATH GALLIUM_DRIVER __EGL_VENDOR_LIBRARY_FILENAMES MESA_VK_WSI_DEBUG QT_IM_MODULE
fi
if [ "$direct_kms" = 1 ]; then
    if [ -f /marble-direct-qt/measure-refresh ]; then export MARBLE_QT_KMS_TIMING=1; fi
    QT_QPA_PLATFORM=eglfs QT_QPA_EGLFS_INTEGRATION=eglfs_kms \
        QT_QPA_EGLFS_KMS_CONFIG=/marble-direct-qt/kms.json QT_QPA_EGLFS_HIDECURSOR=1 \
        QT_PLUGIN_PATH=/marble-direct-qt/plugins QT_DEBUG_PLUGINS=1 EGL_PLATFORM=drm \
        LD_LIBRARY_PATH="$LD_LIBRARY_PATH:/marble-direct-qt/lib" \
        "$run_as" /usr/bin/lipstick > "$work/lipstick-client.log" 2>&1 &
else
    "$run_as" /marble-gfx/bin/wayland-parent "$parent_socket" /usr/bin/lipstick \
        > "$work/lipstick-client.log" 2>&1 &
fi
app=$!
services="$app $services"
wait_name system org.nemomobile.compositor
kill -0 "$app"
if [ "$direct_kms" = 1 ]; then
    printf '%s\n' 'marble_native_lipstick=running|display=eglfs-kms' > "$work/lipstick-readiness"
else
    printf '%s\n' 'marble_native_lipstick=running|wayland_parent=drm' > "$work/lipstick-readiness"
fi
result=0
wait "$app" || result=$?
printf 'marble_native_lipstick=exited|pid=%s|status=%s\n' "$app" "$result"
exit "$result"
