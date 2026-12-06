#!/bin/sh
set -eu
umask 022
export LC_ALL=C
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

fail() { printf '%s\n' "marble-std: $*" >&2; exit 1; }

pack=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=/
case $# in
    0) ;;
    2)
        [ "$1" = --root ] || fail 'Usage: install-marble-std.sh [--root DIRECTORY]'
        root=$(CDPATH='' cd -P "$2" && pwd)
        [ "$root" != / ] || fail 'Omit --root for a live installation.'
        ;;
    *) fail 'Usage: install-marble-std.sh [--root DIRECTORY]' ;;
esac
[ "$(id -u)" -eq 0 ] || fail 'Run as root.'
prefix=${root%/}
etc=$prefix/etc
system=$etc/systemd/system
release=5.10.245-gki-g992742f9cdcc
modules=$prefix/lib/modules/$release
payload=$pack/payload
grep -Fxq VERSION_ID=5.3.0.22 "$etc/sailfish-release" || fail 'Expected Sailfish OS 5.3.0.22.'
if [ "$root" = / ]; then
    [ "$(uname -r)" = "$release" ] && [ -f /run/marble-hardware ] &&
        [ -b /dev/sda31 ] &&
        awk '$5 == "/" && $0 ~ / - ext4 \/dev\/sda31 / { found=1 } END { exit !found }' /proc/self/mountinfo ||
        fail 'Expected the running Marble Sailfish system on the cust root (/dev/sda31).'
fi
(cd "$pack" && sha256sum -c SHA256SUMS >/dev/null)
(
    cd "$payload/lib/modules/$release/extra/marble"
    printf '%s\n' 'b3ef9b4c5aecbec269b08b2b45fcaffc51c9b414352eb4218453cc466c8cbd1d  qca_cld3_qca6490.ko' |
        sha256sum -c - >/dev/null
)

for bin in usr/bin/dconf usr/bin/firejail usr/bin/sailjaild usr/sbin/connmand     usr/sbin/wpa_supplicant usr/sbin/dsme usr/sbin/mce; do
    [ -x "$prefix/$bin" ] || fail "Missing packaged executable $bin"
done
for unit in dsme mce wpa_supplicant systemd-resolved connman sailjaild start-user-session autologin@ user@; do
    [ -f "$prefix/usr/lib/systemd/system/$unit.service" ] || fail "Missing packaged unit $unit.service"
done
command -v depmod >/dev/null 2>&1 || [ -x "$prefix/sbin/depmod" ] || fail 'Missing depmod.'
grep -Eq '^[[:space:]]*StorageRoot[[:space:]]*=[[:space:]]*/home/\.system/var/lib[[:space:]]*$' "$etc/connman/main.conf" ||
    fail 'Expected ConnMan’s packaged StorageRoot /home/.system/var/lib.'
if [ -L "$modules" ]; then
    [ "$(readlink "$modules")" = /usr/local/lib/marble-display-modules ] ||
        fail "Unexpected module directory link $modules"
fi

lock=$etc/.marble-std-install.lock
temp=
mkdir -m 0700 "$lock" || fail 'Another installer holds the target lock.'
cleanup() {
    [ -z "$temp" ] || rm -f "$temp"
    rmdir "$lock"
}
trap cleanup 0
trap 'exit 1' HUP INT TERM

stage() {
    destination=$1
    [ ! -d "$destination" ] || [ -L "$destination" ] || fail "Directory at file destination $destination"
    mkdir -p "${destination%/*}"
    temp=$(mktemp "${destination%/*}/.marble-std.XXXXXX")
}
publish() {
    chmod "$1" "$temp"
    if [ ! -L "$destination" ] && cmp -s "$temp" "$destination"; then
        chmod "$1" "$destination"
        rm -f "$temp"
    else
        # Remove a link explicitly so a link to a directory can never be an mv destination.
        [ ! -L "$destination" ] || rm -f "$destination"
        mv -f "$temp" "$destination"
    fi
    temp=
}
copy_file() {
    stage "$2"
    cat "$1" > "$temp"
    publish "$3"
}
link() {
    mkdir -p "${2%/*}"
    [ "$(readlink "$2" 2>/dev/null || :)" != "$1" ] || return 0
    [ ! -e "$2" ] || [ -L "$2" ] || fail "Unexpected file where symlink is required $2"
    rm -f "$2"
    ln -s "$1" "$2"
}

legacy=$prefix/var/lib/connman
storage=$prefix/home/.system/var/lib/connman
if [ -L "$legacy" ]; then
    case "$(readlink "$legacy")" in
        /home/.system/var/lib/connman|../../../home/.system/var/lib/connman) legacy=$storage ;;
        *) fail 'Unexpected legacy ConnMan storage link.' ;;
    esac
fi
[ ! -L "$storage" ] || fail 'Unexpected stock ConnMan storage link.'
mkdir -p -m 0700 "$storage"
# Copy missing data and leave the old store available to a restored root.
# The stock ConnMan directory remains private and existing stock profiles win.
migrate() (
    for source in "$1"/* "$1"/.[!.]* "$1"/..?*; do
        [ ! -L "$source" ] || continue
        target=$2/${source##*/}
        [ ! -L "$target" ] || continue
        if [ -d "$source" ]; then
            [ ! -f "$target" ] || continue
            mkdir -p -m 0700 "$target"
            migrate "$source" "$target"
        elif [ -f "$source" ] && [ ! -e "$target" ]; then
            copy_file "$source" "$target" 0600
        elif [ -f "$source" ] && [ -f "$target" ] &&
            [ "${source##*/}" = settings ] && [ "${source%/*}" != "$legacy" ]; then
            # The stock profile may exist before its credentials were saved.
            # Supply missing keys only within the matching service section.
            stage "$target"
            awk '
                BEGIN {
                    n = split("Passphrase Identity EAP CACert ClientCert PrivateKey PrivateKeyPassphrase Phase2", keys, " ")
                }
                FILENAME == ARGV[1] {
                    if (/^\[/) legacy = $0
                    if (/^[A-Za-z][A-Za-z0-9]*=/ && legacy != "") {
                        key = substr($0, 1, index($0, "=")-1)
                        saved[legacy, key] = $0
                    }
                    next
                }
                function complete() {
                    if (section == "") return
                    for (i = 1; i <= n; i++)
                        if (!seen[section, keys[i]] && (section, keys[i]) in saved)
                            print saved[section, keys[i]]
                }
                /^\[/ { complete(); section = $0 }
                /^[A-Za-z][A-Za-z0-9]*=/ { seen[section, substr($0, 1, index($0, "=")-1)] = 1 }
                { print }
                END { complete() }
            ' "$source" "$target" > "$temp"
            publish 0600
        fi
    done
)
if [ "$legacy" != "$storage" ] && [ -d "$legacy" ]; then migrate "$legacy" "$storage"; fi
# Stock Sailfish ConnMan runs with EnableLoginManager=true and switches storage
# to /home/defaultuser/.local/share/system/privileged/connman once uid 100000 logs in.
user_storage=$prefix/home/defaultuser/.local/share/system/privileged/connman
if [ -d "$prefix/home/defaultuser/.local/share/system/privileged" ] && [ ! -L "$user_storage" ]; then
    mkdir -p -m 0700 "$user_storage"
    migrate "$storage" "$user_storage"
    # With EnableLoginManager=true, keeping the same wifi_* profile in both system
    # StorageRoot and UserStorage causes ConnMan to collide at the same D-Bus path
    # and report State="idle" to Qt's ConnMan bearer plugin after login.
    for dup in "$user_storage"/wifi_*; do
        [ -d "$dup" ] || continue
        rm -rf "$storage/${dup##*/}"
    done
fi
# The clock policy is persisted by ConnMan at [global]/TimeUpdates.
# Copy any other saved global and per-technology settings first.
for store in "$storage" "$user_storage"; do
    [ -d "$store" ] || continue
    settings=$store/settings
    [ ! -L "$settings" ] || fail 'Unexpected ConnMan settings link.'
    stage "$settings"
    src=$settings
    [ -f "$src" ] || src=/dev/null
    awk '
        /^\[/ { global = ($0 == "[global]"); wifi = ($0 == "[WiFi]") }
        global && /^TimeUpdates[[:space:]]*=/ { next }
        wifi && /^Enable[[:space:]]*=/ { next }
        $0 == "[global]" && !inserted { print; print "TimeUpdates=auto"; inserted=1; next }
        $0 == "[WiFi]" && !wifi_on { print; print "Enable=true"; wifi_on=1; next }
        { print }
        END {
            if (!inserted) { print "[global]"; print "TimeUpdates=auto" }
            if (!wifi_on) { print "[WiFi]"; print "Enable=true" }
        }
    ' "$src" > "$temp"
    publish 0600
done

[ ! -L "$modules" ] || rm -f "$modules"
while IFS=' ' read -r digest file; do
    case "$file" in
        payload/*)
            relative=${file#payload/}
            case "$relative" in
                /*|../*|*/../*|*/..) fail "Invalid payload path $relative" ;;
            esac
            [ -f "$payload/$relative" ] && [ ! -L "$payload/$relative" ] || fail "Unexpected payload file $relative"
            target=$prefix/$relative
            case "$relative" in
                etc/connman/firewall.d/90-marble-usb0-firewall.conf)
                    if [ -f "$target" ] && grep -Eq -- '-i usb0[[:space:]]+-j ACCEPT([[:space:]]|$)' "$target"; then continue; fi
                    ;;
                usr/lib/locale/*) [ ! -f "$target" ] || continue ;;
            esac
            mode=0644
            [ ! -x "$payload/$relative" ] || mode=0755
            copy_file "$payload/$relative" "$target" "$mode"
            ;;
    esac
done < "$pack/SHA256SUMS"

while IFS=' ' read -r target relative; do
    [ -n "$target" ] && [ -n "$relative" ] || fail 'Invalid payload link manifest.'
    link "$target" "$prefix/$relative"
done < "$pack/SYMLINKS"

# Keep the stock name service and give Firejail a stable, regular stub file.
copy_file "$prefix/usr/lib/systemd/resolv.conf" "$etc/resolv.conf" 0644

# Enable stock DSME heartbeat and runlevel handling before loading the state machine.
dsme=$etc/dsme/modules.conf
for plugin in heartbeat runlevel state iphb; do
    [ -f "$prefix/usr/lib64/dsme/$plugin.so" ] || fail "Missing DSME plugin $plugin.so"
done
stage "$dsme"
awk '
    $0 == "heartbeat.so" || $0 == "runlevel.so" || $0 == "iphb.so" { next }
    BEGIN { print "heartbeat.so" }
    $0 == "state.so" && !state { print "runlevel.so"; state=1 }
    { print }
    END { if (!state) { print "runlevel.so"; print "state.so" }; print "iphb.so" }
' "$dsme" > "$temp"
publish 0644

permissions=$etc/sailjail/permissions
include='include /etc/sailjail/permissions/marble-wayland-client.inc'
for app in jolla-calculator jolla-clock jolla-notes jolla-contacts jolla-messages \
    jolla-weather sailfish-weather jolla-filemanager sailfish-filemanager; do
    profile=$permissions/$app.profile
    [ ! -L "$profile" ] || fail "Unexpected profile link $profile"
    if [ -f "$profile" ] && grep -Fxq "$include" "$profile"; then continue; fi
    stage "$profile"
    [ ! -f "$profile" ] || cat "$profile" > "$temp"
    printf '\n%s\n' "$include" >> "$temp"
    publish 0644
done
link /etc/marble-ffmemless.ini "$prefix/usr/share/ngfd/plugins.d/90-marble-ffmemless.ini"

# Align the icon setting with the installed stock asset package.
if [ ! -d "$prefix/usr/share/themes/sailfish-default/silica/z1.75/icons" ]; then
    theme=$etc/dconf/db/vendor.d/90-marble-screen
    stage "$theme"
    sed "s/^theme_icon_subdir=.*/theme_icon_subdir='z1.0'/" "$theme" > "$temp"
    publish 0644
    printf '%s\n' 'marble-std: Using packaged z1.0 icons until the stock z1.75 package is installed.'
fi

# Remove legacy launchers plus their activation paths. Keep prior packs and boot images.
for unit in marble-base.target marble-native-runtime.service marble-native-wlan.service \
    marble-native-lipstick.service marble-native-dsme.service marble-native-haptics.service \
    marble-runtime-check.service marble-usb-network.service marble-resolver.service marble-dt2w.path; do
    rm -f "$system/$unit" "$system"/*.wants/"$unit" "$system"/*.requires/"$unit"
    rm -rf "$system/$unit.d"
done
rm -rf "$system/marble-base.target.wants" "$system/marble-base.target.requires"
rm -f "$system/sailjaild.service.d/90-marble-session.conf" \
    "$system/usb-moded.service.d/90-marble-session.conf" \
    "$system/mce.service.d/90-marble-hardware.conf" \
    "$etc/systemd/user/lipstick.service.d/90-marble-kms.conf" \
    "$etc/mce/99-marble-ram-display.ini" "$etc/mce/99-marble-powerkey.conf" \
    "$etc/sysctl.d/90-marble-panic.conf" "$etc/connman/marble-native.conf" \
    "$etc/connman/firewall.d/90-marble-usb0.conf" \
    "$etc/udev/rules.d/99-marble-haptics.rules" "$etc/udev/rules.d/99-marble-direct-graphics.rules" \
    "$prefix/usr/local/share/dbus-1/services/org.maliit.server.service"
for name in marble-native-runtime marble-native-lipstick marble-native-wlan marble-native-haptics.sh \
    marble-native-battery marble-native-display-session marble-native-power marble-runtime-check \
    marble-usb-network marble-resolver marble-prepare-home marble-sailfish-session; do
    rm -f "$prefix/usr/local/libexec/$name"
done
rm -rf "$prefix/marble-native-wlan" "$prefix/marble-native-battery" \
    "$prefix/marble-native-power" "$prefix/marble-native-haptics" "$prefix/usr/local/lib/marble-display-modules"
for masked in "$system"/*.service; do
    if [ "$(readlink "$masked" 2>/dev/null || :)" = /dev/null ]; then rm -f "$masked"; fi
done
if [ -L "$system/default.target" ]; then rm -f "$system/default.target"; fi
link ../../../usr/lib/systemd/system/graphical.target "$system/default.target"
for unit in dsme mce wpa_supplicant systemd-resolved connman sailjaild systemd-logind systemd-user-sessions; do
    wants=$system/multi-user.target.wants/$unit.service
    if [ ! -L "$wants" ] || [ "$(readlink "$wants")" = /dev/null ]; then
        link ../../../../usr/lib/systemd/system/"$unit.service" "$wants"
    fi
done
link ../marble-hw-prep.service "$system/sysinit.target.wants/marble-hw-prep.service"
link ../marble-usb-ecm.service "$system/sysinit.target.wants/marble-usb-ecm.service"
link ../marble-dt2w.service "$system/multi-user.target.wants/marble-dt2w.service"

if [ "$root" = / ]; then
    depmod -a "$release"
    dconf update
    if [ -d /run/systemd/system ]; then systemctl daemon-reload; fi
else
    if command -v depmod >/dev/null 2>&1; then
        depmod -b "$root" -a "$release"
    else
        chroot "$root" /sbin/depmod -a "$release"
    fi
    chroot "$root" /usr/bin/dconf update
fi
printf '%s\n' 'marble_std=installed|default_target=graphical.target|activation=next-boot'
