#!/bin/sh
# Single connection in a private socket trial. Pass one file of two unsigned
# fields created by the parent after the normal SensorFW session is released.
set -eu
[ "$(id -u)" = 100000 ]
echo 'relay_ready=1' >&2
for i in $(seq 1 119);do
 [ ! -f "$1" ] ||break
 sleep .05
done
[ -f "$1" ] && [ ! -L "$1" ] ||exit 66
[ "$(stat -c %u:%g:%a "$1")" = 0:100000:640 ]
read -r stamp lux < "$1"
case "$stamp:$lux" in *[!0-9:]*) exit 67;;esac
[ "$stamp" -gt 0 ] && [ "$lux" -ge 0 ] && [ "$lux" -le 1000000 ] ||exit 68
printf '%s %s\n' "$stamp" "$lux"
echo "relay_sent=$stamp|lux=$lux" >&2
if read -r extra;then exit 69;fi
echo 'relay_closed=1' >&2
