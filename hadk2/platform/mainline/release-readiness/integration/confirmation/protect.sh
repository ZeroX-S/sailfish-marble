#!/bin/sh
# Set up or verify a hold for an *offline* engineering root. The unit and
# Wants link remain RPM-owned. No service or slot client is ever executed.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
refuse(){ echo "hold_refused=$1" >&2; exit 42; }
absent(){ [ ! -e "$1" ] && [ ! -L "$1" ]; }
directory(){ [ -d "$1" ] && [ ! -L "$1" ]; }
[ "$#" = 2 ] && [ "$(id -u)" = 0 ] || refuse caller
root=$1
case "$root" in /trial/isolated-view|/run/marble-layout.????????/isolated-view) ;; *) refuse root;; esac
[ "$(readlink -f "$root")" = "$root" ] && directory "$root" || refuse root
[ "$(stat -c %u:%g:%a "$root/..")" = 0:0:700 ] || refuse parent
case "$2" in --stage|--verify) ;;*) refuse mode;;esac
cd "$root"
for n in run/systemd dev/block proc/1 run/marble-hardware run/dbus;do
    absent "$n" || refuse active
done
unit=marble-ab-mark-successful.service
base=etc/systemd/system
for n in etc etc/systemd "$base" "$base/graphical.target.wants";do directory "$n" || refuse indirect;done
file=$base/$unit
link=$base/graphical.target.wants/$unit
[ -f "$file" ] && [ ! -L "$file" ] && [ "$(stat -c %u:%g:%a:%h "$file")" = 0:0:644:1 ] || refuse unit
[ "$(sha256sum "$file"|cut -d' ' -f1)" = e1f1fce8e1c7d506da0266a321b4d58c87d5535ebc92c9f6bdcbc20475c74c4a ] || refuse digest
[ -L "$link" ] && [ "$(readlink "$link")" = "../$unit" ] || refuse link
dir=$file.d
hold=$dir/99-offline-trial.conf
for path in etc/systemd/system run/systemd/system usr/lib/systemd/system usr/local/lib/systemd/system;do
    for key in "$unit".d marble-ab-mark-.service.d marble-ab-.service.d marble-.service.d service.d;do
        place=$path/$key
        absent "$place" && continue
        directory "$place" && [ "$(readlink -f "$place")" = "$root/$place" ] || refuse dropin
        for other in "$place"/*.conf;do
            absent "$other" && continue
            [ "$other" = "$hold" ] || refuse override
        done
    done
done
rule(){ printf '[Unit]\nConditionPathExists=!/\n'; }
if absent "$hold";then
    [ "$2" = --stage ] || refuse missing
    if absent "$dir";then mkdir -m755 "$dir";fi
    tmp=$(mktemp "$dir/.pending.XXXXXXXX")
    trap 'rm -f "$tmp"' EXIT
    trap 'exit 31' HUP INT TERM
    rule > "$tmp"
    chmod 644 "$tmp"
    ln "$tmp" "$hold"
    rm "$tmp"
    trap - EXIT
    state=created
else
    state=retained
fi
[ -f "$hold" ] && [ ! -L "$hold" ] && [ "$(stat -c %u:%g:%a:%h "$hold")" = 0:0:644:1 ] || refuse unexpected
rule | cmp - "$hold" || refuse content
echo "hold=$state|unit_sha256=verified|wants=preserved|path=$hold"
