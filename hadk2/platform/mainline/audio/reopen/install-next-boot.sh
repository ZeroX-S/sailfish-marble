#!/bin/sh
# For the pinned native10 phone and the reviewed native11 files only.
# Deliberately no live module insertions, service restarts or boot writes.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$#" = 3 ]
case "$3" in --check|--apply) ;; *) exit 2;; esac
stage=$1
boot=$2
mode=$3
case "$stage" in /run/marble-top-input.????????) ;; *) exit 2;; esac
[ -d "$stage" ] && [ ! -L "$stage" ]
[ "$(findmnt -nr -o FSTYPE --target "$stage")" = tmpfs ]
cd "$stage"
bb=/usr/libexec/marble-official/busybox
native=/usr/share/marble-native-aw88263s
pkg=adaptation-marble-native-aw88263s
old=$pkg-0.1-10.aarch64
rollback=$pkg-0.1-10.aarch64
new=$pkg-0.1-11.aarch64
wrote=0
commit=0
finish() {
    rc=$?
    trap - EXIT HUP INT TERM
    if [ "$rc" != 0 ] && [ "$wrote" = 1 ] && [ "$commit" = 0 ]; then
        echo "audio11_rollback=starting|original_exit=$rc"
        if [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] &&
           "$bb" timeout -k 5 45 rpm -Uvh --oldpackage --replacepkgs old10.rpm &&
           [ "$(rpm -q "$pkg")" = "$rollback" ] && rpm -V "$pkg"; then
            echo 'audio11_rollback=restored-native10'
        else
            echo 'audio11_rollback=failed'
            rc=90
        fi
    fi
    echo "audio11_exit=$rc|commit=$commit"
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
    [ "$(od -An -tx1 -v /sys/module/q6prm_clocks/notes/.note.gnu.build-id | tr -d ' \n')" = 040000001400000003000000474e5500619431a0c9d133691c7b2e384fc67547030b07ad ]
}
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
grep -Fxq ID=sailfishos /etc/sailfish-release
tr '\000' '\n' < /proc/device-tree/compatible | grep -Fxq xiaomi,marble
[ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s4-v9 ]
[ "$(od -An -tx1 -v /sys/module/snd_soc_aw88261/notes/.note.gnu.build-id | tr -d ' \n')" = 040000001400000003000000474e55003af2f4d889dd17b1d1e05f7be771ccd078b46dac ]
[ "$(cat /sys/module/snd_q6apm/parameters/marble_tdm_endpoint)" = 2 ]
[ ! -e /sys/module/snd_soc_aw88261/parameters/marble_top_legacy ]
[ "$(cat /sys/module/snd_soc_sc8280xp/version)" = r56.media-start2 ]
[ "$(cat /sys/module/q6apm_dai/version)" = r56.7.lifecycle2 ]
[ "$(rpm -q "$pkg")" = "$old" ]
[ "$(cat /sys/module/snd_q6apm/version)" = r56.tdm-line1 ]
[ "$(sha256sum "$native/snd-q6apm.ko" | cut -d' ' -f1)" = b88bdef91c8ea2bd8df7d7a37cce7cd1484cda50e7ab95a3596468da35330b91 ]
[ "$(cat /sys/module/q6prm_clocks/parameters/marble_v9_tdm)" = Y ]
[ "$(cat /sys/module/q6apm_lpass_dais/version)" = r56.v9-tdm1 ]
[ "$(od -An -tx1 -v /sys/module/snd_q6apm/notes/.note.gnu.build-id |tr -d ' \n')" = 040000001400000003000000474e5500355063afb9f6699cdcad033ed7a504a23affbda3 ]
[ "$(sha256sum /usr/share/marble-halium/audio/modules/snd-q6apm.ko|cut -d' ' -f1)" = e7dbb6f2ad1618cb444e1cb3175b80d351e7897dec12c7f1bd59063f8c7e03f3 ]
[ -c /dev/marble_voice_gpr ]
grep -Fxq 'blacklist snd_q6apm' /etc/modprobe.d/90-marble-btpower-manual.conf
rpm -V adaptation-marble-volume-keys adaptation-marble-native-camera-hal adaptation-marble-kgsl-ready
/usr/libexec/marble-official/assert-lv / root
core
idle
grep -Fxq 'blacklist q6prm_clocks' /etc/modprobe.d/90-marble-btpower-manual.conf
printf '%s  %s\n' \
    fdac0419076b3abe39790c65a9c08ce8670cdee1b9ffbdf90d442c4dc15f17a8 old10.rpm \
    f2e1106b4cf9518deac52f1c530df3fc639d9315843ca325cda6af32e29ead44 new11.rpm \
    c5e4f57b0f2dd0312b950799f185dab615f847701b057c30f004644970e5e389 /usr/share/marble-halium/audio/modules.load \
    df17c76ca40febe088e740a0bedcfeb7ff4189a284624936ba573b94ccfc6876 /usr/share/marble-halium/audio/modules/q6prm-clocks.ko | sha256sum -c -
[ "$(rpm -qp --qf '%{NEVRA}' old10.rpm)" = "$rollback" ]
[ "$(rpm -qp --qf '%{NEVRA}' new11.rpm)" = "$new" ]
rpm -K --nosignature old10.rpm new11.rpm
"$bb" timeout -k 5 40 rpm -Uvh --test new11.rpm
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check > ab.before
grep -F 'slot=a|prio=3|active=1|tries=7|successful=1|unbootable=0|primary_crc32=pass|backup_crc32=pass' ab.before
echo 'audio11_dry_run=ready'
[ "$mode" != --check ] || exit 0
[ "$mode" = --apply ]
for file in "$native"/*.ko; do
    [ "$file" = "$native/snd-soc-aw88261.ko" ] || sha256sum "$file"
done > retained
[ "$(wc -l < retained)" -eq 5 ]
rpm -qa --qf '%{NEVRA}\n' | sort > before
grep -Fxq "$old" before
idle
wrote=1
"$bb" timeout -k 5 50 rpm -Uvh new11.rpm
[ "$(rpm -q "$pkg")" = "$new" ]
core
sha256sum -c retained
(cd "$native" && sha256sum -c SHA256SUMS)
[ "$(modinfo -F version "$native/q6prm-clocks.ko")" = r56.v9-bclk2 ]
[ "$(sha256sum "$native/q6prm-clocks.ko" | cut -d' ' -f1)" = fae148445f39893f84bba9cb7517f382fce24847ea1338e2b548d993de324209 ]
[ "$(modinfo -F version "$native/q6apm-lpass-dais.ko")" = r56.v9-tdm1 ]
[ "$(sha256sum "$native/q6apm-lpass-dais.ko" |cut -d' ' -f1)" = 5d973ad2f913ceb9ee6e1d941651846e8c515459153a2d4c653cc4aa083111dc ]
[ "$(modinfo -F version "$native/snd-q6apm.ko")" = r56.tdm-line1 ]
[ "$(sha256sum "$native/snd-q6apm.ko"|cut -d' ' -f1)" = b88bdef91c8ea2bd8df7d7a37cce7cd1484cda50e7ab95a3596468da35330b91 ]
[ "$(cat /sys/module/snd_q6apm/version)" = r56.tdm-line1 ]
[ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s4-v9 ]
[ "$(od -An -tx1 -v /sys/module/snd_soc_aw88261/notes/.note.gnu.build-id | tr -d ' \n')" = 040000001400000003000000474e55003af2f4d889dd17b1d1e05f7be771ccd078b46dac ]
[ "$(cat /sys/module/snd_q6apm/parameters/marble_tdm_endpoint)" = 2 ]
[ ! -e /sys/module/snd_soc_aw88261/parameters/marble_top_legacy ]
[ "$(modinfo -F version "$native/snd-soc-aw88261.ko")" = r56.aw88263s5-uls ]
[ "$(sha256sum "$native/snd-soc-aw88261.ko"|cut -d' ' -f1)" = c3822dfb3d9293cf3cfdd97e0ae9849650d6cb4e228fcdba7cce1b3ffba64b1e ]
modinfo -F parm "$native/snd-soc-aw88261.ko" |grep -q '^marble_top_legacy:'
awk -v old="$old" -v new="$new" '{if ($0==old) print new; else print}' before | sort > expected
rpm -qa --qf '%{NEVRA}\n' | sort > after
cmp expected after
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check > ab.after
cmp ab.before ab.after
"$bb" timeout -k 5 35 rpm -Uvh --oldpackage --test old10.rpm
sync
commit=1
echo 'audio11_installed=ready|only_rpm_delta=10-to-11|rollback_dry_run=pass|old_codec_still_loaded=1|boot_writes=0'
