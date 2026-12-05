#!/bin/sh
# Run locally on Sailfish. Every emitted field is a metric or a fixed label.
# Camera preview accepts a normal UI switch during its observation window.
set -u
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
have() { command -v "$1" >/dev/null 2>&1; }
for tool in sh awk cat dd stat mktemp rm sleep; do
    have "$tool" || { echo "required_tool_missing=$tool"; exit 2; }
done
tmp=$(mktemp -d /tmp/marble-perf.XXXXXX) || exit 2
loadpid=
errors=0
cleanup() {
    if [ -n "$loadpid" ]; then kill "$loadpid" 2>/dev/null || :; wait "$loadpid" 2>/dev/null || :; fi
    rm -rf "$tmp"
}
trap cleanup 0
trap 'exit 1' HUP INT TERM
now() { read -r t rest < /proc/uptime && printf '%s\n' "$t"; }
skip() { printf '%s=unavailable reason=%s\n' "$1" "$2"; }
duration() {
    awk -v name="$1" -v start="$2" -v end="$3" -v units="$4" 'BEGIN{
        d=end-start
        if (d>0) printf "%s seconds=%.2f rate_per_s=%.2f\n",name,d,units/d
        else printf "%s seconds=<0.01 rate_per_s=unresolved\n",name
    }'
}
session() {
    # Fixed argument vector. The shell that owns temporary files stays outside the jail.
    if [ "$uid" = 100000 ]; then
        env XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
    elif [ "$uid" = 0 ] && have runuser; then
        runuser -u defaultuser -- env HOME=/home/defaultuser XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
    else
        return 125
    fi
}
# The stock BusyBox image omits timeout. Run a watchdog as the same uid
# as its command. Both children are reaped before the wrapper returns.
# The child shell expands these positional parameters.
# shellcheck disable=SC2016
deadline='
    seconds=$1; shift
    "$@" </dev/null & child=$!
    (
        sleep "$seconds" & timer=$!
        trap "kill $timer 2>/dev/null; wait $timer 2>/dev/null; exit 0" TERM
        wait "$timer" || exit
        kill -TERM "$child" 2>/dev/null || exit
        sleep 2
        kill -KILL "$child" 2>/dev/null || :
    ) </dev/null >/dev/null 2>&1 & guard=$!
    trap "kill -TERM $child 2>/dev/null" HUP INT TERM
    wait "$child"; rc=$?
    kill -TERM "$guard" 2>/dev/null || :
    wait "$guard" 2>/dev/null || :
    exit "$rc"
'
bounded() { sh -c "$deadline" sh "$@"; }
session_bounded() { session sh -c "$deadline" sh "$@"; }
uid=$(awk '/^Uid:/{print $2}' /proc/self/status)
resources() {
    phase=$1
    awk -v p="$phase" '/^(MemAvailable|MemFree):/{print "memory",p,$1,$2,"KiB"}' /proc/meminfo
    # Include the complete service cgroup, including workers whose comm is truncated.
    for cg in /proc/[0-9]*/cgroup; do
        proc=${cg%/cgroup}
        unit=$(awk -F/ '{for(i=1;i<=NF;i++) if ($i ~ /^marble-.*\.service$/) {
            sub(/@.*/,"@worker",$i); print $i; exit
        }}' "$cg" 2>/dev/null) || continue
        if [ -z "$unit" ]; then
            read -r comm 2>/dev/null < "$proc/comm" || continue
            case $comm in marble-*) unit=marble-process;; *) continue;; esac
        fi
        rss=$(awk '/^VmRSS:/{print $2}' "$proc/status" 2>/dev/null) || continue
        [ -n "$rss" ] || continue
        fd=unreadable
        if [ -r "$proc/fd" ] && [ -x "$proc/fd" ]; then
            set -- "$proc"/fd/[0-9]*
            case $1 in *'/*'|*'['*) fd=0;; *) fd=$#;; esac
        fi
        printf 'daemon phase=%s unit=%s pid=%s rss_kib=%s fds=%s\n' "$phase" "$unit" "${proc##*/}" "$rss" "$fd"
    done
}
thermal() {
    nfreq=0; ntemp=0
    for policy in /sys/devices/system/cpu/cpufreq/policy*; do
        [ -r "$policy/scaling_cur_freq" ] || continue
        read -r freq < "$policy/scaling_cur_freq" || continue
        nfreq=$((nfreq+1))
        printf 'cpu phase=%s policy=%s khz=%s\n' "$1" "${policy##*/}" "$freq"
    done
    for zone in /sys/class/thermal/thermal_zone*; do
        [ -r "$zone/temp" ] || continue
        read -r temp 2>/dev/null < "$zone/temp" || continue
        case $temp in ''|*[!0-9-]*) continue;; esac
        ntemp=$((ntemp+1))
        printf 'thermal phase=%s zone=%s millideg_c=%s\n' "$1" "${zone##*/}" "$temp"
    done
    echo "profile phase=$1 frequency_policies=$nfreq thermal_zones=$ntemp"
}
storage() {
    fs=$(stat -f -c %T /tmp 2>/dev/null) || fs=unknown
    echo "tmp_filesystem=$fs"
    # /proc/uptime has a 10 ms tick here. Repeat short transfers, bounded
    # to 128 MiB of writes, to obtain a measurable interval on tmpfs.
    for operation in write cached_read; do
        passes=0
        begin=$(now)
        while [ "$passes" -lt 8 ]; do
            if [ "$operation" = write ]; then
                dd if=/dev/zero of="$tmp/block" bs=1048576 count=16 conv=fsync 2>/dev/null &&
                    [ "$(stat -c %s "$tmp/block")" = 16777216 ]
            else
                dd if="$tmp/block" of=/dev/null bs=1048576 2>/dev/null
            fi || { rm -f "$tmp/block"; skip storage incomplete_transfer; errors=$((errors+1)); return; }
            passes=$((passes+1))
            end=$(now)
            if awk -v b="$begin" -v e="$end" 'BEGIN{exit !(e-b >= 0.05)}'; then break; fi
        done
        duration "tmp_${operation}_MiB" "$begin" "$end" "$((passes*16))"
    done
    rm -f "$tmp/block"
}
camera() {
    unit=marble-camera-hal.service
    if ! have journalctl || ! have ps || ! have sailjail || ! have env ||
       [ ! -S /usr/share/jolla-camera/marble.sock ] || [ ! -S /run/display/wayland-0 ]; then
        skip camera missing_session_or_tools; return
    fi
    # Do not acquire a camera already in use, including a boosted application.
    if ! { ps ax -o args 2>/dev/null && echo __complete__; } |
        awk '$1 ~ /(^|\/)jolla-camera(-lockscreen)?$/ {busy=1}
             $0=="__complete__"{ok=1} END{exit !ok || busy}'; then
        skip camera busy_or_unknown; return
    fi
    # A previous authorized socket client may still be flushing after its UI quit.
    if ! { bounded 5 journalctl -b -u "$unit" -n 150 -o cat --no-pager 2>/dev/null && echo __complete__; } |
        awk '/marble_camera_worker=prewarmed|marble_camera_frame_step=closed/{idle=1}
             /marble_camera_grant=Camera|marble_camera_frame_stream=ready/{idle=0}
             $0=="__complete__"{ok=1} END{exit !ok || !idle}'; then
        skip camera busy_or_unknown; return
    fi
    begin=$(now)
    # Displays a preview for up to twelve seconds. The owner may switch cameras
    # in the stock app. No synthetic input, JPEG, camera grant or setting is written.
    echo 'camera_window=12s switch_in_stock_app_to_sample_front_and_rear'
    session_bounded 12 env GST_DEBUG_NO_COLOR=1 GST_DEBUG=marblecamera:4 \
        QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=../../display/wayland-0 \
        sailjail -p jolla-camera -- /usr/bin/jolla-camera > "$tmp/preview" 2>&1 || :
    awk '
      function secs(v,a){split(v,a,":");return a[1]*3600+a[2]*60+a[3]}
      /NV12 frame 1 bytes=/{first=secs($1);sessions++}
      /NV12 frame 3 bytes=/ && first>0{d=(secs($1)-first)/2;if(d>0)printf "preview_session=%d first_two_intervals_mean_ms=%.2f fps=%.2f\n",sessions,1000*d,1/d;first=0;measured++}
      END{if(!measured) print "preview_cadence=unavailable"}' "$tmp/preview"
    bounded 5 journalctl -b -u "$unit" --since "1 minute ago" -o short-monotonic --no-pager > "$tmp/camera" 2>/dev/null || { skip camera journal_unreadable; return; }
    awk -v start="$begin" '{
        t=$0;sub(/^\[[ \t]*/,"",t);sub(/\].*/,"",t);if(t+0<start)next
        if(/marble_camera_grant=Camera\|/) grant=t
        if(/marble_camera_frame=ready\|id=[01]/ && grant) {
            id=$0; sub(/.*ready\|id=/,"",id); id=substr(id,1,1)
            printf "camera_session id=%s grant_to_first_ms=%.1f\n",id,(t-grant)*1000;grant=0;n++
        }
    }END{print "camera_sessions_observed=" n+0}' "$tmp/camera"
}
workers() {
    systemctl list-units 'marble-droidmedia-codec@*.service' --state=active,activating,deactivating --no-legend --no-pager > "$tmp/units" 2>/dev/null || return 1
    awk '/marble-droidmedia-codec@/{n++} END{print n+0}' "$tmp/units"
}
codec() {
    # Companion desktop entry uses the stock launcher and a fixed synthetic pipeline.
    if ! have systemctl || ! have gst-launch-1.0 || ! have sailjail || ! have env ||
       [ ! -f /usr/share/applications/marble-stability-codec.desktop ]; then
        skip codec missing_benchmark_launcher_or_tools; return
    fi
    workers_before=$(workers) || { skip codec unit_state_unavailable; return; }
    [ "$workers_before" = 0 ] || { skip codec in_use; return; }
    begin=$(now)
    session_bounded 25 env GST_DEBUG_NO_COLOR=1 GST_DEBUG=identity:7 sailjail -p marble-stability-codec -- /usr/bin/gst-launch-1.0 -q \
        videotestsrc num-buffers=60 ! video/x-raw,format=I420,width=176,height=144,framerate=15/1 ! \
        droidvenc ! video/x-vp9 ! droidvdec ! identity name=benchframes silent=false ! fakesink sync=false \
        > "$tmp/codec" 2>&1
    status=$?
    end=$(now)
    sleep 1
    after=$(workers) || after=unknown
    printf 'codec status=%s workers_before=%s workers_after=%s\n' "$status" "$workers_before" "$after"
    frames=$(awk '/<benchframes>.*chain/{n++} END{print n+0}' "$tmp/codec")
    printf 'codec_output_frames=%s\n' "$frames"
    if [ "$status" = 0 ] && [ "$frames" = 60 ] && [ "$after" = "$workers_before" ]; then
        duration codec_output_frames "$begin" "$end" "$frames"
    else
        errors=$((errors+1))
    fi
}
network() {
    if ! have ip || ! have ping; then skip network missing_tools; return; fi
    for kind in wifi cellular; do
        found=0
        for net in /sys/class/net/*; do
            iface=${net##*/}
            case $kind/$iface in wifi/wlan*|wifi/wlp*|cellular/rmnet_data*|cellular/wwan*) ;; *) continue;; esac
            # A gateway is local to this route. Point-to-point mobile links
            # may require an operator-supplied numeric IPv4 echo endpoint.
            routes=$(ip -4 route show table all dev "$iface" 2>/dev/null) || continue
            gateway=$(printf '%s\n' "$routes" | awk '$1=="default" && $2=="via"{print $3;exit}')
            if [ -z "$gateway" ] && [ "$kind" = cellular ]; then
                case $routes in *default*) gateway=${MARBLE_CELL_TEST_IP:-};; esac
            fi
            case $gateway in ''|*[!0-9.]*) continue;; esac
            found=1
            bounded 7 ping -n -I "$iface" -c 3 -W 1 "$gateway" > "$tmp/ping" 2>/dev/null || :
            awk -v k="$kind" '/packet loss/{for(i=1;i<=NF;i++)if($i~/%$/)printf "%s loss_pct=%.0f\n",k,$i+0;seen=1}
              /min\/avg\/max/{split($0,a," = ");split(a[2],v,"/");printf "%s avg_rtt_ms=%.3f\n",k,v[2]}
              END{if(!seen)print k,"unavailable=ping_failed"}' "$tmp/ping"
        done
        [ "$found" = 1 ] || skip "$kind" no_routed_echo_endpoint
    done
}
health() {
    if have pactl && have env && session_bounded 4 pactl list short sinks > "$tmp/sinks" 2>/dev/null &&
       session_bounded 4 pactl list short modules > "$tmp/modules" 2>/dev/null; then
        awk 'NF{s++;if($NF=="RUNNING")r++} END{print "audio_sinks="s+0,"running="r+0}' "$tmp/sinks"
        awk '$2=="module-marble-voicecall"{n++} END{print "voicecall_modules="n+0}' "$tmp/modules"
    else skip audio no_pulse_session; fi
    if have journalctl; then
        { bounded 12 journalctl -b --no-pager -q -o cat _COMM=pulseaudio 2>/dev/null && echo __complete__; } |
            awk '$0=="__complete__"{ok=1;next} {lines++}
                 tolower($0)~/underrun|underflow|xrun/{n++}
                 END{if(ok && lines)print "pulse_boot_underrun_messages="n+0;else print "pulse_boot_underruns=unavailable"}'
        { bounded 12 journalctl -b --no-pager -q -o cat _PID=1 2>/dev/null && echo __complete__; } |
            awk '/Scheduled restart job/{r++} /code=dumped|status=[0-9]+\/SEGV/{c++}
                 $0=="__complete__"{ok=1}
                 END{if(ok) print "pid1_boot_restart_messages="r+0,"crash_messages="c+0;else print "pid1=unavailable"}'
    fi
    if have systemctl && systemctl --failed --no-legend --no-pager > "$tmp/units" 2>/dev/null; then
        awk '/ failed /{n++} END{print "system_failed_units="n+0}' "$tmp/units"
    fi
    if have dmesg && dmesg > "$tmp/kernel" 2>/dev/null; then
        awk '/Oops:|Kernel panic|BUG: unable to handle/{o++} /WARNING:/{w++} END{print "dmesg_oops_signatures="o+0,"warning_signatures="w+0}' "$tmp/kernel"
    else skip kernel_log restricted; fi
}
resources before
thermal before
awk 'BEGIN{for(i=0;i<18000000;i++)v=(i%113)+v/2}' </dev/null &
loadpid=$!
thermal during
wait "$loadpid" || exit 1
loadpid=
thermal after
storage
camera
codec
network
health
resources after
echo "benchmark_complete=1 errors=$errors"
[ "$errors" = 0 ]
