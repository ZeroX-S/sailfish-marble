#!/bin/sh
# Run against the installed Sailfish tree, in the build chroot and HVF guest.
set -eu
release=${1:?missing kernel release}

owned_by() {
    test -f "$1"
    test "$(rpm -qf --qf '%{NAME}\n' "$1")" = "$2"
}

icd=/usr/share/vulkan/icd.d/marble-freedreno.json
owned_by "$icd" adaptation-marble-graphics
test "$(readlink "$icd")" = /marble-gpu/share/vulkan/icd.d/marble-freedreno.json
grep -Eq '"library_path"[[:space:]]*:[[:space:]]*"/marble-gpu/lib/libvulkan_freedreno\.so"' "$icd"
owned_by /marble-gpu/lib/libvulkan_freedreno.so adaptation-marble-graphics
echo 'marble_v5_icd=pass|standard-search-path|driver=freedreno'

for entry in \
    80-marble-goodix-fingerprint.rules:adaptation-marble-fingerprint \
    80-marble-ir.rules:adaptation-marble-ir \
    96-marble-jack.rules:adaptation-marble-audio \
    99-marble-haptics-fifo.rules:adaptation-marble-haptics \
    99-marble-hw.rules:droid-config-marble \
    99-marble-peripherals.rules:droid-config-marble; do
    owned_by "/lib/udev/rules.d/${entry%:*}" "${entry#*:}"
done
if test -d /usr/lib/udev/rules.d; then
    test -z "$(find /usr/lib/udev/rules.d -mindepth 1 ! -type d -print)"
fi
echo 'marble_v5_udev=pass|vendor-rules=6'

for path in /usr/local/libexec/marble-busybox /usr/local/libexec/marble-busybox.d/busybox; do
    owned_by "$path" adaptation-marble-usb-moded
    test "$(stat -c %a "$path")" = 755
done
/usr/local/libexec/marble-busybox timeout 1 true
echo 'marble_v5_busybox=pass|timeout=0'

module="/lib/modules/$release/extra/marble/goodix_tee.ko"
owned_by "$module" droid-hal-marble-kernel-modules
test "$(/sbin/modinfo -k "$release" -n goodix_tee)" = "$module"
test "$(find "/lib/modules/$release" -type f -name '*.ko' | wc -l)" -eq 235
echo 'marble_v5_modules=pass|goodix_tee=modinfo|count=235'

modem=/usr/libexec/marble-modem
owned_by "$modem/modem-control" adaptation-marble-modem
/bin/sh -n "$modem/modem-control"
grep -Fq 'read -r mount_id expected mount_root extra < "$state/mount-$p"' "$modem/modem-control"
grep -Fq 'cat "$state/$p"' "$modem/modem-control"
echo 'marble_v5_modem_receipts=pass|standalone-and-legacy'

owned_by /usr/bin/binder-list libgbinder-tools
test -x /usr/bin/binder-list
echo 'marble_v5_binder_list=pass'

owned_by "$modem/run-hal" adaptation-marble-modem
/bin/sh -n "$modem/run-hal"
grep -Fxq 'for dir in bin etc lib64; do' "$modem/run-hal"
grep -Fxq '    bind "$sys/$dir" "system/$dir"' "$modem/run-hal"
grep -Fxq '    bind "$sys/build.prop" system/build.prop' "$modem/run-hal"
grep -Fxq 'ln -s /vendor "$root/system/vendor"' "$modem/run-hal"
grep -Fxq 'ln -s /system_ext "$root/system/system_ext"' "$modem/run-hal"
grep -Fxq 'ln -s /system/etc "$root/etc"' "$modem/run-hal"
echo 'marble_v5_radio_root=pass|system-bind-layout|vendor-alias'

binder_config=/etc/ofono/binder.d/90-marble-binder.conf
owned_by "$binder_config" adaptation-marble-modem
owned_by /etc/ofono/binder.d/99-marble-volte-v1.conf adaptation-marble-modem
for line in 'ExpectSlots=slot1,slot2' '[slot1]' path=/ril_0 slot=0 '[slot2]' path=/ril_1 slot=1 \
    3GLTEHandover=false SetRadioCapability=off radioInterface=1.5 useDataProfiles=true preferLteSignalStrength=true; do
    grep -Fxq "$line" "$binder_config"
done
echo 'marble_v5_binder_config=pass|two-slots|volte'

test "$(head -n 1 /etc/dsme/modules.conf)" = heartbeat.so
echo 'marble_v5_dsme_config=pass|heartbeat.so'

controller=/usr/local/libexec/marble-usb-controller
dropin=/usr/lib/systemd/system/usb-moded.service.d/99-marble-controller.conf
grep -Fxq 'After=sys-kernel-config.mount marble-usb-ecm.service marble-hw-prep.service' "$dropin"
grep -Fxq '    if [ "$udc" = a600000.dwc3 ]; then' "$controller"
grep -Fxq '        usb_online=/sys/class/power_supply/usb/online' "$controller"
grep -Fq 'read -r online < "$usb_online"' "$controller"
/bin/sh -n "$controller"
grep -Fxq 'Path=*pci-0000:01:00.0' /usr/lib/systemd/network/90-marble-wlan-name.link
profile=/etc/sailjail/permissions/marble-wayland-client.inc
grep -Fxq 'env QT_QPA_GENERIC_PLUGINS=marblecoveralpha' "$profile"
grep -Fxq 'env GALLIUM_DRIVER=zink' "$profile"
grep -Fxq 'env QT_QPA_PLATFORM=wayland' "$profile"
echo 'marble_v5_cold_boot_config=pass|usb-adsp|wlan-id-path|wayland-cover-alpha'

set -- libgbinder-tools jolla-settings-system-nfc sailfish-nfcshare jolla-settings-networking-multisim \
    sailfish-components-contacts-qt5 voicecall-ui-jolla buteo-syncfw-qt5 commhistory-daemon \
    contactsd kf5-calendarcore libcommhistory-qt5-declarative libcommhistory-qt5-tools libical \
    libqmfclient1-qt5 libwbxml2 mkcal-qt5 nemo-qml-plugin-messages-internal-qt5 \
    provisioning-service telepathy-mission-control telepathy-ring vault voicecall-qt5-plugin-voicecall-filter
rpm -q "$@"
verification=$(rpm -V "$@") || { printf '%s\n' "$verification" >&2; exit 1; }
test -z "$verification"
echo "marble_v5_stock_rpms=pass|rpm-verify=$#"

dt2w=/usr/local/libexec/marble-dt2w-bridge
owned_by "$dt2w" droid-config-marble
owned_by /usr/local/libexec/marble-dt2w-daemon droid-config-marble
test -x "$dt2w" && test -x /usr/local/libexec/marble-dt2w-daemon
test -x /usr/bin/busctl
owned_by /usr/lib64/mce/modules/doubletap.so mce
grep -Fxq 'ExecStart=/usr/local/libexec/marble-dt2w-daemon' /usr/lib/systemd/system/marble-dt2w.service
grep -Fxq '/system/osso/dsm/doubletap/mode=1' /etc/mce/90-marble-dt2w.conf
grep -Fxq '/system/osso/dsm/powerkey/actions_gesture4=unblank' /etc/mce/90-marble-dt2w.conf
grep -Fxq 'ControlPath=/sys/class/touch/touch_dev/gesture_double_tap_enabled' /etc/mce/90-marble-dt2w.ini
for conf in /etc/mce/90-marble.ini /etc/mce/91-marble-usb-moded.ini; do
    grep -Eq '^Modules=.*;doubletap(;|$)' "$conf"
done
echo 'marble_v6_dt2w=pass|daemon,bridge,busctl,mce-doubletap'

owned_by /etc/marble-usb-moded/confirmed adaptation-marble-usb-moded
grep -Fxq 'OnFailure=marble-usb-ecm-fallback.service' "$dropin"
grep -Fxq 'ConditionPathExists=!/etc/marble-usb-moded/confirmed' \
    /usr/lib/systemd/system/marble-usb-moded-trial.timer
echo 'marble_v6_usb_config=pass|confirmed|charger-online|failure-fallback'

for unit in marble-dt2w.service marble-camera-hal.service marble-camera-hal.socket \
    marble-camera-mdm.path marble-fp-hal.service marble-fingerprint-ready.path; do
    test "$(systemctl is-enabled "$unit")" = enabled
done
echo 'marble_v6_hardware_presets=pass|dt2w,camera,mdm,fingerprint'

camera=/usr/libexec/marble-camera-capture-v3/camera
camera_probe=$camera/probe-camera-frames.sh
owned_by /usr/lib64/gstreamer-1.0/libgstmarblecamera.so adaptation-marble-camera
owned_by /usr/lib64/qt5/plugins/video/declarativevideobackend/libgstmarblevideobackend.so adaptation-marble-camera
owned_by /var/lib/environment/nemo/80-marble-camera.conf adaptation-marble-camera
owned_by "$camera_probe" adaptation-marble-camera
grep -Fxq 'QT_GSTREAMER_CAMERABIN_SRC=marblecamerabin' /var/lib/environment/nemo/80-marble-camera.conf
grep -Fxq 'QT_GSTREAMER_CAMERABIN_VIDEOSRC=marblecamsrc' /var/lib/environment/nemo/80-marble-camera.conf
test -x "$camera_probe" && test -x "$camera/check-camera-grant"
grep -Fq 'ln -s /vendor "$android/system/vendor"' "$camera_probe"
grep -Fq 'ln -s /system_ext "$android/system/system_ext"' "$camera_probe"
grep -Eq '^[[:space:]]*library=libstagefright_foundation[.]so$' "$camera_probe"
awk '!/^[[:space:]]*#/ && /libbinder[.]so/ { exit 1 }' "$camera_probe" || {
    echo 'marble_v7_camera_vendor_binder=fail|probe-references-libbinder.so' >&2
    exit 1
}
echo 'marble_v7_camera_vendor_binder=pass|framework-overlay=libstagefright_foundation.so'
grep -Fxq '/run/marble-camera-mdm/camera-access' /usr/share/sailfish-policy/camera_devices.conf
for module in Amber/QrFilter Nemo/DBus Nemo/FileManager Nemo/Thumbnailer QtMultimedia QtQuick.2 \
    QtQuick/Window.2 Sailfish/Silica com/jolla/camera; do
    test -s "/usr/lib64/qt5/qml/$module/qmldir"
done
echo 'marble_v6_camera_config=pass|plugins,android-aliases,camera-policy,qml-imports'

for path in /usr/bin/jolla-startupwizard /usr/bin/jolla-startupwizard-pre-user-session \
    /usr/lib/systemd/user/jolla-startupwizard.service \
    /usr/lib/systemd/user/jolla-startupwizard-pre-user-session.service \
    /usr/share/jolla-startupwizard/main.qml /usr/share/jolla-startupwizard-pre-user-session/main.qml; do
    owned_by "$path" jolla-startupwizard
done
test -x /usr/bin/jolla-startupwizard && test -x /usr/bin/jolla-startupwizard-pre-user-session
test -L /usr/lib/systemd/user/pre-user-session.target.wants/jolla-startupwizard-pre-user-session.service
test -L /usr/lib/systemd/user/user-session.target.wants/jolla-startupwizard.service
rpm -q sailfish-devicelock-fpd sailfish-tutorial-default >/dev/null
encpartition=/usr/lib64/qt5/plugins/devicelock/encpartition
owned_by "$encpartition" sailfish-devicelock-fpd
test "$(readlink "$encpartition")" = encsfa-fpd
test -x "$encpartition"
echo 'marble_v6_wizard=pass|stock-units,binaries,qml,device-lock,tutorial'

for app in jolla-settings jolla-camera voicecall-ui jolla-messages jolla-contacts jolla-gallery \
    sailfish-browser jolla-clock jolla-calculator jolla-calendar jolla-notes jolla-mediaplayer \
    jolla-email sailfish-filemanager sailfish-office sailfish-weather store-client; do
    test -s "/usr/share/applications/$app.desktop"
    rpm -qf "/usr/share/applications/$app.desktop"
done
for entry in bluetooth mobile tethering vpn emergency gps orientation flashlight nfc developermode \
    accounts sideloading reset sailfishos gestures transferui backup; do
    test -s "/usr/share/jolla-settings/entries/$entry.json"
    rpm -qf "/usr/share/jolla-settings/entries/$entry.json"
done
echo 'marble_v6_ux=pass|apps=17|settings=17'

owned_by /usr/share/jolla-supported-languages/zh_cn.conf sailfish-locale
for catalog in startupwizard settings-system sailfishsilica-qt5 jolla-camera tutorial; do
    owned_by "/usr/share/translations/$catalog-zh_CN.qm" all-translations-pack
done
for layout in zh_cn_pinyin.qml zh_cn_stroke_simplified.qml; do
    owned_by "/usr/share/maliit/plugins/com/jolla/layouts/$layout" jolla-keyboard-layout-chinese
done
owned_by /usr/share/jolla-preload/ambience/ambience-default.conf sailfish-content-ambiences-default-default-ambience
rpm -q tt9-dictionary-zh-cn sailfish-content-ambiences-default connman-plugin-vpn-wireguard >/dev/null
owned_by /usr/share/keypad/zh-CN.sqlite tt9-dictionary-zh-cn
owned_by /usr/lib64/qt5/qml/com/jolla/keypad/qmldir jolla-keyboard-keypad
owned_by /usr/share/maliit/plugins/com/jolla/handlers/MarblePinyinInputHandler.qml droid-config-marble
test "$(readlink /usr/share/maliit/plugins/com/jolla/layouts/marble_zh_cn_pinyin.qml)" = zh_cn_pinyin.qml
xt9=/usr/share/maliit/plugins/com/jolla/handlers/Xt9CpInputHandler.qml
owned_by "$xt9" droid-config-marble
test "$(readlink "$xt9")" = MarblePinyinInputHandler.qml
echo 'marble_v6_locale=pass|zh_CN,pinyin,stroke,tt9,ambiences,wireguard'

ambiences=/usr/share/ambience
for name in affection air airy earth fire flare flow fresh glacial harmony intense origami party \
    rolling ruska sailfish3 sailfish5-2 sailfish5 sailing salamander silent urban vigorous water work; do
    test -s "$ambiences/$name/$name.ambience"
done
for name in inari-blue kaamos-black snow-white; do
    owned_by "$ambiences/$name/$name.ambience" sailfish-content-ambiences-2026
done
owned_by "$ambiences/breeze/breeze.ambience" sailfish-content-ambiences-default-breeze
set -- "$ambiences"/*/*.ambience
test "$#" -eq 29
verification=$(rpm -V sailfish-content-ambiences-2026 sailfish-content-ambiences-default-breeze) || {
    printf '%s\n' "$verification" >&2
    exit 1
}
test -z "$verification"
echo 'marble_v7_ambiences=pass|count=29|stock-rpm-verify=2'

owned_by /usr/bin/fingerterm fingerterm
owned_by /usr/share/applications/fingerterm.desktop fingerterm
owned_by /usr/share/translations/fingerterm-zh_CN.qm all-translations-pack
owned_by /usr/share/dbus-1/system-services/org.nemo.passwordmanager.service nemo-password-manager
set -- /var/lib/jolla-developer-mode/preloaded/jolla-developer-mode-*.rpm
test "$#" -eq 1
owned_by "$1" jolla-developer-mode-preload
test "$(rpm -qp --qf '%{NAME}\n' "$1")" = jolla-developer-mode
rpm -q jolla-developer-mode-profile openssh openssh-clients openssh-server PackageKit >/dev/null
test "$(systemctl is-enabled sshd.service || :)" = disabled
test "$(systemctl is-enabled sshd.socket || :)" = disabled
for unit in sshd-keys.service sshd.socket; do
    test "$(readlink "/usr/local/lib/systemd/system/actdead-pre.target.wants/$unit")" = /dev/null
done
test -z "$(find /etc/ssh /root /home -name 'ssh_host_*' -o -name authorized_keys)"
echo 'marble_v7_dev_preload=pass|offline-rpm,packagekit,passwordmanager,openssh,fingerterm|sshd-disabled,keys-absent'

ssu_fail() {
    printf 'marble_v7_ssu=fail|%s\n' "$1" >&2
    exit 1
}

ssu_ini=/etc/ssu/ssu.ini
test -f "$ssu_ini" || ssu_fail 'config=missing'
test "$(stat -c '%U:%G %a' "$ssu_ini")" = 'root:ssu 664' || ssu_fail 'config=ownership-or-mode'
test ! -e "$ssu_ini.rpmnew" && test ! -L "$ssu_ini.rpmnew" || ssu_fail 'config=stale-rpmnew'
for entry in configVersion=15 arch=aarch64 brand=Jolla domain=sales flavour=release \
    deviceMode=4 registered=false release=5.3.0.22 credentials-scope=jolla credentials-ttl=1800 \
    credentials-url-jolla=https://download-internal.jollamobile.com \
    credentials-url-store=https://store-repository.jolla.com default-rnd-domain=jolla; do
    grep -Fxq "$entry" "$ssu_ini" || ssu_fail "config=missing-${entry%%=*}"
done
if grep -Eq '^[[:space:]]*(release[[:space:]]*=[[:space:]]*latest[[:space:]]*$|\[credentials-store\])' "$ssu_ini"; then
    ssu_fail 'config=latest-or-credentials'
fi

# Status also prints the device UID. Keep the command output out of the evidence.
ssu_status=$(/usr/bin/ssu status 2>/dev/null) || ssu_fail 'status=command-failed'
printf '%s\n' "$ssu_status" | grep -Fxq 'Release: 5.3.0.22' || ssu_fail 'status=release'
printf '%s\n' "$ssu_status" | grep -Fxq 'Device registration status: not registered' || ssu_fail 'status=registration'
ssu_repos=$(/usr/bin/ssu lr 2>/dev/null) || ssu_fail 'repos=command-failed'
case "$ssu_repos" in
    */latest/*|*version=latest*) ssu_fail 'repos=unpinned' ;;
esac
for repo in adaptation-common apps hotfixes jolla store; do
    repo_file=/etc/zypp/repos.d/ssu_${repo}_release.repo
    grep -Fxq 'enabled=1' "$repo_file" || ssu_fail "repo=$repo|file=missing-or-disabled"
    case "$repo" in
        store) ssu_pin='[?&]version=5[.]3[.]0[.]22(&|$)' ;;
        *) ssu_pin='/5[.]3[.]0[.]22/' ;;
    esac
    printf '%s\n' "$ssu_repos" | awk -v repo="$repo" -v pin="$ssu_pin" '
        $1 == "-" && $2 == repo && $3 == "..." && $4 ~ /^https:\/\// && $4 ~ pin { found = 1 }
        END { exit !found }
    ' || ssu_fail "repo=$repo|url=missing-release"
done

ssu_warning=$(/usr/bin/ssu-sysinfo --has-hw-feature=Feature_Battery 2>&1 >/dev/null) || ssu_fail 'sysinfo=battery-check-failed'
case "$ssu_warning" in
    *'expected ssu config version 15'*) ssu_fail 'sysinfo=config-version-warning' ;;
esac
echo 'marble_v7_ssu=pass|release=5.3.0.22|domain=sales|repos=5|registered=false'

set -- sailfish-content-graphics-default-z2.0 sailfish-content-graphics-closed-z2.0
rpm -q "$@" >/dev/null
icon_dir=/usr/share/themes/sailfish-default/silica/z2.0/icons
stock_icons=$(rpm -ql "$@" | awk -v prefix="$icon_dir/" 'index($0, prefix) == 1' | sort -u | wc -l)
test "$stock_icons" -eq 561
icons=$(find "$icon_dir" -type f | wc -l)
test "$icons" -ge "$stock_icons"
rpm -V "$@"
screen=/etc/dconf/db/vendor.d/90-marble-screen
grep -Fx 'theme_pixel_ratio=2.0' "$screen"
grep -Fx "theme_icon_subdir='z2.0'" "$screen"
echo "marble_v7_theme_files=pass|z2.0|icons=$icons|stock-theme-icons=$stock_icons"

id radio
test "$(getent passwd radio | cut -d: -f6,7)" = /var/empty:/sbin/nologin
id -nG radio | tr ' ' '\n' | grep -Fx sailfish-radio
geoclue=/usr/lib/systemd/system/marble-geoclue@.service
owned_by "$geoclue" adaptation-marble-gnss
grep -Fx 'BindsTo=marble-radio-hal.service user@%i.service' "$geoclue"
grep -Fx 'After=marble-radio-hal.service user@%i.service' "$geoclue"
grep -E '^ExecStartPre=.*test -S /run/user/%i/dbus/user_bus_socket' "$geoclue"
grep -Fx 'Restart=no' "$geoclue"
grep -Fx 'ExecStart=/usr/libexec/geoclue-hybris' "$geoclue"
grep -Fx 'BindPaths=/run/marble-p3-hal/binderfs/hwbinder:/dev/hwbinder' "$geoclue"
grep -Fx 'BindPaths=/run/marble-p3-hal/binderfs/binder:/dev/binder' "$geoclue"
grep -Fx 'BindReadOnlyPaths=/usr/libexec/marble-modem/gbinder.conf:/etc/gbinder.conf' "$geoclue"
if grep -Eq '^(WantedBy|RequiredBy)=' "$geoclue"; then exit 1; fi
test ! -L /etc/systemd/system/marble-radio-hal.service.wants/marble-geoclue@100000.service
bridge=/usr/lib/systemd/system/marble-geoclue-bridge.socket
owned_by "$bridge" adaptation-marble-gnss
owned_by /usr/lib/systemd/system/marble-geoclue-bridge@.service adaptation-marble-gnss
owned_by /usr/lib/systemd/user/geoclue-providers-hybris.service.d/90-marble.conf adaptation-marble-gnss
owned_by /usr/libexec/marble-geoclue/bridge adaptation-marble-gnss
grep -Fx 'ListenStream=/run/marble-geoclue/bridge.sock' "$bridge"
grep -Fx 'Accept=yes' "$bridge"
grep -Fx 'enable marble-geoclue-bridge.socket' /usr/lib/systemd/system-preset/80-marble.preset
systemctl --root=/ is-enabled marble-geoclue-bridge.socket
if test -d /run/systemd/system; then
    systemctl is-active --quiet marble-geoclue-bridge.socket
    systemctl --failed --no-legend --no-pager > /run/marble-clean-flash-failed
    test ! -s /run/marble-clean-flash-failed
fi
owned_by /usr/lib64/qt5/qml/org/nemomobile/socialcache/qmldir libsocialcache-qml-plugin
rpm -q libsocialcache >/dev/null
echo 'marble_v7_services=pass|radio,geoclue-on-demand,socialcache'
echo 'marble_v8_geoclue_config=pass|private-binder|socket-enabled|restart=no'

for path in /var/lib/environment/nemo/90-marble-soup.conf /usr/lib/environment.d/90-marble-soup.conf; do
    owned_by "$path" droid-config-marble
    grep -Fx 'SOUP_FORCE_HTTP1=1' "$path"
done
grep -Fx 'DefaultEnvironment=SOUP_FORCE_HTTP1=1' /usr/lib/systemd/user.conf.d/90-marble-soup.conf
grep -Fx 'export SOUP_FORCE_HTTP1=1' /etc/profile.d/90-marble-soup.sh
profile=/etc/sailjail/permissions/marble-wayland-client.inc
grep -Fx 'env SOUP_FORCE_HTTP1=1' "$profile"
echo 'marble_v8_http1_config=pass|nemo,environment.d,user.conf.d,profile.d,sailjail'

graphics=/usr/lib/environment.d/80-marble-qt.conf
manager=/usr/lib/systemd/user.conf.d/80-marble-qt.conf
owned_by "$graphics" adaptation-marble-graphics
owned_by "$manager" adaptation-marble-graphics
for value in MESA_VK_WSI_DEBUG=sw GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink \
    LIBGL_DRIVERS_PATH=/marble-gpu/lib/dri \
    VK_DRIVER_FILES=/marble-gpu/share/vulkan/icd.d/marble-freedreno.json \
    VK_ICD_FILENAMES=/marble-gpu/share/vulkan/icd.d/marble-freedreno.json \
    QSG_RENDER_LOOP=threaded QT_QPA_GENERIC_PLUGINS=marblecoveralpha; do
    grep -Fx "$value" "$graphics"
    grep -Fx "$value" /etc/sysconfig/nemo-mobile-hw
    grep -Fx "env $value" "$profile"
    sed -n 's/^DefaultEnvironment=//p' "$manager" | tr ' ' '\n' | grep -Fx "$value"
done
grep -Fx 'UnsetEnvironment=MESA_VK_WSI_DEBUG' /usr/lib/systemd/user/lipstick.service.d/95-marble-kms.conf
echo 'marble_v8_graphics_config=pass|client-variables=8|lipstick-wsi=unset'

mce=/etc/mce/90-marble.ini
owned_by "$mce" droid-config-marble
awk '
    /^\[/ { evdev = ($0 == "[EVDEV_TYPE]") }
    evdev && $0 == "pmic_pwrkey=INPUT" { power = 1 }
    evdev && $0 == "b0006v0000p0000=IGNORE" { sensor = 1 }
    END { exit !(power && sensor) }
' "$mce"
echo 'marble_v8_mce=pass|EVDEV_TYPE|pmic_pwrkey=INPUT|b0006v0000p0000=IGNORE'

connman=/etc/connman/main.conf.d/90-marble.conf
owned_by "$connman" droid-config-marble
grep -Fx 'SingleConnectedTechnology = false' "$connman"
grep -Fx 'PreferredTechnologies = wifi,ethernet,cellular,bluetooth' "$connman"
echo 'marble_v8_connman_config=pass|SingleConnectedTechnology=false|PreferredTechnologies=wifi,ethernet,cellular,bluetooth'

gallery=jolla-gallery-extensions
owned_by /usr/lib64/qt5/qml/com/jolla/gallery/extensions/qmldir "$gallery"
rpm -q "$gallery"
verification=$(rpm -V "$gallery") || { printf '%s\n' "$verification" >&2; exit 1; }
test -z "$verification"
echo 'marble_v8_gallery_extensions=pass|rpm-verify=empty|qml-module=owned'

test "$(stat -c %a /usr/bin/sailjail)" = 2755
test "$(stat -c %a /usr/bin/firejail)" = 4755
mesa=$(rpm -qa 'mesa-llvmpipe-*')
test -n "$mesa"
verification=$(rpm -V sailjail sailjail-permissions firejail $mesa \
    sailfish-devicelock-fpd sailfish-devicelock-libs jolla-keyboard \
    jolla-keyboard-layout-chinese lipstick-qt5 lipstick-jolla-home-qt5 jolla-settings-system) || { printf '%s\n' "$verification" >&2; exit 1; }
test -z "$verification"
echo 'marble_v7_stock_protected=pass|sailjail=02755,firejail=04755|mesa,devicelock,keyboard,lipstick,settings-system'

owned_by /lib/udev/rules.d/99-marble-userdata.rules droid-config-marble
owned_by /usr/share/jolla-settings/pages/about/components/MemInfoItem.qml jolla-settings-system
owned_by /usr/share/jolla-settings/pages/storage/storage.qml jolla-settings-system
owned_by /usr/lib64/libsystemsettings.so.0.11.3 nemo-qml-plugin-systemsettings
owned_by /usr/lib64/qt5/qml/org/nemomobile/systemsettings/libnemosystemsettings.so nemo-qml-plugin-systemsettings
owned_by /usr/libexec/udisks2/udisksd udisks2
test "$(readlink /etc/mtab)" = ../proc/self/mounts
verification=$(rpm -V nemo-qml-plugin-systemsettings udisks2 libudisks2) || {
    printf '%s\n' "$verification" >&2
    exit 1
}
test -z "$verification"
echo 'marble_v9_storage_rpms=pass|Marble-udev-rule=owned|nemo-systemsettings,udisks2,libudisks2=rpm-verify-empty'

if test -d /run/systemd/system; then
    # Check the kernel layout before the user-session QML gate reads /etc/mtab.
    root_dev=$(findmnt -nr -M / -o MAJ:MIN)
    test -n "$root_dev"
    test "$(findmnt -nr -M /home -o MAJ:MIN)" = "$root_dev"
    awk -v dev="$root_dev" '
        $5 == "/" { root += ($3 == dev && $4 == "/") }
        $5 == "/home" { home += ($3 == dev && $4 == "/home") }
        END { exit !(root == 1 && home == 1) }
    ' /proc/self/mountinfo
    echo 'marble_v9_storage_mounts=pass|root-home=same-ext4|home=bind'
fi
