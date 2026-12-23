#!/bin/bash
export COPYFILE_DISABLE=1
# Exercise the installed Android USB Audio HAL against Marble's board PCM pair.
set -euo pipefail

if [[ $# -lt 4 || $# -gt 6 || ($# = 6 && $5 != --pulse && $5 != --installed-pulse) ]]; then
    printf 'Usage: %s TRIAL_OUTPUT AUDIO_HAL_PROBE ARM64_AMIXER SSH_IDENTITY [HIDL_PROBE|--pulse PULSE_BUNDLE|--installed-pulse PULSE_BUNDLE]\n' "$0" >&2
    exit 2
fi
session=$1
probe=$2
mixer=$3
identity=$4
audio_mode=${5:-}
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
boot=$(sed -n 's/.*|boot_id=\([^|]*\)|.*/\1/p' "$session/boot/status.log")
[[ $boot =~ ^[a-f0-9-]{36}$ ]]
grep -Fq "marble_halium_development_probe=ready|id=7b02612010000053|boot_id=$boot|" "$session/boot-launch.log"
if [[ $audio_mode != --installed-pulse ]]; then
    grep -Fq "marble_r53_audio_kernel=ready|boot_id=$boot|" "$session/r53-stock-alsa-hal-kernel-prep.log"
fi
payload=$(mktemp -d "${TMPDIR:-/tmp}/marble-audio-host.XXXXXXXX")
trap 'rm -r -- "$payload"' EXIT
entries=()
if [[ $# -lt 6 ]]; then
    install -m 0755 "$probe" "$payload/probe"
    entries+=(probe)
fi
if [[ $audio_mode != --installed-pulse ]]; then
    install -m 0755 "$mixer" "$payload/amixer"
    install -m 0644 "$here/marble-usb-audio-mixer.conf" "$payload/route"
    entries+=(amixer route)
fi
if [[ $# = 5 ]]; then
    install -m 0700 "$5" "$payload/probe-hidl"
    entries+=(probe-hidl)
elif [[ $# = 6 ]]; then
    bundle=$(cd -- "$6" && pwd -P)
    (cd "$bundle"; shasum -a 256 -c SHA256SUMS)
    cp -p "$bundle/"{analyze,pulse-test-silence.raw,pulse-test-tone.raw} "$payload/"
    install -m 0755 "$here/phone-pulse-droid-loopback.sh" "$payload/phone-pulse-droid-loopback.sh"
    entries+=(analyze pulse-test-silence.raw pulse-test-tone.raw phone-pulse-droid-loopback.sh)
    if [[ $audio_mode = --installed-pulse ]]; then
        touch "$payload/use-installed-pulse"
        entries+=(use-installed-pulse)
    else
        cp -R "$bundle/"{modules,audio-policy.xml} "$payload/"
        entries+=(modules audio-policy.xml)
    fi
fi
(
    cd "$payload"
    find "${entries[@]}" -type f -print | LC_ALL=C sort | while IFS= read -r path; do
        shasum -a 256 "$path"
    done > SHA256SUMS
)
manifest=$(shasum -a 256 "$payload/SHA256SUMS" | awk '{print $1}')

read -r -d '' setup <<'PHONE' || :
set -eu
umask 077
boot=$1
manifest=$2
bb=/marble-net/.watchdog/busybox
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(cat /marble-net/mainline-identity)" = '7b02612010000053 physical marble' ]
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
[ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]
grep -Fq SM8475-Xiaomi-Marble /proc/asound/cards
for pcm in pcm0p pcm2c; do
    grep -Fxq closed "/proc/asound/card0/$pcm/sub0/status"
done
guest=$(lxc-info -n android -pH)
root=/proc/$guest/root
lipstick=$(pidof lipstick)
[ -n "$lipstick" ]
[ "$(lxc-attach -n android -- /system/bin/id -u audioserver </dev/null)" = 1041 ]
[ "$(lxc-attach -n android -- /system/bin/id -g audio </dev/null)" = 1005 ]
[ "$(stat -f -c %T "$root/dev")" = tmpfs ]
[ -f "$root/vendor/lib64/hw/audio.usb.default.so" ] && [ ! -L "$root/vendor/lib64/hw/audio.usb.default.so" ]
sha256sum "$root/vendor/lib64/hw/audio.usb.default.so" | sed 's/^/marble_halium_audio_stock_module|/'

work=$(mktemp -d /run/marble-stock-alsa.XXXXXXXX)
android_stage=
mountpoint_created=no
mixer_changed=no
audio_unit=
mixer_get()
{
    "$bb" timeout -k 1 3 "$work/amixer" -c 0 cget "name=$1" | sed -n 's/^  : values=//p'
}
mixer_set()
{
    "$bb" timeout -k 1 3 "$work/amixer" -q -c 0 cset "name=$1" "$2"
}
cleanup()
{
    ret=$?
    trap - EXIT HUP INT TERM
    restore=0
    if [ -n "$audio_unit" ] && [ "$(systemctl show -p LoadState --value "$audio_unit")" != not-found ]; then
        "$bb" timeout -k 1 10 systemctl stop "$audio_unit" || restore=1
    fi
    if [ "$mixer_changed" = yes ]; then
        while IFS='|' read -r control value; do
            if [ "$(mixer_get "$control")" != "$value" ]; then
                mixer_set "$control" "$value" || restore=1
            fi
            [ "$(mixer_get "$control")" = "$value" ] || restore=1
        done < "$work/mixer-before"
    fi
    if [ -n "$android_stage" ]; then rm -r -- "$android_stage" || restore=1; fi
    if [ "$mountpoint_created" = yes ]; then rmdir "$root/dev/snd" || restore=1; fi
    [ "$guest" = "$(lxc-info -n android -pH)" ] && [ "$lipstick" = "$(pidof lipstick)" ] || restore=1
    rm -r -- "$work" || restore=1
    printf 'marble_halium_audio_pcm_cleanup|result=%s|restore=%s\n' "$ret" "$restore"
    if [ "$ret" = 0 ]; then ret=$restore; fi
    exit "$ret"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
tar -xf - -C "$work"
(
    cd "$work"
    printf '%s  SHA256SUMS\n' "$manifest" | sha256sum -c -
    sha256sum -c SHA256SUMS
)

if [ -f "$work/use-installed-pulse" ]; then
    [ "$(cat /run/marble-halium-audio/boot-id)" = "$boot" ]
    chmod 0755 "$work"
    "$work/phone-pulse-droid-loopback.sh" "$work" "$boot" installed
    [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]
    exit 0
fi

while IFS='|' read -r control value; do
    before=$(mixer_get "$control")
    [ -n "$before" ]
    printf '%s|%s\n' "$control" "$before"
done < "$work/route" > "$work/mixer-before"
headphone=$("$bb" timeout -k 1 3 "$work/amixer" -c 0 cget "iface=CARD,name=Headphone Jack" |
    sed -n 's/^  : values=//p')
[ "$headphone" = off ]
mixer_changed=yes
while IFS='|' read -r control value; do
    mixer_set "$control" "$value"
done < "$work/route"
printf 'marble_halium_audio_hifi=prepared|boot_id=%s\n' "$boot"
if [ -x "$work/phone-pulse-droid-loopback.sh" ]; then
    chmod 0755 "$work"
    "$work/phone-pulse-droid-loopback.sh" "$work" "$boot"
    [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]
    exit 0
fi

android_stage=$(mktemp -d "$root/dev/.marble-aaudio.XXXXXXXX")
chmod 0755 "$android_stage"
install -m 0755 "$work/probe" "$android_stage/probe"
install -d -m 0755 "$android_stage/snd"
[ ! -L "$root/dev/snd" ]
if [ ! -d "$root/dev/snd" ]; then
    mkdir -m 0755 "$root/dev/snd"
    mountpoint_created=yes
fi
for name in controlC0 pcmC0D0p pcmC0D2c; do
    original=/dev/snd/$name
    [ -c "$original" ] && [ ! -L "$original" ]
    numbers=$(stat -c '%t:%T' "$original")
    [ "${numbers%:*}" = 74 ]
    "$bb" mknod -m 0660 "$android_stage/snd/$name" c 116 "$((0x${numbers#*:}))"
    chown 1041:1005 "$android_stage/snd/$name"
done
if [ -x "$work/probe-hidl" ]; then
    factory=android.hardware.audio@7.0::IDevicesFactory/default
    android() { "$bb" timeout -k 1 6 lxc-attach -n android -- "$@" </dev/null; }
    [ "$(android /system/bin/getprop sys.use_memfd)" = true ]
    if android /system/bin/lshal -i --types=b 2>/dev/null | grep -Fxq "$factory"; then
        printf '%s\n' 'marble_halium_audio_hidl=blocked|reason=factory-already-running'
        exit 2
    fi
    audio_unit=marble-halium-audio-hidl-${android_stage##*.}.service
    systemd-run --no-block --collect --unit="$audio_unit" --property=RuntimeMaxSec=80 \
        /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
        "${android_stage#"$root"}/probe" "${android_stage#"$root"}/snd" --factory
    for _ in $(seq 1 12); do
        if android /system/bin/lshal -i --types=b 2>/dev/null | grep -Fxq "$factory"; then break; fi
        sleep 1
    done
    android /system/bin/lshal -i --types=b 2>/dev/null | grep -Fx "$factory"
    for _ in 1 2; do
        "$bb" timeout -k 1 10 "$work/probe-hidl" --usb
        systemctl is-active --quiet "$audio_unit"
    done
fi
"$bb" timeout -k 2 18 /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
    "${android_stage#"$root"}/probe" "${android_stage#"$root"}/snd"
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]
PHONE
quoted=$(python3 -c 'import shlex,sys; print(shlex.quote(sys.argv[1]))' "$setup")
COPYFILE_DISABLE=1 tar --exclude='._*' --exclude='.DS_Store' --no-xattrs -cf - -C "$payload" "${entries[@]}" SHA256SUMS |
    ssh -T -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
        -o "UserKnownHostsFile=$session/boot/known_hosts" -o ConnectTimeout=5 -o ServerAliveInterval=4 \
        -o ServerAliveCountMax=3 -i "$identity" -p 2222 root@192.168.231.1 \
        "sh -c $quoted audio-probe '$boot' '$manifest'"
