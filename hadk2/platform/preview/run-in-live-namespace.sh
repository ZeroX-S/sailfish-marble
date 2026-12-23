#!/system/bin/sh
set -eu

base=$1
group=$2
port=$3
token=$4
mode=${5:-settings}
root=$base/root
printf '%s\n' "$$" > "$group/cgroup.procs"
"$base/mount-helper" private

case "$mode" in
    settings)
        settings="$root/usr/share/jolla-settings/settings.qml"
        grep -Fqx '    cover: Qt.resolvedUrl("pages/SettingsCover.qml")' "$settings"
        sed 's/^    cover: Qt.resolvedUrl("pages\/SettingsCover\.qml")$/    cover: null/' \
            "$settings" > "$base/preview-settings.qml"
        chmod 0644 "$base/preview-settings.qml"
        "$base/mount-helper" ro "$base/preview-settings.qml" "$settings"
        ;;
    lipstick)
        files="$base/lipstick-preview-config"
        mkdir -p "$files/systemd/boot-status" "$files/systemd/seats" "$files/systemd/sessions" \
            "$root/run/systemd" "$root/etc/mce"
        touch "$files/systemd/boot-status/init-done" "$root/etc/mce/99-marble-preview.ini"
        printf '%s\n' SESSIONS=marble UIDS=100000 ACTIVE=marble ACTIVE_UID=100000 CAN_GRAPHICAL=1 \
            > "$files/systemd/seats/seat0"
        printf '%s\n' ACTIVE=1 STATE=active UID=100000 USER=defaultuser SEAT=seat0 TYPE=wayland CLASS=user \
            > "$files/systemd/sessions/marble"
        printf '%s\n' '[Modules]' 'ModulePath=/usr/lib64/mce/modules' 'Modules=display' \
            > "$files/mce.ini"
        lock="$root/usr/share/lipstick-jolla-home-qt5/lockscreen/LockScreen.qml"
        # This guest has no access to the Android modem or SIM.
        grep -Fq 'PinQueryAgent.simStatus != PinQueryAgent.SimUndefined' "$lock"
        sed 's/PinQueryAgent\.simStatus/PinQueryAgent.NoSim/g' "$lock" > "$files/LockScreen.qml"
        chmod 0644 "$files/mce.ini" "$files/LockScreen.qml"
        "$base/mount-helper" ro "$files/systemd" "$root/run/systemd"
        "$base/mount-helper" ro "$files/mce.ini" "$root/etc/mce/99-marble-preview.ini"
        "$base/mount-helper" ro "$files/LockScreen.qml" "$lock"
        ;;
    *) exit 2 ;;
esac

exec /system/bin/chroot "$root" /usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin \
    /bin/sh /usr/local/libexec/marble-start-preview.sh "$port" "$token" "$mode"
