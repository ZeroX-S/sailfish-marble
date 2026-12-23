#!/bin/sh
# Run once in a private tmpfs directory containing the four pinned artifacts.
# This installs for the next boot; it never reloads a live audio module.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C

stage=$1
expected_boot=$2
bb=/usr/libexec/marble-official/busybox
old_package=adaptation-marble-native-aw88263s-0.1-5.aarch64
new_package=adaptation-marble-native-aw88263s-0.1-6.aarch64
old_boot_sha=9d3b01385e0f9af6de92551d0678f7b8ade8f8a41e64366257eced468570703b
new_boot_sha=93c11e06b0cfc355f733f3c58699d0b99add64d04faeb586ffb1d3ae0eabb1f7
part_uuid=6fa8317d-3944-4487-9ecb-9840563bc2b8
boot_bytes=34607104
boot_write_started=0
package_write_started=0
committed=0

identity()
{
    [ "$(id -u):$(uname -r)" = 0:7.2.8 ]
    grep -Fxq ID=sailfishos /etc/sailfish-release
    grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
    [ "$(cat /proc/sys/kernel/random/boot_id)" = "$expected_boot" ]
    /usr/libexec/marble-official/assert-lv / root
    target=$(readlink -f "/dev/disk/by-partuuid/$part_uuid")
    [ "$target" = "$(readlink -f /dev/disk/by-partlabel/boot_a)" ]
    [ -b "$target" ]
    grep -Fxq PARTNAME=boot_a "/sys/class/block/${target##*/}/uevent"
    grep -Fxq "PARTUUID=$part_uuid" "/sys/class/block/${target##*/}/uevent"
    [ "$(blockdev --getsize64 "$target")" = 201326592 ]
}

boot_digest()
{
    head -c "$boot_bytes" "$target" | sha256sum | cut -d' ' -f1
}

finish()
{
    result=$?
    trap - EXIT HUP INT TERM
    if [ "$result" != 0 ] && [ "$committed" = 0 ] && [ "$boot_write_started" = 1 ]; then
        printf 'paired_audio_rollback=starting|original_exit=%s\n' "$result"
        # Never restore the old DT while an unverified new package remains.
        if identity && {
            if [ "$package_write_started" = 1 ]; then
                "$bb" timeout -k 5 45 rpm -Uvh --oldpackage --replacepkgs "$stage/old5.rpm"
            fi
        } && [ "$(rpm -q adaptation-marble-native-aw88263s)" = "$old_package" ] &&
            rpm -V adaptation-marble-native-aw88263s &&
            "$bb" timeout -k 5 20 "$bb" dd if="$stage/old-boot.img" of="$target" bs=4096 conv=fsync &&
            [ "$(boot_digest)" = "$old_boot_sha" ]; then
            printf 'paired_audio_rollback=ready|package=5|boot_prefix=accepted-baseline\n'
        else
            printf 'paired_audio_rollback=failed|automatic_reboot=forbidden\n'
            result=90
        fi
    fi
    printf '%s\n' "$result" > "$stage/exit"
    printf 'paired_audio_transaction_exit=%s|committed=%s\n' "$result" "$committed"
    exit "$result"
}
trap finish EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

[ "$#" = 2 ]
case "$stage" in /run/marble-v9-alignment.*) ;; *) exit 2 ;; esac
[ -d "$stage" ] && [ ! -L "$stage" ]
[ "$(findmnt -nr -o FSTYPE --target "$stage")" = tmpfs ]
cd "$stage"
identity
printf '%s  %s\n' \
    "$old_boot_sha" old-boot.img \
    "$new_boot_sha" new-boot.img \
    b80fc827d8292e2744e8ba88a245eb5ced55a9313c0e0c9c09b7f00f454df7dd old5.rpm \
    511457a0e5f5e0e7ad6c3d8a779fc6e084a6bcc485e4562fd3b4be07709150a9 new6.rpm |
    sha256sum -c -
[ "$(wc -c < old-boot.img)" -eq "$boot_bytes" ]
[ "$(wc -c < new-boot.img)" -eq "$boot_bytes" ]
[ "$(rpm -qp --qf '%{NEVRA}' old5.rpm)" = "$old_package" ]
[ "$(rpm -qp --qf '%{NEVRA}' new6.rpm)" = "$new_package" ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = "$old_package" ]
[ "$(rpm -q adaptation-marble-boot-feedback)" = adaptation-marble-boot-feedback-0.1-3.aarch64 ]
[ "$(rpm -q adaptation-marble-startup-readiness)" = adaptation-marble-startup-readiness-0.1-2.aarch64 ]
[ "$(cat /sys/fs/ext4/dm-0/errors_count)" = 0 ]
[ "$(boot_digest)" = "$old_boot_sha" ]
[ -S /run/display/wayland-0 ]
pidof lipstick >/dev/null
for entry in snd_soc_sc8280xp:r56.media-start2 snd_soc_aw88261:r56.aw88263s3 q6apm_dai:r56.7.lifecycle2; do
    [ "$(cat "/sys/module/${entry%:*}/version")" = "${entry#*:}" ]
done
for unit in marble-halium-audio-prepare.service droid-hal-init.service marble-halium-hwc2-session.service \
    marble-halium-camera.service marble-official-ims.service mce.service dsme.service sshd.socket; do
    systemctl is-active --quiet "$unit"
done
[ "$(systemctl --failed --no-legend --no-pager | wc -l)" -eq 0 ]
owner() { runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 "$@"; }
for object in /ril_0 /ril_1; do
    [ "$(busctl --timeout=3 call org.ofono "$object" org.ofono.VoiceCallManager GetCalls)" = 'a(oa{sv}) 0' ]
done
[ -z "$(owner pactl list short source-outputs)" ]
[ -z "$(owner pactl list short sink-inputs)" ]
for pcm in /proc/asound/card0/pcm*/sub*/status; do
    [ "$(cat "$pcm")" = closed ]
done
rpm -V adaptation-marble-native-aw88263s adaptation-marble-halium-audio adaptation-marble-halium-voicecall \
    adaptation-marble-halium-official-std adaptation-marble-startup-readiness adaptation-marble-boot-feedback \
    adaptation-marble-pinyin-compat adaptation-marble-http1-compat adaptation-marble-hardware-capabilities
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check > ab.before
grep -F 'slot=a|prio=3|active=1|tries=7|successful=1|unbootable=0|primary_crc32=pass|backup_crc32=pass' ab.before
rpm -qa --qf '%{NEVRA}\n' | sort > packages.before
sha256sum /usr/share/marble-native-aw88263s/q6apm-dai.ko \
    /usr/share/marble-native-aw88263s/snd-soc-sc8280xp.ko > unchanged.before
rpm -K --nosignature new6.rpm
"$bb" timeout -k 5 30 rpm -Uvh --test new6.rpm
identity
[ "$(boot_digest)" = "$old_boot_sha" ]
printf 'paired_audio_install=starting|order=boot-then-package|live_module_reload=0|new_backups=0|sounds=0\n'

# Set the rollback flag before the first write, including a partial dd failure.
boot_write_started=1
"$bb" timeout -k 5 20 "$bb" dd if=new-boot.img of="$target" bs=4096 conv=fsync
[ "$(boot_digest)" = "$new_boot_sha" ]
printf 'paired_audio_boot_write=verified|partition=boot_a|prefix_bytes=%s|GPT_writes=0\n' "$boot_bytes"
package_write_started=1
"$bb" timeout -k 5 45 rpm -Uvh new6.rpm
[ "$(rpm -q adaptation-marble-native-aw88263s)" = "$new_package" ]
rpm -V adaptation-marble-native-aw88263s adaptation-marble-halium-audio adaptation-marble-halium-voicecall \
    adaptation-marble-halium-official-std adaptation-marble-startup-readiness adaptation-marble-boot-feedback \
    adaptation-marble-pinyin-compat adaptation-marble-http1-compat adaptation-marble-hardware-capabilities
sha256sum -c unchanged.before
(cd /usr/share/marble-native-aw88263s; sha256sum -c SHA256SUMS)
[ "$(sha256sum /usr/share/marble-native-aw88263s/snd-soc-aw88261.ko | cut -d' ' -f1)" = \
    297b96b5b8bca3e734c7ffba0fd6d44186fadb5a57e77df9dc80835ec4c6ddca ]
[ "$(modinfo -F version /usr/share/marble-native-aw88263s/snd-soc-aw88261.ko)" = r56.aw88263s4-v9 ]
for entry in snd_soc_sc8280xp:r56.media-start2 snd_soc_aw88261:r56.aw88263s3 q6apm_dai:r56.7.lifecycle2; do
    [ "$(cat "/sys/module/${entry%:*}/version")" = "${entry#*:}" ]
done
sed "s/^$old_package\$/$new_package/" packages.before | sort > packages.expected
rpm -qa --qf '%{NEVRA}\n' | sort > packages.after
cmp packages.expected packages.after
/usr/libexec/marble-official/ab/marble-ab-mark-successful --check > ab.after
cmp ab.before ab.after
identity
[ "$(boot_digest)" = "$new_boot_sha" ]
[ "$(cat /sys/fs/ext4/dm-0/errors_count)" = 0 ]
sync
committed=1
printf 'paired_audio_install=ready|installed=6|loaded=3|next_boot=4-v9|only_package_delta=5-to-6|boot_prefix=verified|sounds=0\n'
