#!/bin/sh
set -eu

usage()
{
    printf '%s\n' "usage: $0 EXPECTED_BOOT_ID CAMERA_ID --single-frame --accept-reset-risk" >&2
    exit 2
}

[ "$#" -eq 4 ] || usage
expected_boot=$1
camera_id=$2
[ "$3" = --single-frame ] && [ "$4" = --accept-reset-risk ] || usage
case "$camera_id" in 0|1) ;; *) usage ;; esac

[ "$(id -u)" -eq 0 ]
test "$(cat /proc/sys/kernel/random/boot_id)" = "$expected_boot"
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fqx VERSION_ID=5.3.0.22 /etc/sailfish-release
test "$(uname -r)" = 5.10.245-gki-g992742f9cdcc
test -d /sys/module/camera
test -d /sys/module/synx_driver
test -d /sys/module/qcom_ipc_lite

bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)
log_parent=/var/log/marble-camera
mkdir -p "$log_parent"
umask 077
run_id=$(date -u +%Y%m%dT%H%M%SZ)
log_dir=$log_parent/$run_id
mkdir "$log_dir"
lock=/run/marble-camera-frame-trace.lock
mkdir -m 0700 "$lock"

trace_mount=$log_dir/tracefs
trace_base=
trace_mounted=
group=marble_camera_$$
instance=
event_file=
probes=
dmesg_pid=
trace_pid=
sync_pid=

stop_child()
{
    child=$1
    [ -n "$child" ] || return 0
    kill "$child" 2>/dev/null || :
    wait "$child" 2>/dev/null || :
}

cleanup()
{
    stop_child "$trace_pid"
    stop_child "$dmesg_pid"
    stop_child "$sync_pid"
    if [ -n "$instance" ] && [ -d "$instance" ]; then
        printf '0\n' > "$instance/tracing_on" 2>/dev/null || :
    fi
    if [ -n "$event_file" ]; then
        for name in $probes; do
            printf '%s\n' "-:$group/$name" >> "$event_file" 2>/dev/null || :
        done
    fi
    if [ -n "$instance" ] && [ -d "$instance" ]; then rmdir "$instance" 2>/dev/null || :; fi
    if [ -n "$trace_mounted" ]; then
        umount "$trace_mount" 2>/dev/null || :
        rmdir "$trace_mount" 2>/dev/null || :
    fi
    rmdir "$lock" 2>/dev/null || :
}
trap cleanup EXIT
trap 'exit 1' INT TERM

add_probe()
{
    probe_name=$1
    definition=$2
    required=$3
    if printf '%s\n' "$definition" >> "$event_file"; then
        probes="$probes $probe_name"
        printf 'marble_camera_probe=armed|name=%s\n' "$probe_name" >> "$log_dir/probes.log"
    elif [ "$required" = yes ]; then
        printf 'marble_camera_probe=blocked|name=%s\n' "$probe_name" >&2
        exit 1
    else
        printf 'marble_camera_probe=unavailable|name=%s\n' "$probe_name" >> "$log_dir/probes.log"
    fi
}

camera_entry()
{
    probe_name=$1
    symbol=$2
    add_probe "$probe_name" "p:$group/$probe_name camera:$symbol" "$3"
}

camera_return()
{
    probe_name=$1
    symbol=$2
    add_probe "$probe_name" "r:$group/$probe_name camera:$symbol ret=\$retval:s32" "$3"
}

dynamic_entry()
{
    probe_name=$1
    symbol=$2
    location=$(awk -v wanted="$symbol" '
        $3 == wanted {
            module = $4
            if (module ~ /^\[/) {
                gsub(/[\[\]]/, "", module)
                print module ":" $3
            } else {
                print $3
            }
            exit
        }
    ' /proc/kallsyms)
    if [ -n "$location" ]; then
        add_probe "$probe_name" "p:$group/$probe_name $location" no
    else
        printf 'marble_camera_probe=unavailable|name=%s|symbol=%s\n' "$probe_name" "$symbol" >> "$log_dir/probes.log"
    fi
}

dynamic_return()
{
    probe_name=$1
    symbol=$2
    location=$(awk -v wanted="$symbol" '
        $3 == wanted {
            module = $4
            if (module ~ /^\[/) {
                gsub(/[\[\]]/, "", module)
                print module ":" $3
            } else {
                print $3
            }
            exit
        }
    ' /proc/kallsyms)
    if [ -n "$location" ]; then
        add_probe "$probe_name" "r:$group/$probe_name $location ret=\$retval:s32" no
    else
        printf 'marble_camera_probe=unavailable|name=%s|symbol=%s\n' "$probe_name" "$symbol" >> "$log_dir/probes.log"
    fi
}

if [ -d /sys/kernel/tracing/instances ] && [ -w /sys/kernel/tracing/kprobe_events ]; then
    trace_base=/sys/kernel/tracing
elif [ -d /sys/kernel/debug/tracing/instances ] && [ -w /sys/kernel/debug/tracing/kprobe_events ]; then
    trace_base=/sys/kernel/debug/tracing
else
    mkdir "$trace_mount"
    mount -t tracefs tracefs "$trace_mount"
    trace_base=$trace_mount
    trace_mounted=1
fi
test -d "$trace_base/instances" -a -w "$trace_base/kprobe_events"
event_file=$trace_base/kprobe_events
instance=$trace_base/instances/$group
mkdir "$instance"
printf '0\n' > "$instance/tracing_on"
printf 'mono\n' > "$instance/trace_clock"

camera_entry crm_process_trigger cam_req_mgr_process_trigger yes
camera_return crm_process_trigger_return cam_req_mgr_process_trigger yes
camera_entry crm_notify_trigger cam_req_mgr_cb_notify_trigger no
camera_entry sensor_command cam_sensor_driver_cmd yes
camera_return sensor_command_return cam_sensor_driver_cmd yes
camera_entry sensor_apply_request cam_sensor_apply_request no
camera_return sensor_apply_request_return cam_sensor_apply_request no
camera_entry csiphy_config cam_csiphy_core_cfg yes
camera_return csiphy_config_return cam_csiphy_core_cfg yes
camera_entry cpas_hardware_start cam_cpas_hw_start no
camera_return cpas_hardware_start_return cam_cpas_hw_start no
camera_entry cpas_start cam_cpas_start no
camera_return cpas_start_return cam_cpas_start no
camera_entry cpas_ahb_vote cam_cpas_util_vote_bus_client_level no
camera_return cpas_ahb_vote_return cam_cpas_util_vote_bus_client_level no
camera_entry cpas_axi_vote cam_cpas_util_vote_bus_client_bw no
camera_return cpas_axi_vote_return cam_cpas_util_vote_bus_client_bw no
camera_entry ife_start cam_ife_mgr_start_hw no
camera_return ife_start_return cam_ife_mgr_start_hw no
camera_entry csid_v1_start cam_ife_csid_ver1_start no
camera_return csid_v1_start_return cam_ife_csid_ver1_start no
camera_entry csid_v2_start cam_ife_csid_ver2_start no
camera_return csid_v2_start_return cam_ife_csid_ver2_start no
camera_entry icp_hw_open cam_icp_mgr_hw_open no
camera_return icp_hw_open_return cam_icp_mgr_hw_open no
camera_entry icp_proc_boot cam_icp_mgr_proc_boot no
camera_return icp_proc_boot_return cam_icp_mgr_proc_boot no
camera_entry icp_hfi_init cam_icp_mgr_hfi_init no
camera_return icp_hfi_init_return cam_icp_mgr_hfi_init no
camera_entry icp_fw_init cam_icp_mgr_send_fw_init no
camera_return icp_fw_init_return cam_icp_mgr_send_fw_init no
camera_entry vfe_start cam_vfe_start no
camera_return vfe_start_return cam_vfe_start no
camera_entry smmu_map cam_smmu_map_user_iova no
camera_return smmu_map_return cam_smmu_map_user_iova no
camera_entry sync_create cam_sync_create no
camera_return sync_create_return cam_sync_create no
camera_entry sync_signal cam_sync_signal no
camera_return sync_signal_return cam_sync_signal no
camera_entry sync_wait cam_sync_wait no
camera_return sync_wait_return cam_sync_wait no
camera_entry sync_destroy cam_sync_destroy no
camera_return sync_destroy_return cam_sync_destroy no
dynamic_entry smmu_context_fault arm_smmu_context_fault
dynamic_entry smmu_device_fault arm_smmu_device_fault
dynamic_entry qcom_iommu_fault qcom_iommu_fault_handler
dynamic_return mmrm_set_value mmrm_client_set_value
dynamic_return mmrm_set_value_range mmrm_client_set_value_in_range
dynamic_return mmrm_get_value mmrm_client_get_value
dynamic_entry regulator_enable regulator_enable
dynamic_return regulator_enable_return regulator_enable
dynamic_return regulator_set_voltage regulator_set_voltage
dynamic_return clk_set_rate clk_set_rate

printf '0\n' > "$instance/tracing_on"
if [ -w "$instance/buffer_size_kb" ]; then printf '2048\n' > "$instance/buffer_size_kb"; fi
printf 'boot_id=%s\ncamera_id=%s\n' "$expected_boot" "$camera_id" > "$log_dir/run.txt"
printf 'hal_root=%s\n' "$MARBLE_HAL_ROOT" >> "$log_dir/run.txt"
cat /proc/interrupts > "$log_dir/interrupts.before"
cat /sys/kernel/debug/wakeup_sources > "$log_dir/wakeup_sources.before" 2>/dev/null || :
for path in /sys/kernel/debug/*smmu* /sys/kernel/debug/*iommu*; do
    [ -e "$path" ] || continue
    printf '%s\n' "$path" >> "$log_dir/smmu.paths"
    if [ -f "$path" ] && [ -r "$path" ]; then
        sed -n '1,120p' "$path" >> "$log_dir/smmu.before"
    fi
    for child in "$path"/*; do
        [ -f "$child" ] && [ -r "$child" ] || continue
        printf 'path=%s\n' "$child" >> "$log_dir/smmu.before"
        sed -n '1,120p' "$child" >> "$log_dir/smmu.before"
    done
done
for path in /sys/class/remoteproc/remoteproc*; do
    [ -r "$path/name" ] && [ -r "$path/state" ] || continue
    printf '%s|%s|%s\n' "$(basename "$path")" "$(cat "$path/name")" "$(cat "$path/state")" \
        >> "$log_dir/remoteproc.before"
done
iw dev wlan0 link > "$log_dir/wlan.before" 2>&1 || :
dmesg -w > "$log_dir/dmesg.live" 2>&1 &
dmesg_pid=$!
cat "$instance/trace_pipe" > "$log_dir/ftrace.live" 2>&1 &
trace_pid=$!
(while :; do sync; sleep 1; done) &
sync_pid=$!
printf 'marble_camera_capture=armed|single_frame=1|camera_id=%s|trace=%s\n' \
    "$camera_id" "$log_dir" | tee "$log_dir/capture.log"
printf '1\n' > "$instance/events/$group/enable"
printf '1\n' > "$instance/tracing_on"

rc=0
MARBLE_CAMERA_TRACE_DIR=$log_dir \
    "$bundle/probe-camera-frames.sh" "$expected_boot" capture "$camera_id" \
    > "$log_dir/frame-probe.log" 2>&1 || rc=$?

printf '0\n' > "$instance/tracing_on"
sleep 1
stop_child "$trace_pid"
trace_pid=
stop_child "$dmesg_pid"
dmesg_pid=
stop_child "$sync_pid"
sync_pid=
cat "$instance/trace" > "$log_dir/ftrace.snapshot"
cat /proc/interrupts > "$log_dir/interrupts.after"
cat /sys/kernel/debug/wakeup_sources > "$log_dir/wakeup_sources.after" 2>/dev/null || :
iw dev wlan0 link > "$log_dir/wlan.after" 2>&1 || :
printf 'marble_camera_capture=%s|mode=single-frame|log=%s\n' \
    "$(if [ "$rc" -eq 0 ]; then printf ready; else printf blocked; fi)" "$log_dir" \
    | tee -a "$log_dir/capture.log"
test "$rc" -eq 0
