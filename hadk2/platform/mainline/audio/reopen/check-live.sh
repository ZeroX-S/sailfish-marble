#!/bin/sh
# Read-only acceptance of the exact paired RPM. Do not create playback clients.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
boot=$(cat /proc/sys/kernel/random/boot_id)
printf 'boot=%s\n' "$boot"
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
rpm -V adaptation-marble-native-aw88263s adaptation-marble-halium-audio adaptation-marble-halium-voicecall adaptation-marble-halium-official-std
[ "$(cat /run/marble-halium-audio/boot-id)" = "$boot" ]
for pair in snd_q6apm:r56.tdm-line1 q6prm_clocks:r56.v9-bclk2 q6apm_lpass_dais:r56.v9-tdm1 snd_soc_aw88261:r56.aw88263s5-uls snd_soc_sc8280xp:r56.media-start2 q6apm_dai:r56.7.lifecycle2; do
    file="/sys/module/$(echo "$pair" |cut -d: -f1)/version"
    [ "$(cat "$file")" = "$(echo "$pair" |cut -d: -f2)" ]
    echo "loaded=$pair"
done
for pair in snd_soc_aw88261:471b065a141cfc2b914b26a4dcff08379b768635 snd_q6apm:355063afb9f6699cdcad033ed7a504a23affbda3 q6prm_clocks:619431a0c9d133691c7b2e384fc67547030b07ad q6apm_lpass_dais:c04aafdc0b302e70530d1f92d6db52fe72620e23; do
    file="/sys/module/$(echo "$pair" |cut -d: -f1)/notes/.note.gnu.build-id"
    [ "$(od -An -tx1 -v "$file" |tr -d ' \n')" = "040000001400000003000000474e5500$(echo "$pair" |cut -d: -f2)" ]
    echo "loaded_build_id=$pair"
done
[ -c /dev/marble_voice_gpr ]
[ "$(cat /sys/module/snd_soc_aw88261/parameters/marble_top_legacy)" = Y ]
[ "$(cat /sys/module/snd_q6apm/parameters/marble_tdm_endpoint)" = 2 ]
[ "$(cat /sys/module/q6prm_clocks/parameters/marble_v9_tdm)" = Y ]
(cd /usr/share/marble-native-aw88263s;sha256sum -c SHA256SUMS)
[ "$(cat /sys/fs/ext4/dm-0/errors_count)" = 0 ]
# Match BUG as a separate token. The suffix of binder_debug: is not a kernel BUG.
journal=$(journalctl -b -k -o short-monotonic --no-pager |grep -Ei 'marble_tdm|marble_aw_stop|marble_v9_start|failed to start APM port|DSP returned error|Failed to set Marble TDM|marble_media_start|ASoC error|CMD timeout|error -22|(^|[^[:alnum:]_])BUG:|Kernel panic|Oops:' || :)
echo "$journal"
# GET_SPF_STATE can time out on initial APM registration (seen on 6, 7 and
# 8). Report it separately only if strictly before the first clock vote.
# Timeout of any clock, SET_CFG, START or later command always fails.
printf '%s\n' "$journal" |awk '
/marble_tdm_bclk/ {voted=1}
/CMD timeout/ {
 if (!voted && index($0, "CMD timeout for [1001021] opcode")) early++
 else unexpected++
}
END {printf "early_get_spf_state_timeout=%d|other_timeouts=%d\n",early,unexpected;exit unexpected!=0}'
bad=$(printf '%s\n' "$journal" |grep -Ei 'failed to start APM port|DSP returned error|Failed to set Marble TDM|ASoC error|error -22|(^|[^[:alnum:]_])BUG:|Kernel panic|Oops:|marble_tdm.*rc=-|marble_v9_start=failed' || :)
[ -z "$bad" ]
printf '%s\n' "$journal" |grep -Fq 'marble_tdm_bclk|id=0x204|rate=12288000|attr=4|root=0|rc=0'
printf '%s\n' "$journal" |grep -Fq 'marble_tdm_sink|iid=0x6061|pid=0x800113c|attr=4|rc=0'
printf '%s\n' "$journal" |grep -Fq 'marble_tdm_media|mode=2|lane_param=2|slot_mask=3|size=104|rc=0'
for chip in 0-0034 0-0035; do
    printf '%s\n' "$journal" |grep -Fq "$chip: marble_v9_start=ready"
    cat "/sys/bus/i2c/devices/$chip/v9_state"
done
owner() { /usr/libexec/marble-official/busybox timeout -k 1 5 runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 "$@"; }
owner pactl list short cards
owner pactl list short sinks
owner pactl list short sources
owner pactl list cards | grep 'Active Profile:'
screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)
echo "panel=$screen"
for f in /proc/asound/card0/pcm*/sub*/status; do printf '%s=' "$f";cat "$f";done
grep -F 'LPASS_CLK_ID_TER_TDM_IBIT' /sys/kernel/debug/clk/clk_summary || :
printf '%s\n' "$journal" |grep -Eq '0-0034: marble_aw_stop\|channel=0\|generation=[0-9]+\|legacy=1\|read_rc=0.*stop_rc=0'
printf '%s\n' "$journal" |grep -Eq '0-0035: marble_aw_stop\|channel=1\|generation=[0-9]+\|legacy=0\|read_rc=0.*stop_rc=0'
echo 'top_legacy=1|tdm_endpoint=2|pcm_size=loaded|paired_tdm=ready|prm=4|sink=4|both_amps_ready=1|no_test_sound_requested=1'
