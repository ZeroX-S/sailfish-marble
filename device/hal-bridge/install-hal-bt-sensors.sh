#!/bin/sh
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 022
bundle=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
cd "$bundle"
units=payload/etc/systemd/system
scripts=payload/usr/libexec/marble-hal
target=marble-hal-bt-sensors.target
legacy=/var/lib/marble-hal/install-state/previous-mounts.service

fail() { printf 'install-hal-bt-sensors: %s\n' "$*" >&2; exit 1; }

[ "$#" -eq 1 ] || fail 'usage: install-hal-bt-sensors.sh --dry-run|--install|--uninstall'
case "$1" in --dry-run|--install|--uninstall) ;; *) fail 'unknown operation' ;; esac
sha256sum -c SHA256SUMS
for file in "$scripts"/binder-fs "$scripts"/marble-hal-mounts "$scripts"/ready \
        "$scripts"/run-vendor "$scripts"/seed-sensors install-hal-bt-sensors.sh; do
    sh -n "$file"
done
for file in "$scripts"/hal-helper "$scripts"/hwservicemanager "$scripts"/bluebinder; do
    [ -x "$file" ] || fail "missing executable $file"
done
if [ "$1" = --dry-run ]; then
    printf '%s\n' 'marble_hal_install=dry-run-ok|payload=verified|writes=0'
    exit 0
fi

[ "$(id -u)" -eq 0 ] || fail 'run as root from the Sailfish handset console'
grep -Fxq ID=sailfishos /etc/sailfish-release || fail 'wrong operating system'
grep -Eq '^VERSION_ID=(5\.3\.0\.22|"5\.3\.0\.22")$' /etc/sailfish-release || fail 'wrong Sailfish release'
[ "$(uname -r)" = 5.10.245-gki-g992742f9cdcc ] || fail 'wrong Marble kernel'
[ -b /dev/sda33 ] && grep -Fxq PARTNAME=userdata /sys/class/block/sda33/uevent ||
    fail 'expected Marble userdata partition is missing'
[ "$(findmnt -nr -M / -o MAJ:MIN,FSTYPE)" = "$(cat /sys/class/block/sda33/dev) ext4" ] ||
    fail 'Sailfish must be running directly from ext4 on /dev/sda33'
case ",$(findmnt -nr -M / -o VFS-OPTIONS)," in *,rw,*) ;; *) fail 'Sailfish root is read-only' ;; esac

# systemctl --root uses the on-disk unit links. The currently running services
# continue using their loaded definitions until the next boot.
[ ! -L /var/lib/marble-hal ] || fail 'unexpected state directory symlink'
install -d -m 0700 /var/lib/marble-hal /var/lib/marble-hal/install-state
exec 9>/var/lib/marble-hal/install-state/lock
flock -x -w 10 9

publish()
{
    from=$1 to=$2
    directory=${to%/*}
    install -d -m 0755 "$directory"
    temp=$(mktemp "$directory/.marble-hal.XXXXXX")
    trap 'rm -f "$temp"' 0
    if [ -x "$from" ]; then mode=0755; else mode=0644; fi
    install -m "$mode" "$from" "$temp"
    mv -f "$temp" "$to"
    trap - 0
}

files=$(find "$scripts" "$units" -type f | LC_ALL=C sort)
mounts=$units/marble-hal-mounts.service
if [ "$1" = --uninstall ]; then
    for file in $files; do
        to=/${file#payload/}
        if [ -e "$to" ] && ! cmp -s "$file" "$to"; then
            if [ "$file" = "$mounts" ] && [ -f "$legacy" ] && cmp -s "$to" "$legacy"; then
                continue
            fi
            fail "installed file was modified: $to"
        fi
    done
    if [ -e "/etc/systemd/system/graphical.target.wants/$target" ]; then
        systemctl --root=/ disable "$target"
    fi
    for file in $files; do
        # Keep ExecStop helpers available to the currently loaded services.
        case "$file" in "$scripts"/*) continue ;; esac
        to=/${file#payload/}
        if [ "$file" = "$mounts" ] && [ -f "$legacy" ]; then
            publish "$legacy" "$to"
        else
            rm -f "$to"
        fi
    done
    printf '%s\n' 'marble_hal_install=removed|effective=next-boot'
    exit 0
fi

rpm -q bluez5 sensorfw-qt5 device-mapper util-linux >/dev/null ||
    fail 'required base/P1-P2 RPMs are missing'
for file in /usr/libexec/marble/start-slpi /usr/libexec/marble/ssccli \
        /usr/libexec/marble/ssc-accelerometer-uinput /usr/libexec/marble/probe-sensorfw-bus; do
    [ -x "$file" ] || fail "required P1/P2 executable missing: $file"
done
for file in $files; do
    to=/${file#payload/}
    [ ! -L "$to" ] || fail "unexpected installed symlink: $to"
    if [ -e "$to" ] && ! cmp -s "$file" "$to"; then
        [ "$file" = "$mounts" ] &&
            grep -Fxq 'ExecStart=/usr/local/libexec/marble-hal-mounts start' "$to" ||
            fail "existing file conflicts: $to"
        if [ ! -e "$legacy" ]; then
            (umask 077; cp "$to" "$legacy")
        fi
        cmp -s "$to" "$legacy" || fail 'legacy mount service changed since it was saved'
    fi
done
# Publish binaries and primary units before drop-ins can pull in the stack.
for file in "$scripts"/* "$units"/*.service "$units"/*.target "$units"/*.service.d/*.conf; do
    publish "$file" "/${file#payload/}"
done
systemctl --root=/ enable "$target"
printf '%s\n' 'marble_hal_install=staged|effective=next-boot|rpm-changes=0'
