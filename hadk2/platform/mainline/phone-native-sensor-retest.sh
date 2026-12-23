#!/bin/sh
# Run from an unpacked sensor payload on the already pinned physical RAM boot.
set -eu
export PATH=/sbin:/usr/sbin:/usr/bin:/bin LC_ALL=C

fail()
{
    printf 'marble_sensor_retest=blocked|reason=%s\n' "$1"
    exit 1
}

if [ "$#" -lt 2 ] || [ "$#" -gt 4 ]; then
    printf 'usage: %s EXPECTED_BOOT_ID EXPECTED_RUN_ID [--restart-slpi] [--sensorfw]\n' "$0" >&2
    exit 2
fi
case "${3:-}:${4:-}" in :|--restart-slpi:|--sensorfw:|--restart-slpi:--sensorfw) ;; *) exit 2 ;; esac

bb=/marble-net/.watchdog/busybox
boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null) || fail boot-id-unavailable
[ "$boot" = "$1" ] || fail different-boot
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ] || fail kernel-identity
[ -x "$bb" ] && [ -f /marble-net/session-kept ] || fail no-ram-session
[ "$(cat /marble-net/mainline-identity)" = "$2 physical marble" ] || fail board-identity
[ "$(findmnt -nr -o FSTYPE --target /)" = tmpfs ] || fail root-not-ram
here=$(realpath "$(dirname "$0")")
case "$here" in /run/*) ;; *) fail payload-outside-run ;; esac
[ "$(findmnt -nr -o FSTYPE --target "$here")" = tmpfs ] || fail payload-not-ram
cd "$here"
printf 'marble_sensor_retest_identity=ready|boot_id=%s|id=%s\n' "$boot" "$2"

ecm_ready()
{
    [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]
}

slpi_device=/sys/bus/platform/devices/2400000.remoteproc
expected_root=$(readlink -f "$slpi_device")
[ -d "$expected_root" ] && [ -r "$slpi_device/of_node/compatible" ] || fail no-slpi-controller
tr '\000' '\n' < "$slpi_device/of_node/compatible" |
    grep -Fxq qcom,sm8450-slpi-pas || fail unexpected-slpi-compatible
slpi=
for proc in /sys/class/remoteproc/remoteproc*; do
    [ -r "$proc/firmware" ] || continue
    [ "$(cat "$proc/firmware")" = qcom/sm8475/xiaomi/marble/slpi2.mdt ] || continue
    case "$(readlink -f "$proc")" in
        "$expected_root"/remoteproc/*)
            [ -z "$slpi" ] || fail duplicate-slpi
            slpi=$proc
            ;;
    esac
done
[ -n "$slpi" ] && [ "$(cat "$slpi/name")" = slpi ] || fail no-signed-slpi-instance

fastrpc_device=/dev/fastrpc-sdsp
fastrpc_rpmsg=/sys/bus/rpmsg/devices/2400000.remoteproc:glink-edge.fastrpcglink-apps-dsp.-1.-1
fastrpc_child=/sys/bus/platform/devices/2400000.remoteproc:glink-edge:fastrpc:compute-cb

link_ready()
{
    [ "$(cat "$slpi/state")" = running ] || return 1
    [ -L "$fastrpc_rpmsg/driver" ] &&
        [ "$(basename "$(readlink "$fastrpc_rpmsg/driver")")" = qcom,fastrpc ] || return 1
    [ -L "$fastrpc_child@3/driver" ] && [ -c "$fastrpc_device" ] || return 1
    spec=$(stat -Lc '%t %T' "$fastrpc_device") || return 1
    set -- $spec
    [ "$#" -eq 2 ] || return 1
    [ "$(cat /sys/class/misc/fastrpc-sdsp/dev)" = "$((0x$1)):$((0x$2))" ]
}

sdsp_busy()
{
    device_number=$(stat -Lc '%t:%T' "$fastrpc_device" 2>/dev/null) || return 1
    for comm in /proc/[0-9]*/comm; do
        [ -r "$comm" ] && read -r process < "$comm" || continue
        case "$process" in hexagonrpcd|sscrpcd|ld-linux-aarch6*) ;; *) continue ;; esac
        for descriptor in "${comm%/comm}"/fd/*; do
            [ -c "$descriptor" ] || continue
            if [ "$(stat -Lc '%t:%T' "$descriptor" 2>/dev/null || :)" = "$device_number" ]; then
                return 0
            fi
        done
    done
    return 1
}

ecm_ready || fail no-ecm
sha256sum -c SENSOR-RUNTIME-SHA256SUMS >/dev/null || fail runtime-digest
sha256sum -c SENSOR-RW-SHA256SUMS >/dev/null || fail daemon-digest
firmware=$(realpath /lib/firmware)
[ "$(findmnt -nr -o FSTYPE --target "$firmware")" = tmpfs ] || fail firmware-not-ram
(cd "$firmware" && sha256sum -c "$here/SENSOR-FIRMWARE-SHA256SUMS" >/dev/null) || fail firmware-digest

scratch=$(mktemp -d "$here/retest.XXXXXX")
lock=/run/marble-sensor-retest.lock
locked=no
daemon=
cleanup()
{
    if [ -n "$daemon" ]; then
        kill "$daemon" 2>/dev/null || :
        wait "$daemon" 2>/dev/null || :
    fi
    rm -rf -- "$scratch"
    if [ "$locked" = yes ]; then rmdir "$lock"; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -m 0700 "$lock" || fail existing-retest
locked=yes

private=$scratch/root
registry=$private/registry
persist=$registry/sensors/persist
log=$scratch/hexagonrpc.log
mkdir -p "$private/bin" "$private/dev" "$persist"
chmod 0755 "$private" "$private/bin"
cp -p sensor-rw/bin/* "$private/bin/"
seed=$here/sensor-runtime/hexagonfs/sm8475/Xiaomi/marble
cp -R "$seed/socinfo" "$registry/"
cp -R "$seed/sensors/config" "$registry/sensors/"
cp -p "$seed/sensors/sns_reg.conf" "$registry/sensors/"
cp -R "$seed/sensors/registry/." "$persist/"
[ -d "$persist/registry" ] || fail registry-missing
[ -z "$(find "$registry" ! -type f ! -type d -print)" ] || fail registry-nonregular
chmod -R a+rX "$registry"
chown -R 65534:65534 "$persist"
chmod -R u+rwX "$persist"

polls='1 2 3 4 5 6 7 8 9 10'
if [ "${3:-}" = --restart-slpi ]; then
    if sdsp_busy; then fail existing-sdsp-owner; fi
    case "$(cat "$slpi/state")" in
        running)
            "$bb" timeout -k 1 10 sh -c 'printf "stop\n" > "$1/state"' slpi "$slpi" || fail slpi-stop
            ;;
        offline) ;;
        *) fail unexpected-slpi-state ;;
    esac
    for poll in $polls; do
        ecm_ready || fail ecm-during-slpi-stop
        if [ "$(cat "$slpi/state")" = offline ] && [ ! -e "$fastrpc_rpmsg" ]; then break; fi
        sleep 1
    done
    [ "$(cat "$slpi/state")" = offline ] && [ ! -e "$fastrpc_rpmsg" ] || fail stale-rpmsg
    printf 'marble_sensor_slpi=offline|old_rpmsg=removed\n'
    "$bb" timeout -k 1 12 sh -c 'printf "start\n" > "$1/state"' slpi "$slpi" || fail slpi-start
fi
for poll in $polls; do
    ecm_ready || fail ecm-during-link
    link_ready && break
    sleep 1
done
if ! link_ready; then
    printf 'marble_sensor_slpi=waiting|state=%s|rpmsg=%s|misc=%s\n' \
        "$(cat "$slpi/state")" "$(test -L "$fastrpc_rpmsg/driver" && printf bound || printf absent)" \
        "$(test -c "$fastrpc_device" && printf present || printf absent)"
    fail sdsp-link
fi
printf 'marble_sensor_slpi=ready|scope=slpi-only|sdsp_link=bound\n'
if sdsp_busy; then fail existing-sdsp-owner; fi

gateway_failure()
{
    grep -E '^(marble_fastrpc(_call)?=|Could not |Unsupported |launching |/bin/|sh:|mount:|unshare:)' \
        "$log" | tail -18 || :
    grep -Fxq marble_fastrpc=attached "$log" || fail fastrpc-attach
    grep -Fxq marble_fastrpc=registered "$log" || fail fastrpc-registration
    grep -Fxq marble_fastrpc=listener-initialized "$log" || fail fastrpc-listener-init
    if grep -q 'Could not fetch next FastRPC message:' "$log"; then fail fastrpc-link-lost; fi
    kill -0 "$daemon" 2>/dev/null || fail fastrpc-link-lost
}

"$bb" unshare -m sh -ec '
    private=$1
    mount --make-rprivate /
    mount -t tmpfs -o nosuid,dev,noexec,mode=0755,size=64k tmpfs "$private/dev"
    spec=$(stat -Lc "%t %T" /dev/fastrpc-sdsp)
    set -- "$@" $spec
    "$3" mknod -m 0600 "$private/dev/fastrpc-sdsp" c "$((0x$4))" "$((0x$5))"
    chown 65534:65534 "$private/dev/fastrpc-sdsp"
    exec "$2" "$private" /bin/ld-linux-aarch64.so.1 --library-path /bin \
        /bin/hexagonrpcd -f /dev/fastrpc-sdsp -d sdsp -s -R /registry
' isolate "$private" "$here/sensor-rw/chroot-drop" "$bb" > "$log" 2>&1 &
daemon=$!
for poll in $polls; do
    ecm_ready || fail ecm-during-daemon-start
    kill -0 "$daemon" 2>/dev/null || break
    if grep -Fxq marble_fastrpc=listener-initialized "$log"; then break; fi
    sleep 1
done
gateway_failure

passed=0
for item in accelerometer:Accelerometer gyroscope:Gyroscope magnetometer:Magnetometer \
    light:Light proximity:Proximity compass:Compass; do
    ecm_ready || fail ecm-during-samples
    kill -0 "$daemon" 2>/dev/null || gateway_failure
    name=${item%:*}
    label=${item#*:}
    status=0
    output=$scratch/$name.log
    samples=$here/sensor-runtime/ssc
    G_MESSAGES_DEBUG=all LD_LIBRARY_PATH="$samples/lib" "$bb" timeout -k 1 17 \
        "$samples/ssccli" --sensor "$name" --timeout 4 > "$output" 2>&1 || status=$?
    count=$(grep -c "^$label sensor measurement:" "$output" || :)
    printf 'marble_sensor_retest_samples=%s|count=%s|exit=%s\n' "$name" "$count" "$status"
    if [ "$count" -gt 0 ] && [ "$status" -eq 0 ]; then
        passed=$((passed + 1))
    else
        grep -E "SSC service|registry' sensor|Unable to initialize|assertion" "$output" | tail -4 || :
    fi
done
gateway_failure
requests=no
if grep -Fxq marble_fastrpc=received-request "$log"; then requests=yes; fi
writes=$(grep -Fxc marble_sensor_registry=write "$log" || :)
renames=$(grep -Fxc marble_sensor_registry=rename "$log" || :)
printf 'marble_sensor_registry=retest|requests=%s|writes=%s|renames=%s|sample_types=%s\n' \
    "$requests" "$writes" "$renames" "$passed"
[ "$passed" -gt 0 ] || {
    [ "$requests" = yes ] || fail no-fastrpc-requests
    [ "$writes" -gt 0 ] || fail registry-write-unobserved
    [ "$renames" -gt 0 ] || fail registry-rename-unobserved
    fail no-sensor-samples
}
result=partial
if [ "$passed" -eq 6 ]; then result=ready; fi
printf 'marble_sensor_retest=%s|scope=physical-samples|sample_types=%s|tested_types=6\n' "$result" "$passed"
if [ "${3:-}" = --sensorfw ] || [ "${4:-}" = --sensorfw ]; then
    kill -0 "$daemon" 2>/dev/null || gateway_failure
    sh "$here/sensorfw/phone-native-sensorfw-qt.sh" "$boot" "$2" "$daemon"
fi
