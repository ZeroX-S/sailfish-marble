#!/bin/bash
# An empty SFOS image. Device and system buses stay outside both roots.
set -euo pipefail
export LC_ALL=C
umask 077
[[ "$PWD" =~ ^/var/tmp/marble-kabi[.][a-zA-Z0-9]+/standalone$ && $(pwd -P) = "$PWD" ]]
label=${1:?new root name}
[[ "$label" =~ ^root[0-9]+$ ]]
if [ "$(id -u)" != 0 ];then
 [ ! -e "$label" ] && [ ! -L "$label" ] && [ ! -e "$label-report" ] || exit 2
 sha256sum --strict -c - <<'HASH'
a8c487058e64ac9c32c9602ffbe3a3539f95893070d9d4aecdce750e252e5389  board.lst
127e43da04a8d30ded41d881d54c28987b37972e3bdba43783f68759d66b0254  core.lst
5d36d109cb5c65f02a885b0ff375f1bd115500c591dc87947b21b537f28ae328  extras.lst
f4425e1b53d0865ca33e8562900d4f9df379f4e9dae067955eb91884135d4f3f  SHA256SUMS
c37d92b73d1b15f91fb468f4795467ae67cc83b7ec5578e6f3873f19320dc511  expected.tsv
450f2982195c7c6b0cfd379cf536d1c68f9c977985a4938e0c3bae400a16b46f  ../integration/revision3/radio.sh
62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  ../integration/revision3/private/vpu20_4v.mbn
HASH
 sha256sum --quiet -c SHA256SUMS
 (cd data;ls -1 *.rpm |sort) |cmp - <(cat core.lst board.lst extras.lst|sort)
 exec sudo -n timeout -k 8 600 unshare --mount --pid --uts --kill-child --ipc --net --fork /bin/bash "$0" "$label"
fi
[ "$$" -eq 1 ] && [ -n "$SUDO_UID" ] ||exit 3
mount --make-rprivate /
hostname marble-build
base=$PWD
temp=$(mktemp -d "$base/tooling.XXXXXXXX")
r=$base/$label
mkdir -m700 "$r" "$base/$label-report"
out=$base/$label-report
tool=$temp/os
mkdir "$tool" "$temp/upper" "$temp/work"
[ -d bootstrap3 ] && [ ! -L bootstrap3 ] && [ -z "$(find "$r" -mindepth 1 -maxdepth 1)" ] ||exit 4
mount -t overlay overlay -o "lowerdir=$base/bootstrap3,upperdir=$temp/upper,workdir=$temp/work" "$tool"
bind(){
  mkdir -p "$2"
  [ "$(realpath "$2")" = "$2" ]
  mount --bind "$1" "$2"
}
devices(){
 local at=$1
 mkdir -p "$at"/{proc,dev,run,sys}
 for dir in proc dev run sys;do [ "$(realpath "$at/$dir")" = "$at/$dir" ];done
 mount -t proc -o nosuid,nodev,noexec,ro proc "$at/proc"
 mount -t tmpfs -o nosuid,noexec tmpfs "$at/dev"
 mount -t tmpfs -o nosuid,nodev tmpfs "$at/run"
 mount -t tmpfs -o nosuid,nodev,noexec,ro tmpfs "$at/sys"
 for n in null random urandom zero;do touch "$at/dev/$n";mount --bind "/dev/$n" "$at/dev/$n";done
}
bind "$r" "$tool/target"
bind "$base/data" "$tool/packages"
mount -o remount,bind,ro,nosuid,nodev,noexec "$tool/packages"
devices "$tool"
devices "$tool/target"
[ ! -e "$tool/target/dev/sda" ] && [ ! -e "$tool/target/run/systemd" ] && [ ! -e "$tool/target/var/lib/rpm" ] || exit 5
mapfile -t files <core.lst
core=("${files[@]/#//packages/}")
mapfile -t files <extras.lst
extras=("${files[@]/#//packages/}")
mapfile -t files <board.lst
board=("${files[@]/#//packages/}")
echo "empty_root=yes|core=${#core[@]}|extras=${#extras[@]}|adaptation=${#board[@]}"
export SYSTEMD_OFFLINE=1
offline(){
 env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C HOME=/root SYSTEMD_OFFLINE=1 MIC_RUN=1 /usr/sbin/chroot "$@"
}
rpmdb(){
 offline "$tool" /usr/bin/rpm --root /target --dbpath /var/lib/rpm "$@"
}
run(){
 offline "$tool/target" "$@"
}
qf='%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n'
manifest(){
 rpmdb -qa --qf "$qf" |sort >"$out/$1.tsv"
 echo "$1=$(wc -l <"$out/$1.tsv")"
}
umask 022
rpmdb --version
rpmdb --initdb
manifest start
[ ! -s "$out/start.tsv" ]
rpmdb -U --test "${core[@]}" "${extras[@]}" "${board[@]}" >"$out/preflight.log" 2>&1 || { tail -25 "$out/preflight.log";exit 6; }
echo 'all_packages=dependency-test-pass'
install_set(){
 local stage=$1;shift
 rpmdb -U --test "$@" >"$out/$stage-test.log" 2>&1 || { tail -24 "$out/$stage-test.log";exit 7; }
 rpmdb -U "$@" > "$out/$stage-transaction.log" 2>&1||{ tail -24 "$out/$stage-transaction.log";exit 8; }
 manifest "$stage"
}
# A short dependency-closed stage makes xargs available before sysusers.
# Install the real oneshot provider before the first UI scriptlet.
declare -a early=() manager=() remaining=()
declare -A names=()
while read -r package hash;do names["$hash"]=$package;done < <(paste <(cut -f1 expected.tsv) <(cut -c72- SHA256SUMS))
for file in "${core[@]}";do
 n=${names[${file##*/}]}
 case "$n" in
  busybox|busybox-symlinks-bash|busybox-symlinks-coreutils|busybox-symlinks-findutils|busybox-symlinks-grep|busybox-symlinks-sed|filesystem|glibc|glibc-common|libselinux|libsepol|libxcrypt|pcre2|setup|shadow-utils|tzdata)
   early+=("$file");;
  audit-libs|busybox-symlinks-diffutils|busybox-symlinks-psmisc|busybox-symlinks-which|bzip2-libs|ca-certificates|cryptsetup-libs|curl|db4|device-mapper|device-mapper-event|device-mapper-event-libs|device-mapper-libs|json-c|kmod-libs|libacl|libaio|libarchive|libblkid|libcap|libcurl|libfdisk|libffi|libgcc|libgcrypt|libgpg-error|liblua|libmount|libnghttp2|libpsl|libsmartcols|libtasn1|libutempter|libuuid|libxml2|libzstd|lvm2|lvm2-libs|ncurses-base|ncurses-libs|oneshot|openssl-libs|p11-kit|p11-kit-nss-ckbi|p11-kit-trust|pam|popt|rpm|sailfish-setup|sailfish-version|sailfish-version-variant|systemd|systemd-config-sailfish|systemd-libs|systemd-user-session-targets|util-linux|xz-libs|zlib)
   manager+=("$file");;
  *)remaining+=("$file");;
 esac
done
[ "${#early[@]}:${#manager[@]}:${#remaining[@]}" = 16:58:646 ]
install_set early "${early[@]}"
[ ! -e "$r/etc/machine-id" ] && [ ! -L "$r/etc/machine-id" ] || exit 10
touch "$r/etc/machine-id"
# This generated machine ID never goes into an image.
cat /proc/sys/kernel/random/uuid |tr -d '-' > "$tool/target/run/assembly-id"
mount --bind "$tool/target/run/assembly-id" "$tool/target/etc/machine-id"
install_set manager "${manager[@]}"
run /bin/sh -c 'command -v xargs;command -v add-oneshot; test -x /usr/bin/xargs && test -x /usr/bin/add-oneshot'
run /bin/grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
run /bin/sh -s < ../integration/revision3/radio.sh
install_set core "${remaining[@]}"
run /bin/sh -c 'test "$(stat -c %u:%g /var/lib/ofono)" = 1001:1001'
run /bin/sh -eu -s <<'ACCOUNTS'
if ! getent group nfc >/dev/null;then groupadd -r -g 976 nfc;fi
if ! getent passwd nfc >/dev/null;then useradd -r -g nfc -u 990 -d /var/lib/nfcd -s /sbin/nologin -M nfc;fi
[ "$(id -u nfc):$(id -g nfc)" = 990:976 ]
if ! getent group marble-wifi >/dev/null;then groupadd -g 1010 marble-wifi;fi
if ! getent passwd marble-wifi >/dev/null;then useradd -r -u 1010 -g 1010 -d /nonexistent -s /sbin/nologin -M marble-wifi;fi
[ "$(id -u marble-wifi):$(id -g marble-wifi)" = 1010:1010 ]
for k in /etc/pki/rpm-gpg/gpg-pubkey-2f7da79c-5f7b0fd1.asc /etc/pki/rpm-gpg/gpg-pubkey-76db038c-5f914913.asc;do
 rpm -qf "$k" |grep -Fxq 'ssu-vendor-data-jolla-1.1.6-1.18.1.jolla.noarch'
 rpm --import "$k"
done
ACCOUNTS
# Mirror the fingerprint service's NSS view only for file ownership on the
# two upstream packages. Do not add an Android user to the global user DB.
for file in passwd group;do
 p="$tool/target/etc/$file"
 [ -f "$p" ] && [ ! -L "$p" ]
 awk -F: '$1=="system" || $3==1000 {exit 1}' "$p"
 cp "$p" "$tool/target/run/$file"
 case "$file" in
  passwd) echo 'system:x:1000:1000:Fingerprint HAL:/:/sbin/nologin';;
  group) echo 'system:x:1000:';;
 esac >>"$tool/target/run/$file"
 mount --bind "$tool/target/run/$file" "$p"
 mount -o remount,bind,ro "$p"
done
install_set extras "${extras[@]}"
run /bin/sh -eu -c '
 [ "$(id -u system):$(id -g system)" = 1000:1000 ]
 [ "$(stat -c %u:%g:%a /var/lib/sailfish-fpd)" = 0:1000:770 ]
 [ "$(stat -c %u:%g:%a /var/lib/sailfish-fpd/templates)" = 1000:1000:700 ]
 [ -z "$(ls -A /var/lib/sailfish-fpd/templates)" ]
'
for file in passwd group;do umount "$tool/target/etc/$file";done
if run /usr/bin/getent passwd system >/dev/null;then exit 12;fi
echo 'fingerprint=private-account|directories=2|global_identity=absent'
v=$r/var/lib/marble-halium/partitions/vendor/firmware
[ "$(realpath -m "$v")" = "$v" ]
install -Dm644 ../integration/revision3/private/vpu20_4v.mbn "$v/vpu20_4v.mbn"
install_set installed "${board[@]}"
grep -v '^gpg-pubkey[[:space:]]' "$out/installed.tsv" |cmp - expected.tsv
[ "$(wc -l <"$out/installed.tsv")" -eq 796 ]
sha256sum "$out/installed.tsv"
run /usr/bin/rpm -Va --noscripts >"$out/all.verify" 2>&1 || echo verify_deltas=yes
umount "$tool/target/etc/machine-id"
[ ! -s "$r/etc/machine-id" ]
echo 'assembled=pass|seed=0|packages=794|public_keys=2'
chown -R "$SUDO_UID:$SUDO_GID" "$out"
