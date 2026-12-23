#!/bin/sh
# One bounded read-only metadata window for the manually launched diagnostic.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
[ "$(id -u)" = 0 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
[ "$(cat /sys/module/q6prm_clocks/parameters/marble_v9_tdm)" = Y ]
[ "$(cat /sys/module/snd_q6apm/version)" = r56.pcm-size1 ]
owner() {
    "$bb" timeout -k 1 2 runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 "$@"
}
printf 'boot=';cat /proc/sys/kernel/random/boot_id
read -r start _ < /proc/uptime
deadline=$(awk -v t="$start" 'BEGIN{print int(t)+125}')
prev=init
first_pid=
seen=0
closed_polls=0
while :; do
    read -r ts _ < /proc/uptime
    [ "$(echo "$ts"|cut -d. -f1)" -lt "$deadline" ] || break
    pid=$(pidof harbour-audio-diagnostic || :)
    case "$pid" in ''|*[!0-9]*) if [ "$seen" = 1 ];then break;fi; sleep 0.5; continue ;; esac
    [ "$(readlink "/proc/$pid/exe" || :)" = /usr/bin/harbour-audio-diagnostic ] || break
    if [ "$first_pid" != "$pid" ];then
        printf 'app_pid=%s|uptime=%s\n' "$pid" "$ts"
        first_pid=$pid
    fi
    pcm=$(head -1 /proc/asound/card0/pcm0p/sub0/status)
    if [ "$pcm" = closed ];then
        record=closed
        if [ "$seen" = 1 ];then
            closed_polls=$((closed_polls+1))
            [ "$closed_polls" -lt 15 ] || break
        fi
    else
        closed_polls=0
        streams=$(owner pactl list sink-inputs) || { echo 'stream_query_failed'; break; }
        info=$(printf '%s\n' "$streams" |awk -v target="$pid" '
          function report() {
              if (hit) print "input=" id "|mute=" mute "|volume_left=" left "|volume_right=" right "|role=" role "|sink=" sink "|corked=" cork
          }
          /^Sink Input #/ {report(); id=$3; hit=0;mute=left=right=role=sink=cork="unknown"}
          /^[ \t]+Sink: /{sink=$2}
          /^[ \t]+Corked: /{cork=$2}
          /^[ \t]+Mute: /{mute=$2}
          /^[ \t]+Volume: /{
              left="unknown";right="unknown"
              for(i=2;i<NF;i++){
                if ($i=="front-left:" || $i=="mono:") left=$(i+1)
                if ($i=="front-right:") right=$(i+1)
              }
          }
          /application.process.id = /{gsub(/"/,"",$3);hit=($3==target)}
          /media.role = /{if ($3 ~ /^"[a-zA-Z_-]+"$/) role=$3}
          END{report()}')
        if [ -z "$info" ]; then sleep 0.25;continue;fi
        seen=1
        record="$pcm|$info"
    fi
    if [ "$record" != "$prev" ]; then
        printf 'uptime=%s|pcm=%s\n' "$ts" "$record"
        for chip in 0-0034 0-0035;do
            cat "/sys/bus/i2c/devices/$chip/v9_state"
        done
        if [ "$pcm" != closed ];then
            owner pactl list sinks |awk '/^[[:space:]]+Name: /{speaker=$2=="alsa_output.0.HiFi__Speaker__sink"} speaker && /^[[:space:]]+Volume: /{print "sink_volume=" $3; exit}' || :
            owner dbus-send --peer=unix:path=/run/user/100000/pulse/dbus-socket --print-reply /com/meego/mainvolume2 org.freedesktop.DBus.Properties.Get string:com.Meego.MainVolume2 string:CurrentStep |awk '/uint32/{print "step=" $NF}' || :
        fi
        prev=$record
    fi
    sleep 0.20
done
printf 'matching_stream=%s\n' "$seen"
printf 'end=';cut -d' ' -f1 /proc/uptime
