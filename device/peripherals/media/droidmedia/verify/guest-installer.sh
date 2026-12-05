#!/bin/sh
# Run only in the disposable, kernel-matched HVF installer guest.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
trap 'journalctl --no-pager -u marble-droidmedia-modules.service -u marble-droidmedia-codec.socket -n 45 || :; systemctl --force poweroff' EXIT
pack=/worker9a/bundle
release=5.10.245-gki-g992742f9cdcc
module_dir=/lib/modules/$release/extra/marble-droidmedia
check_graphics() {
    sha256sum -cs /worker9a/graphics.sha256
    while IFS=' ' read -r path expected; do
        [ "$(readlink "$path")" = "$expected" ] || return 1
    done < /worker9a/graphics-links.txt
}
check_graphics
rpm -qa | sort > /worker9a/before-codecs
"$pack/install-droidmedia.sh" --test
"$pack/install-droidmedia.sh" --install
systemctl is-active marble-droidmedia-codec.socket
systemctl is-active marble-droidmedia-modules.service
rpm -q marble-droidmedia gstreamer1.0-droid
test "$(readlink /lib/firmware/vpu20_4v.mbn)" = /mnt/marble-hal/vendor/firmware/vpu20_4v.mbn
for module in msm_video videocc-waipio; do
    cmp "$pack/kmods/$module.ko" "$module_dir/$module.ko"
    name=$(printf '%s' "$module" | tr '-' '_')
    test -d "/sys/module/$name"
done
check_graphics
rpm -i --test "$pack"/evidence/mock-rpms/worker9a-mock-harbour-silisili*.rpm
rpm -i "$pack"/evidence/mock-rpms/worker9a-mock-harbour-silisili*.rpm
if "$pack/rollback-droidmedia.sh"; then
    printf 'installer_rollback_dependency_guard=failed\n'
    exit 1
fi
systemctl is-active marble-droidmedia-codec.socket
printf 'installer_rollback_dependency_guard=passed\n'
rpm -e worker9a-mock-harbour-silisili
"$pack/rollback-droidmedia.sh"
rpm -qa | sort > /worker9a/after-codecs
cmp /worker9a/before-codecs /worker9a/after-codecs
test ! -d /var/lib/marble-droidmedia-install
test ! -L /lib/firmware/vpu20_4v.mbn
test ! -e "$module_dir/msm_video.ko"
test ! -e "$module_dir/videocc-waipio.ko"
test ! -d /sys/module/msm_video
test ! -d /sys/module/videocc_waipio
check_graphics
printf 'marble_droidmedia_installer_hvf=passed\n'
