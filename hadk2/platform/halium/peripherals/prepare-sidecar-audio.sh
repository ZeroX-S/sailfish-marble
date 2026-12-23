#!/bin/sh
set -eu
umask 022
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C

assets=/usr/share/marble-halium/audio
state=/run/marble-halium-audio
bb=/marble-net/.watchdog/busybox

mixer_get()
{
    "$bb" timeout -k 1 3 /usr/bin/amixer -c 0 cget "name=$1" | sed -n 's/^  : values=//p'
}
mixer_set()
{
    "$bb" timeout -k 1 3 /usr/bin/amixer -q -c 0 cset "name=$1" "$2"
}
restore()
{
    [ -f "$state/mixer-before" ] || return 0
    while IFS='|' read -r control previous; do
        if [ "$(mixer_get "$control")" != "$previous" ]; then
            mixer_set "$control" "$previous" || return 1
        fi
    done < "$state/mixer-before"
}

[ "$(id -u):$(uname -r)" = 0:7.2.8 ] && [ -f /run/marble-halium-dedicated-kernel ]
[ -s /marble-net/sidecar-root ] && [ ! -e /marble-net/sidecar-storage ]
read -r run profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ]
root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
case "$root" in /dev/loop[0-9]*' ext4') ;; *) exit 2 ;; esac
[ "$(findmnt -nr -o FSTYPE --target "$state")" = tmpfs ]

if [ "${1:-}" = stop ]; then
    if [ -f "$state/boot-id" ]; then unlink "$state/boot-id"; fi
    restore
    exit 0
fi
[ "$#" = 0 ]
[ "$(findmnt -nr -o SOURCE,FSTYPE --target "$assets")" = "$root" ]
[ "$(findmnt -nr -o SOURCE,FSTYPE --target /lib/firmware)" = "$root" ]
(cd "$assets"; sha256sum -c SHA256SUMS >/dev/null)
(cd /lib/firmware; sha256sum -c "$assets/firmware.sha256" >/dev/null)

while IFS= read -r file; do
    case "$file" in ''|*[!a-zA-Z0-9._-]*) exit 2 ;; esac
    module=$(printf '%s' "${file%.ko}" | tr - _)
    if [ ! -d "/sys/module/$module" ]; then
        "$bb" timeout -k 2 14 "$bb" insmod "$assets/modules/$file"
    fi
done < "$assets/modules.load"
for _ in $(seq 1 26); do
    if grep -Fq SM8475-Xiaomi-Marble /proc/asound/cards; then break; fi
    sleep 1
done
grep -Fq SM8475-Xiaomi-Marble /proc/asound/cards
[ "$(cat /sys/class/sound/card0/id)" = SM8475XiaomiMar ]
[ -c /dev/snd/controlC0 ] && [ -c /dev/snd/pcmC0D0p ] && [ -c /dev/snd/pcmC0D2c ]

while IFS='|' read -r control value; do
    previous=$(mixer_get "$control")
    [ -n "$previous" ]
    printf '%s|%s\n' "$control" "$previous"
done < "$assets/mixer.conf" > "$state/mixer-before"
rollback()
{
    result=$?
    trap - EXIT HUP INT TERM
    if [ "$result" != 0 ]; then restore || :; fi
    exit "$result"
}
trap rollback EXIT
trap 'exit 1' HUP INT TERM
while IFS='|' read -r control value; do
    mixer_set "$control" "$value"
done < "$assets/mixer.conf"
boot=$(cat /proc/sys/kernel/random/boot_id)
printf '%s\n' "$boot" > "$state/boot-id"
printf 'marble_halium_audio_prepare=ready|run=%s|boot_id=%s|pcm=0p,2c\n' "$run" "$boot"
