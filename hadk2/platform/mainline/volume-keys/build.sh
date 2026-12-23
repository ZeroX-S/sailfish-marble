#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export LC_ALL=C
here=$(cd -- "$(dirname -- "$0")" && pwd)
stock=$(realpath -e "$1")
out=$(realpath -m "$2")
test ! -e "$out"
printf '%s  %s\n' 96a84be0bfa703879f35e5dc82e9c8beba9fae9e698fc17f6e012dc47d9b0f9c "$stock" |sha256sum -c -
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
prefix=/usr/share/marble-volume-keys
root=$tmp/payload
dir=$root$prefix
mkdir -p "$dir/parameters/algs/mainvolume" "$dir/parameters/modes/ihf"
install -Dm644 "$here/91-marble-volume-keys.rules" "$root/lib/udev/rules.d/91-marble-volume-keys.rules"
mkdir -p "$root/etc/systemd/user/lipstick.service.d"
install -m644 "$here/lipstick-evdevkeyboard.spec" "$dir/lipstick-evdevkeyboard.spec"
install -Dm644 "$here/zz-marble-media-volume.conf" "$root/etc/systemd/user/pulseaudio.service.d/zz-marble-media-volume.conf"
mkdir -p "$root/usr/libexec/marble-volume-keys"
bash "$here/build-role.sh" "$root/usr/libexec/marble-volume-keys/module-marble-media-role.so"
python3 "$here/keymap.py" "$dir/volume.qmap"
install -m644 "$here/pulse/"*.table "$here/pulse/mainvolume-listening-time-notifier.conf" "$dir/"
install -m644 "$here/pulse/ihf" "$dir/parameters/algs/mainvolume/ihf"
ln -s ../../algs/mainvolume/ihf "$dir/parameters/modes/ihf/mainvolume"
python3 - "$dir" "$stock" "$here" "$prefix" <<'PY'
import sys
from pathlib import Path
dst,stock,here=map(Path,sys.argv[1:4])
base=sys.argv[4]
s=stock.read_text()
assert s.count('load-module module-stream-restore\n')==1
policy=(here/'pulse/policy.pa').read_text().replace('@BASE@',base)
s=s.replace('load-module module-stream-restore\n',policy)
# Mainvolume must precede the Nemo restore module, so skip its duplicate drop-in.
# Only these three .pa snippets are present in the qualified system image.
s=s.replace('.include /etc/pulse/default.pa.d\n',
            '.include /etc/pulse/default.pa.d/90-marble-dbus-protocol.pa\n'
            '.include /etc/pulse/default.pa.d/96-marble-voicecall.pa\n')
assert 'module-stream-restore\n' not in s and s.count('module-meego-mainvolume ')==1
assert s.index('module-meego-parameters') < s.index('module-meego-mainvolume') < s.index('module-match') < s.index('module-stream-restore-nemo')
assert s.count('.include /etc/pulse/default.pa.d/')==2
assert s.count('module-suspend-on-idle')==1
(dst/'default.pa').write_text(s)
PY
find "$root" -type d -exec chmod 755 {} +
chmod 644 "$dir/volume.qmap" "$dir/default.pa"
rpmbuild -bb --target aarch64 --define "_topdir $tmp/rpmbuild" --define "_sourcedir $tmp" "$here/volume-keys.spec"
rpm=$tmp/rpmbuild/RPMS/aarch64/adaptation-marble-volume-keys-0.1-5.aarch64.rpm
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NEVRA}\n' "$rpm"
rpm -qp --requires "$rpm"
rpm -qp --dump "$rpm"
mkdir -p "$out"
install -m644 "$rpm" "$out/"
cp -a "$root" "$out/"
sha256sum "$rpm"
