#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Read-only initialization gate. This script never plays or records audio.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
[ -f /run/marble-hardware ]
[ "$#" -le 1 ]
expected_release=${1:-3}
case "$expected_release" in
 2) expected_pcm=r56.7.lifecycle1 ;;
 3) expected_pcm=r56.7.lifecycle2 ;;
 *) exit 2 ;;
esac
if [ "$(rpm -q --qf '%{RELEASE}' adaptation-marble-native-aw88263s)" != "$expected_release" ]; then
 printf 'audio_lifecycle_initialization=blocked|reason=candidate-not-installed|playback=no\n'
 exit 2
fi
[ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s2 ]
[ "$(cat /sys/module/q6apm_dai/version)" = "$expected_pcm" ]
(cd /usr/share/marble-native-aw88263s; sha256sum -c SHA256SUMS)
rpm -V adaptation-marble-native-aw88263s adaptation-marble-halium-audio adaptation-marble-halium-voicecall adaptation-marble-halium-official-std
[ "$(cat /sys/class/sound/card0/id)" = SM8475XiaomiMar ]
for unit in marble-halium-audio-prepare.service mce.service dsme.service marble-official-ims.service marble-halium-camera.service; do
 systemctl is-active --quiet "$unit"
 printf 'initialization_service=active|unit=%s\n' "$unit"
done
printf 'initialization_audio_journal\n'
journalctl -b -u marble-halium-audio-prepare.service --no-pager -o cat -n 15
errors=$(journalctl -k -b --no-pager -o cat | grep -Ei 'lifecycle.*failed|q6apm.*(Error queuing|timeout|failed to|Failed to)' || :)
if [ -n "$errors" ]; then
 printf '%s\n' "$errors"
 printf 'audio_lifecycle_initialization=failed|reason=kernel-audio-error|playback=no\n'
 exit 1
fi
printf 'current_streams_read_only\n'
runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 pactl list short sink-inputs
runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 pactl list short source-outputs
printf 'current_suspend_counters\n'
for file in /sys/power/suspend_stats/success /sys/power/suspend_stats/fail; do
 [ ! -r "$file" ] || { printf '%s=' "$file";cat "$file"; }
done
printf 'audio_lifecycle_initialization=ready|scope=initialization-read-only|boot=%s|playback=no|recording=no|suspend-requested=no|acoustic-verdict=not-tested\n' "$(cat /proc/sys/kernel/random/boot_id)"
