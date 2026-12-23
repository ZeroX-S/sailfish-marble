#!/bin/sh
# Exercise only the filesystem contract. The runtime check must refuse this
# kernel. No fake version string, device node or real block device is supplied.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
. /run/storage
act(){
    want=$1
    label=$2
    shift 2
    got=0
    "$@" ||got=$?
    echo "layout=$label|rc=$got"
    [ "$got" = "$want" ] ||exit 52
}
[ "$(uname -r)" = 7.2.8 ] && [ ! -e /dev/sda33 ] && [ ! -e /dev/input ] && [ ! -e /dev/snd ]
[ ! -e /run/dbus ] && [ ! -e /run/systemd ] && [ ! -e /dev/block ]
act 0 root marble_trial_layout / root
act 0 home marble_trial_layout /home home
act 41 old-kernel marble_trial_system
act 41 entrypoint /usr/libexec/marble-official/assert-lv / root
act 32 wrong-volume marble_trial_layout /home root
act 32 traversal marble_trial_layout /../ root
act 31 no-input marble_trial_layout
old=/run/marble-trial/selected
mv "$old" /run/hold
act 38 missing-marker marble_trial_layout / root
ln -s /run/hold "$old"
act 38 indirect-marker marble_trial_layout /home home
rm "$old"
echo unexpected > "$old"
act 40 stale-marker marble_trial_layout / root
rm "$old"
mv /run/hold "$old"
touch /run/marble-protection-failed
act 37 unprotected marble_trial_layout / root
rm /run/marble-protection-failed
p=/etc/systemd/system/marble-ab-mark-successful.service.d/99-offline-trial.conf
mv "$p" "$p.old"
act 38 confirmation-enabled marble_trial_layout / root
mv "$p.old" "$p"
echo 'bad fstab' >> /etc/fstab
act 40 altered-fstab marble_trial_layout /home home
sed -i '$d' /etc/fstab
act 0 restored marble_trial_layout / root
grep -q '^    ext4|overlay)' /usr/libexec/marble-official/marble-halium-hwc2/start-sailfish-ui.sh
(cd /usr/libexec/marble-policy-launch;sha256sum -c launcher.sha256 >/dev/null)
(cd /usr/share/marble-init-policy;sha256sum -c SHA256SUMS >/dev/null)
echo 'storage_checks=complete|graphics_started=0|system_authorized=0'
