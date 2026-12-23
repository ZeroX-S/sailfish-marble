#!/bin/sh
# Inventory the native Marble devices or stage the verified payload in RAM.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C

fail()
{
    printf 'marble_native_wlan_audio=blocked|reason=%s\n' "$1" >&2
    exit 1
}

usage()
{
    printf 'Usage: %s [--check | --stage BUNDLE_DIRECTORY | --publish-ucm BUNDLE_DIRECTORY]\n' "$0"
}

mode=${1:---check}
case "$mode:$#" in
    --check:0|--check:1|--stage:2|--publish-ucm:2) ;;
    --help:1|-h:1) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

kernel=$(uname -r)
[ "$kernel" = 7.2.8 ] || fail unexpected-kernel
grep -Fxq ID=sailfishos /etc/sailfish-release || fail unexpected-sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release || fail unexpected-sailfish-release
[ -r /marble-net/mainline-identity ] && [ -f /run/marble-halium-dedicated-kernel ] || fail expected-ram-session
read -r run_id profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ] || fail unexpected-board
tr '\000' '\n' < /sys/firmware/devicetree/base/compatible | grep -Fxq xiaomi,marble || fail unexpected-board
[ "$(findmnt -nr -o FSTYPE --target /)" = tmpfs ] &&
    [ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ] || fail expected-tmpfs-root-and-run
read -r boot_id < /proc/sys/kernel/random/boot_id
printf 'marble_native_wlan_audio=inventory|id=%s|boot_id=%s|kernel=%s\n' "$run_id" "$boot_id" "$kernel"

publish_ucm()
{
    [ "$(id -u)" = 0 ] || fail root-required-for-ucm
    [ -f /marble-net/session-kept ] || fail expected-development-session
    bundle=$1/ucm2
    destination=/usr/share/alsa/ucm2
    umask 077
    work=$(mktemp -d /run/marble-native-ucm.XXXXXX) || fail cannot-create-ucm-stage
    pending=
    cleanup_ucm()
    {
        if [ -n "$pending" ]; then rm -f -- "$pending"; fi
        rm -rf -- "$work"
    }
    trap cleanup_ucm EXIT
    trap 'exit 1' HUP INT TERM
    cat > "$work/SHA256SUMS" <<'SUMS'
80b658f282f679b98465e65d6b9139029a205e6415d3edb6279528c1abd07de6  lib/generic.conf
a640c6c4fc6361a3d58f9571484f08d3b70b5e5833522b6a28b5eba47f026748  Qualcomm/sm8450/xiaomi-marble/HiFi.conf
3061aa94a092c143a5fbfbc81315ceb98538df9d82e51855f1d74e39f6414c3a  ucm.conf
8407c85c05fb3e6828c6678370dec3450be86aa4fe38808f7d36ebfd8c85214d  conf.d/sm8450/SM8475-Xiaomi-Marble.conf
SUMS
    while read -r _ file; do
        [ -f "$bundle/$file" ] && [ ! -L "$bundle/$file" ] || fail "missing-ucm-file-$file"
        mkdir -p -- "$(dirname -- "$work/$file")"
        install -m 0644 -- "$bundle/$file" "$work/$file" || fail "cannot-stage-ucm-$file"
    done < "$work/SHA256SUMS"
    (cd "$work" && sha256sum -c SHA256SUMS >/dev/null) || fail ucm-bundle-hash-mismatch

    exec 9>/run/marble-native-ucm.lock
    flock -n 9 || fail ucm-publication-already-running
    # Check every destination before adding anything. Existing files remain in place.
    while read -r _ file; do
        target=$destination/$file
        ancestor=${target%/*}
        while [ "$ancestor" != / ]; do
            [ ! -L "$ancestor" ] || fail ucm-directory-symlink
            if [ -e "$ancestor" ]; then
                [ -d "$ancestor" ] || fail ucm-directory-conflict
                [ "$(findmnt -nr -o FSTYPE --target "$ancestor")" = tmpfs ] ||
                    fail ucm-directory-not-in-ram
            fi
            ancestor=${ancestor%/*}
            ancestor=${ancestor:-/}
        done
        [ ! -L "$target" ] || fail "ucm-file-symlink-$file"
        if [ -e "$target" ]; then
            [ -f "$target" ] && cmp -s "$work/$file" "$target" || fail "ucm-conflict-$file"
            [ "$(findmnt -nr -o FSTYPE --target "$target")" = tmpfs ] || fail ucm-file-not-in-ram
        fi
    done < "$work/SHA256SUMS"

    added=0
    umask 022
    # Dependencies precede the resolver and the card lookup entry.
    while read -r _ file; do
        target=$destination/$file
        [ ! -L "$target" ] || fail "ucm-file-symlink-$file"
        if [ -e "$target" ]; then
            [ -f "$target" ] && cmp -s "$work/$file" "$target" || fail "ucm-conflict-$file"
            continue
        fi
        parent=${target%/*}
        mkdir -p -- "$parent"
        pending=$(mktemp "$parent/.marble-ucm.XXXXXX")
        install -m 0644 -- "$work/$file" "$pending"
        ln -T -- "$pending" "$target" || fail "cannot-publish-ucm-$file"
        rm -- "$pending"
        pending=
        added=$((added + 1))
    done < "$work/SHA256SUMS"
    printf 'marble_native_ucm=published|scope=ram-root|added=%s|path=%s\n' "$added" "$destination"
}

if [ "$mode" = --publish-ucm ]; then
    publish_ucm "$2"
    exit 0
fi

wlan=missing-endpoint
for device in /sys/bus/pci/devices/*; do
    [ -r "$device/vendor" ] && [ -r "$device/device" ] || continue
    [ "$(cat "$device/vendor"):$(cat "$device/device")" = 0x17cb:0x1103 ] || continue
    driver=$(readlink "$device/driver" || :)
    wlan=endpoint-unbound
    [ "${driver##*/}" != ath11k_pci ] || wlan=ath11k-bound
    printf 'marble_native_wlan_pci|address=%s|id=17cb:1103|driver=%s\n' \
        "${device##*/}" "${driver##*/}"
    for interface in "$device"/net/*; do
        [ -d "$interface" ] || continue
        printf 'marble_native_wlan_interface|name=%s\n' "${interface##*/}"
        [ "$wlan" != ath11k-bound ] || wlan='interface-ready'
    done
done
printf 'marble_native_wlan=%s\n' "$wlan"

adsp=missing
for remote in /sys/class/remoteproc/remoteproc*; do
    [ -r "$remote/firmware" ] && [ -r "$remote/state" ] || continue
    firmware=$(cat "$remote/firmware")
    [ "$firmware" = qcom/sm8475/xiaomi/marble/adsp2.mdt ] || continue
    adsp=$(cat "$remote/state")
    printf 'marble_native_audio_adsp|device=%s|state=%s|firmware=%s\n' \
        "${remote##*/}" "$adsp" "$firmware"
done
cards=
if [ -r /proc/asound/cards ]; then
    cards=$(awk '$1 ~ /^[0-9]+$/ && /[[:space:]]SM8475-Xiaomi-Marble([[:space:]]|$)/ { print $1 }' /proc/asound/cards)
fi
for card in $cards; do
    printf 'marble_native_audio_card|id=%s|name=SM8475-Xiaomi-Marble\n' "$card"
done
audio=missing-adsp-or-card
[ "$adsp" != running ] || [ -z "$cards" ] || audio=alsa-ready
printf 'marble_native_audio=%s|adsp=%s\n' "$audio" "$adsp"

for module in phy_qcom_qmp_pcie ath11k_pci qcom_pd_mapper qcom_q6v5_pas snd_soc_sc8280xp snd_soc_aw88261; do
    loaded=no
    [ ! -d "/sys/module/$module" ] || loaded=yes
    printf 'marble_native_module|name=%s|loaded=%s\n' "$module" "$loaded"
done

[ "$mode" = --stage ] || exit 0
[ "$(id -u)" = 0 ] || fail root-required-for-staging
[ -f /marble-net/session-kept ] || fail expected-development-session
bundle=$2
firmware_archive=mainline-wlan-audio-firmware.tar.gz
ucm_archive=mainline-marble-alsa-ucm.tar.gz
[ -f "$bundle/$firmware_archive" ] && [ -f "$bundle/$ucm_archive" ] || fail missing-bundle-archives

umask 077
work=$(mktemp -d /run/marble-native-wlan-audio.XXXXXX) || fail cannot-create-stage
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' HUP INT TERM
cp -- "$bundle/$firmware_archive" "$bundle/$ucm_archive" "$work/" || fail cannot-copy-bundle
(
    cd "$work"
    printf '%s  %s\n' \
        8bdb4a68bc5fba86ccbbb849f3541db12814e369cac757a07021f43b4cba75aa "$firmware_archive" \
        e854b8ccae054286cf65607b7551f6ad9c89f365e11f20f3c2b7b5667064f8b3 "$ucm_archive" |
        sha256sum -c -
) || fail bundle-hash-mismatch
tar -xzf "$work/$firmware_archive" -C "$work" || fail firmware-extraction
tar -xzf "$work/$ucm_archive" -C "$work" || fail ucm-extraction
rm -- "$work/$firmware_archive" "$work/$ucm_archive"
printf 'marble_native_wlan_audio=staged|scope=private-tmpfs|directory=%s\n' "$work"
trap - EXIT HUP INT TERM
