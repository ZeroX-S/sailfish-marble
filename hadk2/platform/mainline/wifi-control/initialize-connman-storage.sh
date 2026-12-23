#!/bin/sh
# ConnMan loads root storage before the active Sailfish user's preferences.
# Keep that pre-login state off; the user's own Wi-Fi choice is untouched.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
fail() { printf 'marble_wifi_root_startup=blocked|reason=%s\n' "$1" >&2; exit 1; }
[ "$(id -u)" = 0 ] && [ -s /marble-net/sidecar-root ] || fail private-root
if pidof connmand >/dev/null; then fail connman-already-running; fi
storage=$(awk -F= '/^[[:space:]]*StorageRoot[[:space:]]*=/ {gsub(/[[:space:]]/,"",$2); print $2}' /etc/connman/main.conf)
[ "$storage" = /home/.system/var/lib ] || fail storage-location
home=$(findmnt -nr -o SOURCE,FSTYPE --target /home/.system)
case "$home" in /dev/loop[0-9]*' ext4') ;; *) fail private-home ;; esac
directory=$storage/connman
[ "$(readlink -f "$storage")" = "$storage" ] || fail linked-storage
if [ ! -e "$directory" ]; then mkdir -m 0700 "$directory"; fi
[ -d "$directory" ] && [ ! -L "$directory" ] &&
    [ "$(stat -c %u "$directory")" = 0 ] || fail storage-owner
file=$directory/settings
input=/dev/null
if [ -e "$file" ]; then
    [ -f "$file" ] && [ ! -L "$file" ] && [ "$(stat -c %u "$file")" = 0 ] || fail settings-file
    [ "$(stat -c %s "$file")" -lt 32768 ] || fail settings-size
    counts=$(awk '/^\[/ {section=$0; if(section=="[WiFi]")sections++} section=="[WiFi]" && /^Enable=/ {keys++} END {print sections+0,keys+0}' "$file")
    case "$counts" in '0 0'|'1 0'|'1 1') ;; *) fail duplicate-wifi-settings ;; esac
    current=$(awk '/^\[/ {section=$0} section=="[WiFi]" && /^Enable=/ {sub(/^Enable=/,""); print}' "$file")
    if [ "$current" = false ]; then
        printf 'marble_wifi_root_startup=ready|powered=false|mode=already-set|user-storage=untouched\n'
        exit 0
    fi
    input=$file
fi
temporary=$(mktemp "$directory/.wifi-startup.XXXXXXXX")
trap 'rm -f -- "$temporary"' EXIT
trap 'exit 1' HUP INT TERM
awk '
    /^\[/ {
        if (inside && !key) print "Enable=false"
        inside=($0=="[WiFi]")
        if (inside) {seen=1; key=0}
    }
    inside && /^Enable=/ {print "Enable=false"; key=1; next}
    {print}
    END {
        if (!seen) print "\n[WiFi]\nEnable=false"
        else if (inside && !key) print "Enable=false"
    }
' "$input" > "$temporary"
chmod 0600 "$temporary"
mv -f -- "$temporary" "$file"
sync -f "$file"
printf 'marble_wifi_root_startup=ready|powered=false|mode=initialized|user-storage=untouched\n'
