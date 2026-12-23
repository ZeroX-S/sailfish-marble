#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Read-only candidate-4 initialization gate; opens no audio device.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
[ -f /run/marble-hardware ]
[ "$#" = 0 ]
[ "$(rpm -q --qf '%{RELEASE}' adaptation-marble-native-aw88263s)" = 4 ]
for entry in snd_soc_sc8280xp:r56.media-start1 snd_soc_aw88261:r56.aw88263s3 q6apm_dai:r56.7.lifecycle2; do
 [ "$(cat "/sys/module/${entry%:*}/version")" = "${entry#*:}" ]
done
(cd /usr/share/marble-native-aw88263s; sha256sum -c SHA256SUMS)
rpm -V adaptation-marble-native-aw88263s adaptation-marble-halium-audio adaptation-marble-halium-voicecall adaptation-marble-halium-official-std
[ "$(cat /sys/class/sound/card0/id)" = SM8475XiaomiMar ]
for pcm in 0p 1p 2c 3p 4c; do [ -c "/dev/snd/pcmC0D$pcm" ]; done
for unit in marble-halium-audio-prepare.service mce.service dsme.service marble-official-ims.service marble-halium-camera.service; do
 systemctl is-active --quiet "$unit"
 printf 'initialization_service=active|unit=%s\n' "$unit"
done
journalctl -b -u marble-halium-audio-prepare.service --no-pager -o cat -n 15
errors=$(journalctl -k -b --no-pager -o cat | grep -Ei 'lifecycle.*failed|q6apm.*(Error queuing|timeout|failed to|Failed to)' || :)
if [ -n "$errors" ]; then printf '%s\n' "$errors";exit 1;fi
runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 pactl list short sink-inputs
runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 pactl list short source-outputs
printf 'audio_start_order_initialization=ready|scope=read-only|boot=%s|playback=no|recording=no|suspend-requested=no|acoustic-verdict=not-tested\n' "$(cat /proc/sys/kernel/random/boot_id)"
