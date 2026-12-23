#!/bin/sh
set -eu
umask 022
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C

assets=/usr/share/marble-hadk2-dual/audio
overrides=/usr/share/marble-hadk2-dual/voice
voice_modules='q6apm-dai.ko q6apm-lpass-dais.ko snd-soc-lpass-tx-macro.ko snd-soc-sc8280xp.ko'
state=/run/marble-halium-audio
bb=/usr/libexec/marble-official/busybox
release=56
# This startup path is based on the accepted standard-19 audio transaction.
printf '%s  %s\n' c630a2a6e2208cfff12160114402913c06d1dcbd48822d699f6cce1f39867d24 \
 /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-audio/prepare-sidecar-audio.sh | "$bb" sha256sum -s -c -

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

[ "$(id -u):$(uname -r)" = 0:7.2.8-marble-hadk2 ] && [ -f /run/marble-hardware ]
[ -f /run/marble-hardware ]
test -f /run/marble-hardware
run=$(tr -d "-" < /proc/sys/kernel/random/boot_id)
[ -f /run/marble-hardware ]
root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
/usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv / root
[ "$(findmnt -nr -o FSTYPE --target "$state")" = tmpfs ]

if [ "${1:-}" = stop ]; then
    rm -f "$state/boot-id" "$state/release"
    mixer_set 'Marble Speaker Path' Off || :
    restore
    exit 0
fi
[ "$#" = 0 ]
# Paired DT resources are mandatory for the V9 GPIO/IRQ handoff.
for address in 34 35; do
    node=/proc/device-tree/soc@0/geniqup@8c0000/i2c@880000/audio-codec@$address
    [ -f "$node/awinic,v9-resources" ]
    [ -r "$node/reset-gpios" ] && [ -r "$node/irq-gpios" ]
done
[ ! -d /proc/device-tree/soc@0/pinctrl@f100000/speaker-top-reset-hog ]
[ ! -d /proc/device-tree/soc@0/pinctrl@f100000/speaker-bottom-reset-hog ]
[ "$(findmnt -nr -o SOURCE,FSTYPE --target "$assets")" = "$root" ]
[ "$(findmnt -nr -o SOURCE,FSTYPE --target /lib/firmware)" = "$root" ]
(cd "$assets"; "$bb" sha256sum -s -c SHA256SUMS)
(cd /lib/firmware; "$bb" sha256sum -s -c "$assets/firmware.sha256")

voice_bridge=0
if [ -e "$overrides" ] || [ -L "$overrides" ]; then
    [ -d "$overrides" ] && [ ! -L "$overrides" ]
    [ -f "$overrides/SHA256SUMS" ] && [ ! -L "$overrides/SHA256SUMS" ]
    # Verify the exact allowlist from the stock boot order before insmod.
    expected=$(printf '%s\n' $voice_modules | sort)
    listed=$(awk 'NF == 2 && length($1) == 64 && $1 ~ /^[0-9a-f]+$/ { print $2 }' "$overrides/SHA256SUMS" | sort)
    [ "$listed" = "$expected" ]
    for file in $voice_modules; do
        grep -Fxq "$file" "$assets/modules.load"
        [ -f "$overrides/$file" ] && [ ! -L "$overrides/$file" ]
    done
    (cd "$overrides"; "$bb" sha256sum -s -c SHA256SUMS)
    voice_bridge=1
fi

adsp_running()
{
    for remoteproc in /sys/class/remoteproc/remoteproc*; do
        [ -r "$remoteproc/firmware" ] && [ -r "$remoteproc/state" ] || continue
        [ "$(cat "$remoteproc/firmware")" = qcom/sm8475/xiaomi/marble/adsp2.mdt ] || continue
        [ "$(cat "$remoteproc/state")" = running ] && return 0
    done
    return 1
}

attempt=0
until adsp_running; do
    if [ "$attempt" -ge 25 ]; then
        printf '%s\n' 'marble_halium_audio_prepare=blocked|reason=adsp-not-running' >&2
        exit 1
    fi
    attempt=$((attempt + 1))
    sleep 1
done

native=/usr/share/marble-native-aw88263s-hadk2
[ -d "$native" ] && [ ! -L "$native" ]
expected_native=$(printf '%s\n' q6apm-dai.ko q6apm-lpass-dais.ko q6prm-clocks.ko snd-q6apm.ko snd-soc-aw88261.ko snd-soc-sc8280xp.ko)
listed_native=$(awk 'NF == 2 && length($1) == 64 && $1 ~ /^[0-9a-f]+$/ { print $2 }' "$native/SHA256SUMS" | sort)
[ "$listed_native" = "$expected_native" ]
(cd "$native"; "$bb" sha256sum -s -c SHA256SUMS)

while IFS= read -r file; do
    case "$file" in ''|*[!a-zA-Z0-9._-]*) exit 2 ;; esac
    module=$(printf '%s' "${file%.ko}" | tr - _)
    if [ "$file" = snd-q6apm.ko ]; then
        if [ -d /sys/module/snd_q6apm ]; then
            printf '%s\n' 'marble_halium_audio_prepare=blocked|reason=shared-memory-core-already-loaded' >&2
            exit 1
        fi
        "$bb" timeout -k 2 14 "$bb" insmod "$native/snd-q6apm.ko"
        [ "$(cat /sys/module/snd_q6apm/version)" = r56.tdm-line1 ]
        continue
    fi
    if [ "$file" = q6apm-lpass-dais.ko ]; then
        if [ -d /sys/module/q6apm_lpass_dais ]; then
            printf '%s\n' 'marble_halium_audio_prepare=blocked|reason=tdm-dais-module-already-loaded' >&2
            exit 1
        fi
        "$bb" timeout -k 2 14 "$bb" insmod "$native/q6apm-lpass-dais.ko"
        [ "$(cat /sys/module/q6apm_lpass_dais/version)" = r56.v9-tdm1 ]
        continue
    fi
    if [ "$file" = q6prm-clocks.ko ]; then
        if [ -d /sys/module/q6prm_clocks ]; then
            printf '%s\n' 'marble_halium_audio_prepare=blocked|reason=tdm-clock-module-already-loaded' >&2
            exit 1
        fi
        "$bb" timeout -k 2 14 "$bb" insmod "$native/q6prm-clocks.ko"
        [ "$(cat /sys/module/q6prm_clocks/version)" = r56.v9-bclk3-mediaonly ]
        [ "$(cat /sys/module/q6prm_clocks/parameters/marble_v9_tdm)" = Y ]
        continue
    fi
    if [ "$file" = q6apm-dai.ko ]; then
        if [ -d /sys/module/q6apm_dai ]; then
            printf '%s\n' 'marble_halium_audio_prepare=blocked|reason=lifecycle-pcm-module-already-loaded' >&2
            exit 1
        fi
        native=/usr/share/marble-native-aw88263s-hadk2
        (cd "$native"; "$bb" sha256sum -s -c SHA256SUMS)
        "$bb" timeout -k 2 14 "$bb" insmod "$native/q6apm-dai.ko"
        continue
    fi
    if [ "$file" = snd-soc-aw88261.ko ]; then
        if [ -d /sys/module/snd_soc_aw88261 ]; then
            printf '%s\n' 'marble_halium_audio_prepare=blocked|reason=aw88263s-module-already-loaded' >&2
            exit 1
        fi
        native=/usr/share/marble-native-aw88263s-hadk2
        (cd "$native"; "$bb" sha256sum -s -c SHA256SUMS)
        "$bb" timeout -k 2 14 "$bb" insmod "$native/snd-soc-aw88261.ko"
        continue
    fi
    if [ "$file" = snd-soc-sc8280xp.ko ]; then
        if [ -d /sys/module/snd_soc_sc8280xp ]; then
            printf '%s\n' 'marble_halium_audio_prepare=blocked|reason=media-machine-module-already-loaded' >&2
            exit 1
        fi
        native=/usr/share/marble-native-aw88263s-hadk2
        (cd "$native"; "$bb" sha256sum -s -c SHA256SUMS)
        "$bb" timeout -k 2 14 "$bb" insmod "$native/snd-soc-sc8280xp.ko"
        continue
    fi
    case " $voice_modules " in
        *" $file "*)
            if [ "$voice_bridge" = 1 ]; then
                if [ -d "/sys/module/$module" ]; then
                    printf '%s\n' "marble_halium_audio_prepare=blocked|reason=override-already-loaded|module=$module" >&2
                    exit 1
                fi
                "$bb" timeout -k 2 14 "$bb" insmod "$overrides/$file"
                continue
            fi
            ;;
    esac
    if [ ! -d "/sys/module/$module" ]; then
        "$bb" timeout -k 2 14 "$bb" insmod "$assets/modules/$file" || [ -d "/sys/module/$module" ]
    fi
done < "$assets/modules.load"
for _ in $(seq 1 26); do
    if grep -Fq SM8475-Xiaomi-Marble /proc/asound/cards; then break; fi
    sleep 1
done
grep -Fq SM8475-Xiaomi-Marble /proc/asound/cards
[ "$(cat /sys/class/sound/card0/id)" = SM8475XiaomiMar ]
[ -c /dev/snd/controlC0 ] && [ -c /dev/snd/pcmC0D0p ] && [ -c /dev/snd/pcmC0D1p ] && [ -c /dev/snd/pcmC0D2c ]

if [ "$voice_bridge" = 1 ]; then
    [ -c /dev/snd/pcmC0D3p ] && [ -c /dev/snd/pcmC0D4c ]
fi

for entry in snd_q6apm:r56.tdm-line1 q6apm_lpass_dais:r56.v9-tdm1 q6prm_clocks:r56.v9-bclk3-mediaonly snd_soc_sc8280xp:r56.media-start3-mediaonly snd_soc_aw88261:r56.aw88263s6-uls-voice q6apm_dai:r56.7.lifecycle2; do
    module=${entry%:*}
    if [ "$(cat "/sys/module/$module/version" 2>/dev/null)" != "${entry#*:}" ]; then
        printf 'marble_halium_audio_prepare=blocked|reason=old-module|module=%s\n' "$module" >&2
        exit 1
    fi
done
for chip in 0-0034 0-0035; do
    snapshot=$(cat /sys/bus/i2c/devices/$chip/v9_state)
    printf '%s\n' "$snapshot" | grep -Fq 'schema=pid2032-v9-1|'
    printf '%s\n' "$snapshot" | grep -Fq '|reset=1|irq=1|'
    printf '%s\n' "$snapshot" | grep -Fq '|default_mask=efbf|fw_ready=1|'
done
if [ -z "$(mixer_get 'Marble Speaker Path')" ]; then
    printf 'marble_halium_audio_prepare=blocked|reason=receiver-control-missing\n' >&2
    exit 1
fi
mixer_set 'Marble Speaker Path' Off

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
printf '%s\n' "$release" > "$state/release"
printf '%s\n' "$boot" > "$state/boot-id"
printf 'marble_halium_audio_prepare=ready|run=%s|boot_id=%s|pcm=0p,1p,2c|package_release=%s|voice_bridge=%s\n' "$run" "$boot" "$release" "$voice_bridge"
