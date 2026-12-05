#!/bin/sh
# Explicit, one-stage diagnostic for the CRC-matched Marble VPU20 candidates.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077
release=5.10.245-gki-g992742f9cdcc
logroot=/var/log/marble-vpu20

fail() {
    printf 'vpu20: %s\n' "$*" >&2
    exit 1
}

usage() {
    echo "usage: $0 --stage {videocc|vidc} --accept-reset-risk [--dry-run] [--qemu-fixture]" >&2
    exit 2
}

[ "$#" -ge 3 ] && [ "$1" = --stage ] && [ "$3" = --accept-reset-risk ] || usage
stage=$2
case "$stage" in
    videocc) module=videocc_waipio; file=videocc-waipio.ko ;;
    vidc) module=msm_video; file=msm_video.ko ;;
    *) usage ;;
esac
shift 3
dry=no fixture=no
for option do
    case "$option" in
        --dry-run) [ "$dry" = no ] || usage; dry=yes ;;
        --qemu-fixture) [ "$fixture" = no ] || usage; fixture=yes ;;
        *) usage ;;
    esac
done

[ "$(id -u)" = 0 ] || fail "root is required"
[ "$(uname -r)" = "$release" ] && [ "$(uname -m)" = aarch64 ] || fail "expected aarch64 $release"
for tool in awk dmesg findmnt flock grep insmod modinfo mount readlink sha256sum stat sync tr umount; do
    command -v "$tool" >/dev/null || fail "missing $tool"
done

pack=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
candidate=$pack/kmods/$file
writer=$pack/bin/stream-sync
[ -x "$writer" ] || fail "missing sealed trace writer"
[ -f "$candidate" ] && [ -f "$pack/SHA256SUMS" ] || fail "run the sealed bundle copy"
(cd "$pack" && sha256sum -c SHA256SUMS >/dev/null) || fail "bundle checksum verification failed"
# sha256sum -c succeeds for a manifest containing only a subset of the bundle.
for entry in kmods/videocc-waipio.ko kmods/msm_video.ko probe-vpu20-traced.sh bin/stream-sync; do
    awk -v path="$entry" 'length($1) == 64 && $2 == path { found++ }
        END { exit(found != 1) }' "$pack/SHA256SUMS" || fail "missing sealed entry $entry"
done
expected="$release SMP preempt mod_unload modversions aarch64"
magic=$(modinfo -F vermagic "$candidate")
[ "${magic% }" = "$expected" ] || fail "unexpected candidate vermagic"
[ "$(modinfo -F name "$candidate")" = "$module" ] || fail "unexpected candidate module name"
seal=$(sha256sum "$pack/SHA256SUMS")
seal=${seal%% *}
boot=$(cat /proc/sys/kernel/random/boot_id)
vc_note=/sys/module/videocc_waipio/notes/.note.gnu.build-id
if [ "$fixture" = yes ]; then
    tr '\000' '\n' </sys/firmware/devicetree/base/compatible |
        grep -Fxq 'linux,dummy-virt' || fail "fixture mode requires QEMU virt"
    [ "$dry" = no ] || echo "vpu20: QEMU fixture preflight"
fi

storage() {
    disk=$(findmnt -T "$1" -rn -o MAJ:MIN) || fail "cannot resolve the log mount"
    [ -n "$disk" ] && [ -e "/sys/dev/block/$disk" ] || fail "logs require a block-backed mount ($disk)"
    case "$(findmnt -T "$1" -rn -o FSTYPE)" in
        ext4|f2fs|xfs|btrfs) ;;
        *) fail "unsupported log filesystem" ;;
    esac
    case ",$(findmnt -T "$1" -rn -o OPTIONS)," in
        *,rw,*) ;;
        *) fail "log mount must be read-write" ;;
    esac
}

device_path() {
    for device in /sys/bus/platform/devices/"$1".*; do
        [ -r "$device/of_node/compatible" ] || continue
        if tr '\000' '\n' < "$device/of_node/compatible" | grep -Fxq "$2"; then
            printf '%s\n' "$device"
            return 0
        fi
    done
    return 1
}

bound() {
    link=$(readlink "$1/driver/module") || return 1
    [ "${link##*/}" = "$2" ]
}

stage_preflight() {
    [ ! -e /sys/module/msm_video ] || fail "msm_video is already present"
    if [ "$fixture" = no ]; then
        vcdev=$(device_path aaf0000 qcom,cape-videocc) || fail "Cape VideoCC platform device missing"
        if [ "$stage" = vidc ]; then
            viddev=$(device_path aa00000 qcom,msm-vidc-ukee) || fail "Ukee VIDC platform device missing"
            [ ! -L "$viddev/driver" ] || fail "VIDC is already bound"
        fi
    fi
    case "$stage" in
        videocc)
            [ ! -e /sys/module/videocc_waipio ] || fail "videocc_waipio is already present"
            if [ "$fixture" = no ]; then
                [ ! -L "$vcdev/driver" ] || fail "VideoCC is already bound"
            fi
            ;;
        vidc)
            [ -e /sys/module/videocc_waipio ] || fail "complete the VideoCC stage first"
            receipt=
            if [ -r "$logroot/videocc.receipt" ]; then
                IFS= read -r receipt < "$logroot/videocc.receipt" || fail "unreadable VideoCC receipt"
            fi
            vc_identity=$(sha256sum "$vc_note") || fail "cannot verify the loaded VideoCC build ID"
            [ "$receipt" = "$boot $seal $fixture ${vc_identity%% *}" ] || fail "no successful VideoCC stage for this boot and bundle"
            if [ "$fixture" = no ]; then
                bound "$vcdev" videocc_waipio || fail "VideoCC candidate is not bound"
            fi
            ;;
    esac
    deps=$(modinfo -F depends "$candidate" | tr ',' '\n')
    for dep in $deps; do
        [ -d "/sys/module/$(printf '%s' "$dep" | tr '-' '_')" ] ||
            fail "preload and verify the external dependency $dep separately"
    done
}

[ ! -L "$logroot" ] || fail "log root must be a real directory"
if [ -e "$logroot" ]; then
    [ -d "$logroot" ] || fail "log root must be a directory"
    [ "$(stat -c '%u:%a' "$logroot")" = 0:700 ] || fail "log root must be root-owned, mode 0700"
    storage "$logroot"
else
    storage /var/log
fi
grep -qw tracefs /proc/filesystems || fail "tracefs unavailable"
[ -r /dev/kmsg ] || fail "/dev/kmsg unavailable"
stage_preflight
printf 'vpu20 preflight stage=%s module=%s block=%s fixture=%s dry=%s\n' "$stage" "$module" "$disk" "$fixture" "$dry"
[ "$dry" = no ] || exit 0

[ -d "$logroot" ] || mkdir -m 700 "$logroot"
storage "$logroot"
exec 9>"$logroot/.lock"
flock -n 9 || fail "another VPU20 trial is active"
stage_preflight
if [ "$stage" = videocc ]; then
    rm -f "$logroot/videocc.receipt"
fi
run=$(mktemp -d "$logroot/$stage.XXXXXXXX")
mountpoint=$run/tracefs
mkdir "$mountpoint"
instance='' trace_pid='' kmsg_pid='' mounted=no
cleanup() {
    trap - EXIT
    if [ -n "$instance" ]; then
        printf '0\n' > "$instance/tracing_on" || :
    fi
    for pid in $trace_pid $kmsg_pid; do
        kill "$pid" 2>/dev/null || :
        wait "$pid" 2>/dev/null || :
    done
    if [ -n "$instance" ]; then
        rmdir "$instance" || :
    fi
    if [ "$mounted" = yes ]; then
        umount "$mountpoint" || :
    fi
    rmdir "$mountpoint" || :
    sync
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
printf 'boot=%s\nseal=%s\nstage=%s\nfixture=%s\nblock=%s\n' \
    "$boot" "$seal" "$stage" "$fixture" "$disk" > "$run/session"
findmnt -T "$run" -rn -o TARGET,SOURCE,FSTYPE,MAJ:MIN,OPTIONS >> "$run/session"
modinfo "$candidate" >> "$run/session"
cat /proc/modules > "$run/modules-before"
dmesg > "$run/dmesg-before"
mount -t tracefs tracefs "$mountpoint"
mounted=yes
trace_dir=$mountpoint/instances/marble-vpu20-${run##*.}
mkdir "$trace_dir"
instance=$trace_dir
printf '128\n' > "$instance/buffer_size_kb"
for event in module/module_load module/module_free printk/console; do
    printf '1\n' > "$instance/events/$event/enable"
done
printf '1\n' > "$instance/tracing_on"
# Each write waits for data integrity completion on the backing filesystem.
"$writer" "$instance/trace_pipe" "$run/ftrace" 2>"$run/ftrace-reader.log" &
trace_pid=$!
"$writer" /dev/kmsg "$run/dmesg-live" 2>"$run/kmsg-reader.log" &
kmsg_pid=$!

marker() {
    marker_text="marble-vpu20 ${run##*/} $*"
    printf '%s\n' "$marker_text" > "$instance/trace_marker"
    printf '<6>%s\n' "$marker_text" > /dev/kmsg
    remaining=50
    while [ "$remaining" -gt 0 ]; do
        if ! kill -0 "$trace_pid" || ! kill -0 "$kmsg_pid"; then
            fail "trace writer exited (see $run)"
        fi
        if grep -Fq "$marker_text" "$run/ftrace" && grep -Fq "$marker_text" "$run/dmesg-live"; then
            return 0
        fi
        sleep 0.1
        remaining=$((remaining - 1))
    done
    fail "trace streams did not persist the marker (see $run)"
}

echo "vpu20: evidence in $run"
marker "before insmod $module"
sync
if insmod "$candidate" > "$run/insmod.log" 2>&1; then
    rc=0
else
    rc=$?
fi
marker "after insmod $module rc=$rc"
dmesg > "$run/dmesg-after"
cat /proc/modules > "$run/modules-after"
[ "$rc" = 0 ] && [ -d "/sys/module/$module" ] || fail "insertion failed (see $run)"

await_binding() {
    remaining=50
    while [ "$remaining" -gt 0 ]; do
        if bound "$1" "$2"; then
            return 0
        fi
        sleep 0.2
        remaining=$((remaining - 1))
    done
    fail "module present without a successful platform bind (see $run). Leave it loaded and stop the trial"
}

check_context_banks() {
    of_path=$(readlink -f "$viddev/of_node")
    for bank in non_secure_cb non_secure_pixel_cb secure_non_pixel_cb secure_bitstream_cb secure_pixel_cb; do
        child_path=
        for child in "$viddev"/*; do
            [ -L "$child/of_node" ] || continue
            if [ "$(readlink -f "$child/of_node")" = "$of_path/$bank" ]; then
                child_path=$child
                break
            fi
        done
        [ -n "$child_path" ] || fail "missing VIDC child $bank (see $run)"
        await_binding "$child_path" msm_video
    done
}

if [ "$fixture" = no ]; then
    case "$stage" in
        videocc) await_binding "$vcdev" "$module" ;;
        vidc) await_binding "$viddev" "$module"; check_context_banks ;;
    esac
fi
marker "stage complete $stage fixture=$fixture"
dmesg > "$run/dmesg-after"
if [ "$stage" = videocc ]; then
    vc_identity=$(sha256sum "$vc_note") || fail "cannot record the loaded VideoCC build ID"
    printf '%s %s %s %s\n' "$boot" "$seal" "$fixture" "${vc_identity%% *}" > "$run/videocc.receipt"
    mv "$run/videocc.receipt" "$logroot/videocc.receipt"
fi
sync
printf 'vpu20 stage=%s result=complete fixture=%s run=%s\n' "$stage" "$fixture" "$run"
