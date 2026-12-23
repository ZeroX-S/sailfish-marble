#!/bin/sh
# Temporary instance for existing driver control traffic only. No PCM memory,
# microphone, monitor, playback command, register access or mixer operation.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s4-v9 ]
[ "$(cat /sys/module/snd_q6apm/version)" = r56.tdm-line1 ]
[ "$(cat /sys/module/snd_q6apm/parameters/marble_tdm_endpoint)" = 2 ]
tr=/sys/kernel/debug/tracing
on=$(cat "$tr/tracing_on")
current=$(cat "$tr/current_tracer")
[ "$on" = 0 ] && [ "$current" = nop ] || exit 11
for s in /proc/asound/card0/pcm*/sub*/status; do [ "$(cat "$s")" = closed ] || exit 12; done
dir=$tr/instances/marble-reopen-$$
mkdir "$dir"
cleanup() {
    code=$?
    trap - EXIT HUP INT TERM
    trap '' PIPE
    set +e
    printf 0 > "$dir/tracing_on" || code=1
    printf 'trace_begin\n'
    cat "$dir/trace" || code=1
    printf 'trace_end\n'
    cat "$dir"/per_cpu/cpu*/stats || code=1
    printf 0 > "$dir/events/enable" || code=1
    printf nop > "$dir/current_tracer" || code=1
    printf '\n' > "$dir/set_ftrace_filter" || code=1
    rmdir "$dir" || code=1
    [ ! -d "$dir" ] && [ "$(cat "$tr/tracing_on")" = "$on" ] &&
        [ "$(cat "$tr/current_tracer")" = "$current" ] &&
        [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || code=1
    echo "cleanup=$code"
    exit "$code"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 0 > "$dir/tracing_on"
printf 1024 > "$dir/buffer_size_kb"
printf mono > "$dir/trace_clock"
for pair in snd_pcm:snd_pcm_stop_xrun q6apm_dai:q6apm_dai_open q6apm_dai:q6apm_dai_close q6apm_dai:q6apm_dai_trigger \
    snd_q6apm:q6apm_graph_start snd_q6apm:q6apm_graph_stop snd_q6apm:q6apm_write_async snd_q6apm:audioreach_gain_set_vol_ctrl \
    snd_soc_aw88261:aw88261_trigger snd_soc_aw88261:aw88261_volume_set snd_soc_aw88261:aw88263s_start_locked \
    snd_soc_aw88261:aw88263s_v9_stop_transaction snd_soc_aw88261:aw88263s_v9_mute; do
    printf '%s:mod:%s\n' "${pair#*:}" "${pair%%:*}" >> "$dir/set_ftrace_filter"
done
[ "$(wc -l < "$dir/set_ftrace_filter")" -eq 13 ]
cat "$dir/set_ftrace_filter"
printf function > "$dir/current_tracer"
for ev in regmap_reg_read regmap_reg_write; do
    printf '(name == "0-0034" || name == "0-0035") && (reg <= 8 || reg == 16 || reg == 18 || reg == 19 || reg == 96 || reg == 97 || reg == 102)\n' > "$dir/events/regmap/$ev/filter"
    printf 1 > "$dir/events/regmap/$ev/enable"
done
cat /sys/bus/i2c/devices/0-003[45]/v9_state
printf 1 > "$dir/tracing_on"
printf 'observe_start\n' > "$dir/trace_marker"
read -r now _ < /proc/uptime
echo "boot=$boot|observer_start=$now|seconds=150"
deadline=$((${now%%.*} + 150))
while [ "${now%%.*}" -lt "$deadline" ]; do
    sleep 1
    read -r now _ < /proc/uptime
done
printf 'observe_end\n' > "$dir/trace_marker"
printf 0 > "$dir/tracing_on"
cat /sys/bus/i2c/devices/0-003[45]/v9_state
echo "observer_end=$now"
