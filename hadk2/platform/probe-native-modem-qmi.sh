#!/bin/sh
set -eu

test "$#" -eq 1
test "$(id -u)" -eq 0
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Eq '^androidboot\.slot_suffix[[:space:]]*=[[:space:]]*"_b"[[:space:]]*$' /proc/bootconfig
bb=/usr/local/libexec/marble-netboot/busybox
bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
loader=$bundle/lib/ld-linux-aarch64.so.1
test "$(cat "$bundle/kernel.release")" = "$(uname -r)"
(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)

mss=
for path in /sys/class/remoteproc/remoteproc*; do
    [ "$(cat "$path/name")" = 4080000.remoteproc-mss ] || continue
    mss=$path
    break
done
test -n "$mss"
test "$(cat "$mss/firmware")" = modem.mdt
test "$(tr -d '\000' < "$mss/device/of_node/compatible")" = qcom,cape-modem-pas

lock=/run/marble-modem-qmi.lock
mkdir -m 0700 "$lock"
started=
radio_dir=
rmtfs=
mapper=
uio_created=
added=$lock/firmware-added
: > "$added"

stop_child()
{
    pid=$1
    [ -n "$pid" ] || return 0
    kill "$pid" 2>/dev/null || :
    for _ in 1 2 3; do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.3
    done
    kill -KILL "$pid" 2>/dev/null || :
    wait "$pid" 2>/dev/null || :
}

cleanup()
{
    result=$?
    if [ -n "$started" ] && [ "$(cat "$mss/state")" = running ]; then
        printf '%s\n' stop > "$mss/state" || result=1
    fi
    state=$(cat "$mss/state")
    printf 'marble_mss_cleanup=%s\n' "$state"
    stop_child "$rmtfs"
    stop_child "$mapper"
    if [ -n "$uio_created" ]; then "$bb" unlink /dev/qcom_rmtfs_uio1; fi
    if [ -n "$radio_dir" ]; then
        for path in "$radio_dir/"*; do [ ! -b "$path" ] || "$bb" unlink "$path"; done
        rmdir "$radio_dir"
    fi
    if [ "$state" = offline ]; then
        while IFS= read -r name; do rm -f "/lib/firmware/$name"; done < "$added"
    else
        result=1
    fi
    rm -rf "$lock"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

test "$(cat "$mss/state")" = offline
if pgrep -x rmtfs >/dev/null || pgrep -x pd-mapper >/dev/null; then
    printf 'marble_qmi=blocked|reason=modem-helper-already-running\n' >&2
    exit 1
fi

mkdir -p /lib/firmware
for path in "$bundle/image/modem.mdt" "$bundle"/image/modem.b* "$bundle/image/modemr.jsn"; do
    name=${path##*/}
    target=/lib/firmware/$name
    if [ -e "$target" ] || [ -L "$target" ]; then
        cmp "$path" "$target"
    else
        printf '%s\n' "$name" >> "$added"
        install -m 0644 "$path" "$target"
    fi
done
while IFS= read -r module; do
    name=$(printf '%s' "${module%.ko}" | tr '-' '_')
    [ -d "/sys/module/$name" ] || "$bb" insmod "$bundle/rmtfs/modules/$module"
done < "$bundle/rmtfs/modules.load"

radio_dir=$(mktemp -d /dev/marble-rmtfs.XXXXXX)
for name in modemst1 modemst2 fsg fsc; do
    case "$name" in modemst1) sys=sdf3 ;; modemst2) sys=sdf4 ;; fsg) sys=sdf5 ;; fsc) sys=sdf6 ;; esac
    node=/sys/class/block/$sys
    grep -Fqx "PARTNAME=$name" "$node/uevent"
    IFS=: read -r major minor < "$node/dev"
    "$bb" mknod -m 0400 "$radio_dir/$name" b "$major" "$minor"
done

uio=
for dev in /sys/class/uio/uio*; do
    [ -r "$dev/name" ] && [ "$(cat "$dev/name")" = rmtfs ] || continue
    uio=$dev
    break
done
test -n "$uio"
IFS=: read -r major minor < "$uio/dev"
if [ ! -c /dev/qcom_rmtfs_uio1 ]; then
    "$bb" mknod -m 0600 /dev/qcom_rmtfs_uio1 c "$major" "$minor"
    uio_created=yes
fi
test "$(stat -Lc '%t:%T' /dev/qcom_rmtfs_uio1)" = "$(printf '%x:%x' "$major" "$minor")"

"$loader" --library-path "$bundle/mapper/lib:$bundle/lib" "$bundle/mapper/bin/pd-mapper" > "$lock/mapper.log" 2>&1 &
mapper=$!
"$loader" --library-path "$bundle/rmtfs/lib:$bundle/lib" "$bundle/rmtfs/rmtfs" \
    -r -P -o "$radio_dir" > "$lock/rmtfs.log" 2>&1 &
rmtfs=$!
sleep 1
kill -0 "$mapper"
kill -0 "$rmtfs"
printf 'marble_rmtfs=running|backing=read-only-shadow\n'

started=yes
"$bb" timeout -s KILL 20 /bin/sh -c 'printf "%s\n" start > "$1"' sh "$mss/state"
test "$(cat "$mss/state")" = running

node=
for _ in 1 2 3 4 5 6 7 8; do
    "$bb" timeout -s KILL 6 "$loader" --library-path "$bundle/mapper/lib:$bundle/lib" \
        "$bundle/mapper/bin/qrtr-lookup" > "$lock/services"
    node=$(awk '$1 == 2 && $4 == 0 {print $4; exit}' "$lock/services")
    if [ -n "$node" ] && awk -v node="$node" '
        $4 == node && ($1 == 3 || $1 == 11 || $1 == 16) { seen[$1] = 1 }
        END { exit !(seen[3] && seen[11] && seen[16]) }' "$lock/services"; then break; fi
    sleep 4
done
test -n "$node"

failed=0
for family in dms uim nas loc; do
    case "$family" in
        dms) query=--dms-get-operating-mode ;;
        uim) query=--uim-get-card-status ;;
        nas) query=--nas-get-serving-system ;;
        loc) query=--loc-get-operation-mode ;;
    esac
    if reply=$("$bb" timeout -s KILL 9 "$loader" --library-path "$bundle/lib" \
            "$bundle/qmicli" -d "qrtr://$node" "$query" 2>&1); then
        printf 'marble_qmi_request=ready|service=%s\n' "$family"
        printf '%s\n' "$reply" | awk '/Mode:|operation mode:|Card state:|Registration state:|CS:|PS:/ {
            sub(/^[[:space:]]+/, ""); print "marble_qmi_status=" $0 }'
    else
        printf 'marble_qmi_request=blocked|service=%s\n' "$family"
        failed=1
    fi
done
test "$failed" -eq 0
printf 'marble_qmi=ready|mode=read-only-status\n'
