#!/bin/sh
# Inspect the native modem boundary without starting the radio.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C

fail()
{
    printf 'marble_native_modem=blocked|reason=%s\n' "$1" >&2
    exit 1
}

usage()
{
    printf 'Usage: %s [--check | --lookup MAINLINE_QRTR_LOOKUP.tar.gz]\n' "$0"
}

mode=${1:---check}
case "$mode:$#" in
    --check:0|--check:1|--lookup:2) ;;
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
printf 'marble_native_modem=inventory|id=%s|boot_id=%s|kernel=%s\n' "$run_id" "$boot_id" "$kernel"

modem_firmware=qcom/sm8475/xiaomi/marble/modem.mdt
mpss=missing
for remote in /sys/class/remoteproc/remoteproc*; do
    [ -r "$remote/firmware" ] && [ -r "$remote/state" ] || continue
    [ "$(cat "$remote/firmware")" = "$modem_firmware" ] || continue
    mpss=$(cat "$remote/state")
    printf 'marble_native_modem_mpss|device=%s|state=%s\n' "${remote##*/}" "$mpss"
done
printf 'marble_native_modem_remoteproc=%s\n' "$mpss"

ipa_driver=$(readlink /sys/bus/platform/devices/3f40000.ipa/driver || :)
printf 'marble_native_modem_ipa|device=3f40000.ipa|driver=%s\n' "${ipa_driver##*/}"
for interface in /sys/class/net/wwan* /sys/class/net/rmnet* /sys/class/net/ipa*; do
    [ -r "$interface/operstate" ] || continue
    printf 'marble_native_modem_interface|name=%s|state=%s\n' "${interface##*/}" "$(cat "$interface/operstate")"
done

rmtfs=missing
for entry in /dev/qcom_rmtfs_mem*; do
    [ -c "$entry" ] || continue
    rmtfs=present
    printf 'marble_native_modem_rmtfs_node|name=%s\n' "${entry##*/}"
done
printf 'marble_native_modem_rmtfs=%s\n' "$rmtfs"

for module in qcom_q6v5_pas qcom_glink_smem qcom_pd_mapper rmtfs_mem ipa qrtr qrtr_smd rmnet; do
    loaded=no
    [ ! -d "/sys/module/$module" ] || loaded=yes
    printf 'marble_native_modem_module|name=%s|loaded=%s\n' "$module" "$loaded"
done
for file in modem.mdt modemr.jsn ipa_fws.mdt ipa_fws.b00 ipa_fws.b01 ipa_fws.b02 ipa_fws.b03 ipa_fws.b04; do
    present=no
    [ ! -s "/lib/firmware/qcom/sm8475/xiaomi/marble/$file" ] || present=yes
    printf 'marble_native_modem_firmware|file=%s|present=%s\n' "$file" "$present"
done

ofono=unknown
if [ -S /run/dbus/system_bus_socket ] && command -v busctl >/dev/null 2>&1; then
    case "$(busctl --system --timeout=2 call org.freedesktop.DBus /org/freedesktop/DBus \
        org.freedesktop.DBus NameHasOwner s org.ofono 2>/dev/null || :)" in
        'b true') ofono=owned ;;
        'b false') ofono=unowned ;;
    esac
fi
printf 'marble_native_modem_ofono=%s\n' "$ofono"

[ "$mode" = --lookup ] || exit 0
[ "$(id -u)" = 0 ] && [ -f /marble-net/session-kept ] || fail expected-development-root
[ "$mpss" = running ] || fail modem-not-already-running
[ -d /sys/module/qrtr ] || fail qrtr-not-already-loaded
host_netns=$(readlink /proc/1/ns/net) || fail cannot-read-host-network-namespace
lookup_netns=$(readlink /proc/self/ns/net) || fail cannot-read-current-network-namespace
[ "$lookup_netns" = "$host_netns" ] || fail qrtr-requires-host-network-namespace
archive=$2
[ -f "$archive" ] || fail missing-lookup-archive

umask 077
work=$(mktemp -d /run/marble-qrtr-lookup.XXXXXX) || fail cannot-create-lookup-directory
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' HUP INT TERM
cp -- "$archive" "$work/lookup.tar.gz" || fail cannot-copy-lookup-archive
(
    cd "$work"
    printf '%s  %s\n' d4b421a53f01541037c57836e91c12b19099e78b5f7474b3c635fd0a5fa1ab28 lookup.tar.gz |
        sha256sum -c - >/dev/null
) || fail lookup-archive-hash-mismatch
tar -xzf "$work/lookup.tar.gz" -C "$work" || fail lookup-extraction
timeout -k 1 4 "$work/lib/ld-linux-aarch64.so.1" --library-path "$work/lib" \
    "$work/bin/qrtr-lookup" > "$work/services" || fail qrtr-lookup-failed
awk '
    $1 == 2 { dms++ }
    $1 == 3 { nas++ }
    $1 == 5 { wms++ }
    $1 == 1 { wds++ }
    END { printf "marble_native_modem_qrtr=sampled|dms=%d|nas=%d|wms=%d|wds=%d\n", dms, nas, wms, wds }
' "$work/services"
