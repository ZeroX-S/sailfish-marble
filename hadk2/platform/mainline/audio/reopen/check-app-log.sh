#!/bin/sh
# Read-only summary for the current, user-initiated manual diagnostic.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
[ "$(cat /sys/module/snd_q6apm/version)" = r56.tdm-line1 ]
[ "$(rpm -q harbour-audio-diagnostic)" = harbour-audio-diagnostic-0.1.0-3.aarch64 ]
printf 'uptime=';cut -d' ' -f1 /proc/uptime
printf 'app_pid=';pidof harbour-audio-diagnostic || echo none
printf 'diagnostic_journal_start\n'
journalctl -b --no-pager -o short-monotonic _EXE=/usr/bin/harbour-audio-diagnostic |
 grep -E 'audio_diagnostic_(ui|event|playback|qml)=|qrc:.*(MainPage|harbour-audio-diagnostic).*:[0-9]|ReferenceError|TypeError|QQmlApplicationEngine failed' |
 tail -220 |cut -c1-328
printf 'diagnostic_journal_end\n'
# Retain only records from the specific App's feedback file, restricted to
# run IDs that have a playback-start marker from this boot.
f=/home/defaultuser/.local/share/org.codex/AudioDiagnostic/playback-feedback.tsv
if [ -f "$f" ];then
  journalctl -b -o cat --no-pager _EXE=/usr/bin/harbour-audio-diagnostic |
  sed -n 's/^.*audio_diagnostic_playback=start|run=\([0-9a-f-]\{36\}\)|.*/\1/p' |
  sort -u |awk -F '\t' 'FILENAME=="-" {ids[$1]=1;next} ($2 in ids) && ($3~/^(start|finish|segment|hearing|volume|volume_step|sweep_override|vibration|vibration_pulse)$/) {print}' - "$f" |tail -220
fi
printf 'diagnostic_feedback_end\n'
journalctl -b -k -o short-monotonic --no-pager |
 grep -Ei 'marble_tdm_|marble_aw_stop|marble_v9_start|failed to start APM port|DSP returned error|ASoC error|CMD timeout|[aA]udio.*underrun|[aA]udio.*overrun' | tail -70 || :
journalctl -b --no-pager -o short-monotonic _COMM=pulseaudio |grep -iE 'POLLOUT|[xu]nderrun|xrun|ALSA.*(error|fail)|[aA]ssertion|volume.*error'|tail -12 || :
for c in /sys/bus/i2c/devices/0-003[45]/v9_state;do cat "$c";done
for f in /proc/asound/card0/pcm*/sub*/status;do printf '%s=' "$f";head -1 "$f";done
printf 'current_display_power=';cat /sys/class/backlight/ae94000.dsi.0/bl_power
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
