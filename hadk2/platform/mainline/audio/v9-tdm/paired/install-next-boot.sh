#!/bin/sh
# For the pinned native7 phone and the reviewed native8 files only.
# Deliberately no live module insertions, service restarts or boot writes.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
stage=$1
boot=$2
mode=$3
case "$stage" in /run/marble-v9-tdm.????????) ;; *) exit 2;; esac
[ -d "$stage" ] && [ ! -L "$stage" ]
[ "$(findmnt -nr -o FSTYPE --target "$stage")" = tmpfs ]
cd "$stage"
bb=/usr/libexec/marble-official/busybox
native=/usr/share/marble-native-aw88263s
pkg=adaptation-marble-native-aw88263s
old=$pkg-0.1-7.aarch64
rollback=$pkg-0.1-6.aarch64
new=$pkg-0.1-8.aarch64
wrote=0
commit=0
finish() {
    rc=$?
    trap - EXIT HUP INT TERM
    if [ "$rc" != 0 ] && [ "$wrote" = 1 ] && [ "$commit" = 0 ]; then
        echo "audio8_rollback=starting|original_exit=$rc"
        if [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] &&
           "$bb" timeout -k 5 45 rpm -Uvh --oldpackage --replacepkgs old6.rpm &&
           [ "$(rpm -q "$pkg")" = "$rollback" ] && rpm -V "$pkg"; then
            echo 'audio8_rollback=restored-native6'
        else
            echo 'audio8_rollback=failed'
            rc=90
        fi
    fi
    echo "audio8_exit=$rc|commit=$commit"
    echo "$rc" > exit
    exit "$rc"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM
owner() { "$bb" timeout -k 2 6 runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 "$@"; }
idle() {
    for sim in /ril_0 /ril_1; do
        [ "$(busctl --timeout=3 call org.ofono "$sim" org.ofono.VoiceCallManager GetCalls)" = 'a(oa{sv}) 0' ]
    done
    streams=$(owner pactl list short sink-inputs)
    captures=$(owner pactl list short source-outputs)
    [ -z "$streams$captures" ]
    for pcm in /proc/asound/card0/pcm*/sub*/status; do
        [ "$(cat "$pcm")" = closed ]
    done
}
core() {
    [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
    [ "$(cat /sys/fs/ext4/dm-0/errors_count)" = 0 ]
    [ -S /run/display/wayland-0 ] && pidof lipstick >/dev/null || exit 1
    for unit in marble-halium-audio-prepare.service droid-hal-init.service marble-halium-hwc2-session.service \
      marble-halium-camera.service marble-official-ims.service mce.service dsme.service sshd.socket; do
        systemctl is-active --quiet "$unit"
    done
    rpm -V "$pkg" adaptation-marble-halium-audio adaptation-marble-halium-voicecall \
        adaptation-marble-halium-official-std adaptation-marble-boot-feedback adaptation-marble-startup-readiness
    [ "$(od -An -tx1 -v /sys/module/q6prm_clocks/notes/.note.gnu.build-id | tr -d ' \n')" = 040000001400000003000000474e5500add9a660b81a24e81a060baa926a66ac9f1c38d5 ]
}
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
grep -Fxq ID=sailfishos /etc/sailfish-release
tr '\000' '\n' < /proc/device-tree/compatible | grep -Fxq xiaomi,marble
[ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s4-v9 ]
[ "$(cat /sys/module/snd_soc_sc8280xp/version)" = r56.media-start2 ]
[ "$(cat /sys/module/q6apm_dai/version)" = r56.7.lifecycle2 ]
[ "$(rpm -q "$pkg")" = "$old" ]
[ ! -e "$native/q6apm-lpass-dais.ko" ]
[ "$(cat /sys/module/q6prm_clocks/parameters/marble_v9_tdm)" = N ]
[ "$(od -An -tx1 -v /sys/module/q6apm_lpass_dais/notes/.note.gnu.build-id | tr -d ' \n')" = 040000001400000003000000474e5500171705b221e3456ef5188133aeb3b26abc340fa8 ]
[ "$(sha256sum /usr/share/marble-official/audio/modules/q6apm-lpass-dais.ko |cut -d' ' -f1)" = 086537cbf6d519781be039eb78e376f20c1cc4997739f43c63ea51d079ba8c5a ]
[ "$(sha256sum "$native/q6prm-clocks.ko" |cut -d' ' -f1)" = 2e6776cd430b57f88d9c4a94cd12d01d430511cd7869547c68182b60d9520c55 ]
grep -Fxq 'blacklist q6apm_lpass_dais' /etc/modprobe.d/90-marble-btpower-manual.conf
/usr/libexec/marble-official/assert-lv / root
core
idle
grep -Fxq 'blacklist q6prm_clocks' /etc/modprobe.d/90-marble-btpower-manual.conf
printf '%s  %s\n' \
    511457a0e5f5e0e7ad6c3d8a779fc6e084a6bcc485e4562fd3b4be07709150a9 old6.rpm \
    c81852774bafba85f4bfa1c481d74851112f1ad56a6fd202ab7c0e6902d4a815 new8.rpm \
    c5e4f57b0f2dd0312b950799f185dab615f847701b057c30f004644970e5e389 /usr/share/marble-halium/audio/modules.load \
    df17c76ca40febe088e740a0bedcfeb7ff4189a284624936ba573b94ccfc6876 /usr/share/marble-halium/audio/modules/q6prm-clocks.ko | sha256sum -c -
[ "$(rpm -qp --qf '%{NEVRA}' old6.rpm)" = "$rollback" ]
[ "$(rpm -qp --qf '%{NEVRA}' new8.rpm)" = "$new" ]
rpm -K --nosignature old6.rpm new8.rpm
"$bb" timeout -k 5 40 rpm -Uvh --test new8.rpm
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check > ab.before
grep -F 'slot=a|prio=3|active=1|tries=7|successful=1|unbootable=0|primary_crc32=pass|backup_crc32=pass' ab.before
echo 'audio8_dry_run=ready'
[ "$mode" != --check ] || exit 0
[ "$mode" = --apply ]
sha256sum "$native/q6apm-dai.ko" "$native/snd-soc-aw88261.ko" "$native/snd-soc-sc8280xp.ko" > retained
rpm -qa --qf '%{NEVRA}\n' | sort > before
grep -Fxq "$old" before
idle
wrote=1
"$bb" timeout -k 5 50 rpm -Uvh new8.rpm
[ "$(rpm -q "$pkg")" = "$new" ]
core
sha256sum -c retained
(cd "$native" && sha256sum -c SHA256SUMS)
[ "$(modinfo -F version "$native/q6prm-clocks.ko")" = r56.v9-bclk2 ]
[ "$(sha256sum "$native/q6prm-clocks.ko" | cut -d' ' -f1)" = fae148445f39893f84bba9cb7517f382fce24847ea1338e2b548d993de324209 ]
[ "$(modinfo -F version "$native/q6apm-lpass-dais.ko")" = r56.v9-tdm1 ]
[ "$(sha256sum "$native/q6apm-lpass-dais.ko" |cut -d' ' -f1)" = 5d973ad2f913ceb9ee6e1d941651846e8c515459153a2d4c653cc4aa083111dc ]
awk -v old="$old" -v new="$new" '{if ($0==old) print new; else print}' before | sort > expected
rpm -qa --qf '%{NEVRA}\n' | sort > after
cmp expected after
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check > ab.after
cmp ab.before ab.after
"$bb" timeout -k 5 35 rpm -Uvh --oldpackage --test old6.rpm
sync
commit=1
echo 'audio8_installed=ready|only_rpm_delta=7-to-8|rollback_dry_run=pass|old_provider_still_loaded=1|boot_writes=0'
