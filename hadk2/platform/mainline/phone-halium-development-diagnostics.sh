#!/bin/sh
set -eu

net=/marble-net
busybox=$net/.watchdog/busybox
web=$net/www
runtime=/run/marble-halium
IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
read -r run_id profile board < "$net/mainline-identity"

publish_kernel_logs()
{
    if [ -s "$net/android-kmsg/capture" ]; then
        "$busybox" tail -c 131072 "$net/android-kmsg/capture" > "$net/android-kmsg.new"
        mv "$net/android-kmsg.new" "$web/android-kmsg.log"
    fi
    "$busybox" dmesg | "$busybox" tail -n 220 > "$net/diagnostic-kernel.new"
    mv "$net/diagnostic-kernel.new" "$web/diagnostic-kernel.log"
}

publish_runtime_health()
{
    {
        printf 'marble_halium_runtime_health|id=%s|boot_id=%s|uptime=%s\n' "$run_id" "$boot_id" "$1"
        "$busybox" awk '/^(MemAvailable|Slab):/ { print }' /proc/meminfo
        if [ -r /proc/pressure/io ]; then
            "$busybox" sed 's/^/root_io_pressure|/' /proc/pressure/io
        fi
        "$busybox" ps -o pid,ppid,stat,comm |
            "$busybox" awk '$4 ~ /^(dropbear|dropbearmulti|mount|blkid|sha256sum|nscd|systemd|sh)$/ {
                print $1, $2, $3, $4
            }' |
            while read -r process parent state name; do
                task=/proc/$process
                [ -r "$task/wchan" ] || continue
                wait_site=$("$busybox" cat "$task/wchan") || continue
                printf 'runtime_control_task|pid=%s|ppid=%s|state=%s|name=%s|wait=%s\n' \
                    "$process" "$parent" "$state" "$name" "$wait_site"
            done
        "$busybox" ps -o stat,comm | "$busybox" awk '
            $2 ~ /^crash_dump(32|64)$/ { crashes++; states[substr($1, 1, 1)]++ }
            $2 == "tombstoned" { tombstones++ }
            END {
                printf "android_crash_handlers=%d|tombstoned_processes=%d\n", crashes, tombstones
                printf "android_crash_handler_states|running=%d|interruptible=%d|uninterruptible=%d|zombie=%d\n",
                    states["R"], states["S"], states["D"], states["Z"]
            }
        '
        cgroup=/sys/fs/cgroup/system.slice/droid-hal-init.service
        if [ -r "$cgroup/pids.current" ] && [ -r "$cgroup/pids.max" ] &&
            read -r current < "$cgroup/pids.current" && read -r maximum < "$cgroup/pids.max"
        then
            printf 'android_service_pids=%s|limit=%s\n' "$current" "$maximum"
        fi
    } > "$net/runtime-health.new"
    mv "$net/runtime-health.new" "$web/runtime-health.log"
    # Leave a small same-boot marker in reserved RAM for recovery without ECM.
    if [ "$profile:$board" = physical:marble ] && [ -c /dev/pmsg0 ] &&
        [ -r /sys/module/pstore/parameters/backend ] &&
        IFS= read -r backend < /sys/module/pstore/parameters/backend &&
        [ "$backend" = ramoops ]; then
        "$busybox" awk '
            NR == 1 { identity = $0 }
            /^android_crash_handler_states\|/ {
                sub(/^android_crash_handler_states\|/, "")
                printf "%s|%s\n", identity, $0
            }
        ' "$web/runtime-health.log" > /dev/pmsg0 || :
    fi
}

inspect_payload_cgroup()
{
    "$busybox" find /sys/fs/cgroup -type d -name lxc.payload.android | while IFS= read -r cgroup; do
        [ -r "$cgroup/cgroup.procs" ] || continue
        while IFS= read -r payload_pid; do
            task=/proc/$payload_pid
            [ -r "$task/status" ] || continue
            printf 'marble_halium_payload_cgroup|path=%s|pid=%s\n' "$cgroup" "$payload_pid"
            "$busybox" awk '/^(Name|State|Threads|NSpid):/ { print }' "$task/status" || :
            "$busybox" readlink "$task/exe" "$task/ns/pid" "$task/ns/net" || :
            if [ -S "$task/root/dev/socket/property_service" ]; then
                printf 'marble_halium_payload_property_socket=ready|pid=%s\n' "$payload_pid"
            fi
        done < "$cgroup/cgroup.procs"
    done
}

case "${1:-}" in
    pin)
        attempt=0
        until [ -s "$web/ssh-host-key.pub" ] && [ -s /run/marble-ssh/dropbear.pid ]; do
            attempt=$((attempt + 1))
            [ "$attempt" -lt 15 ] || exit 1
            sleep 1
        done
        kill -0 "$(cat /run/marble-ssh/dropbear.pid)"
        host_key_sha=$(sha256sum "$web/ssh-host-key.pub")
        printf 'marble_mainline_halium_development=ssh-ready|id=%s|boot_id=%s|board=%s|profile=%s|host_key_sha256=%s\n' \
            "$run_id" "$boot_id" "$board" "$profile" "${host_key_sha%% *}" > "$net/ssh-session.new"
        mv "$net/ssh-session.new" "$web/ssh-session"
        ;;
    capture)
        exec > "$web/android-init.log" 2>&1
        read -r uptime _ < /proc/uptime
        deadline=$((${uptime%%.*} + 180))
        while read -r uptime _ < /proc/uptime && [ "${uptime%%.*}" -lt "$deadline" ]; do
            if [ -f "$runtime/lxc.log" ] && cp "$runtime/lxc.log" "$net/lxc.new"; then
                mv "$net/lxc.new" "$web/halium-lxc.log"
            fi
            publish_kernel_logs
            publish_runtime_health "$uptime"
            lxc_info=0
            pid=$("$busybox" timeout 1 /usr/bin/lxc-info -n android -pH) || lxc_info=$?
            host_socket=no
            container_socket=no
            [ ! -S "$runtime/socket/property_service" ] || host_socket=yes
            root=
            case "$pid" in
                ''|*[!0-9]*|0|1) pid=none ;;
                *) root=/proc/$pid/root; [ ! -S "$root/dev/socket/property_service" ] || container_socket=yes ;;
            esac
            printf 'marble_halium_android_init|uptime=%s|lxc_info_status=%s|pid=%s|host_property_socket=%s|container_property_socket=%s\n' \
                "$uptime" "$lxc_info" "$pid" "$host_socket" "$container_socket"
            if [ -n "$root" ]; then
                "$busybox" readlink "/proc/$pid/exe" || :
                "$busybox" awk '/^(Name|State|Threads|NSpid):/ { print }' "/proc/$pid/status" || :
                "$busybox" timeout 1 "$busybox" ls -l "$root/dev/kmsg" "$root/system/bin/init" \
                    "$root/apex/com.android.runtime/bin/linker64" || :
            fi
            inspect_payload_cgroup
            # shellcheck disable=SC2016
            "$busybox" ps -o pid,ppid,comm | "$busybox" awk '$3 ~ /^lxc/ { print "marble_halium_lxc_process|" $0 }'
            # shellcheck disable=SC2016
            "$busybox" awk 'NF >= 8 && $8 ~ /lxc/ { print "marble_halium_lxc_unix|" $0 }' /proc/net/unix
            sleep 1
        done
        # Keep bounded snapshots available until the development boot ends.
        while [ -f "$net/session-kept" ] && read -r uptime _ < /proc/uptime; do
            publish_kernel_logs
            publish_runtime_health "$uptime"
            sleep 10
        done
        ;;
    *) exit 2 ;;
esac
