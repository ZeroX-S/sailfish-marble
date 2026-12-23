#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
prev=$here/../v9-shmem
old=$(realpath -e "$1")
build=$(realpath -e "$2")
order=$(realpath -e "$3")
out=$(realpath -m "$4")
[ ! -e "$out" ]
printf '%s  %s\n' \
 fdac0419076b3abe39790c65a9c08ce8670cdee1b9ffbdf90d442c4dc15f17a8 "$old" \
 c5e4f57b0f2dd0312b950799f185dab615f847701b057c30f004644970e5e389 "$order" \
 87a14192d1b945c3acc354523702baf74ba038a41e1bfad653e0c5adedd050bf "$prev/test-loader.py" |sha256sum -c -
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
payload=$tmp/payload
native=$payload/usr/share/marble-native-aw88263s
loader=$payload/usr/libexec/marble-native-aw88263s/prepare-audio.sh
mkdir "$payload"
(cd "$payload" && rpm2cpio "$old" | cpio -idm --quiet --no-absolute-filenames)
(cd "$native"; sha256sum -c --strict SHA256SUMS)
printf '%s  %s\n' 35ffb13952d57d542619517246dd868ab5fb957e7b75d7fd68358b428860573c "$loader" | sha256sum -c -
codec=$build/codec-new/snd-soc-aw88261.ko
cmp "$build/codec/snd-soc-aw88261.ko" "$native/snd-soc-aw88261.ko"
[ "$(modinfo -F name "$codec")" = snd_soc_aw88261 ]
[ "$(modinfo -F version "$codec")" = r56.aw88263s5-uls ]
[ "$(modinfo -F vermagic "$codec" | xargs)" = '7.2.8 SMP preempt mod_unload aarch64' ]
[ "$(modinfo -F depends "$codec")" = "$(modinfo -F depends "$native/snd-soc-aw88261.ko")" ]
modinfo -F parm "$codec" | grep -q '^marble_top_legacy:'
[ "$(grep -oF 'r56.aw88263s4-v9' "$loader" | wc -l)" = 1 ]
sed -i 's/r56\.aw88263s4-v9/r56.aw88263s5-uls/g' "$loader"
sh -n "$loader"
install -m644 "$codec" "$native/"
(cd "$native"; sha256sum *.ko > SHA256SUMS; chmod 0664 SHA256SUMS)
CC=gcc python3 "$here/test-media.py" "$build/test-retry-irq/candidate-literal-retry-irq.c" "$build/codec" "$build/codec-new" > "$tmp/media.json"
sed 's/r56\.pcm-size1/r56.tdm-line1/g' "$prev/test-loader.py" > "$tmp/test-loader.py"
python3 "$tmp/test-loader.py" "$loader" "$order"
rpmbuild -bb --target aarch64 --define "_topdir $tmp/rpmbuild" --define "_sourcedir $tmp" "$here/audio.spec"
pkg=$tmp/rpmbuild/RPMS/aarch64/adaptation-marble-native-aw88263s-0.1-11.aarch64.rpm
rpm -K --nosignature "$pkg"
python3 "$here/review-rpm.py" "$old" "$pkg" "$payload" > "$tmp/review.json"
mkdir "$out"
install -m644 "$pkg" "$tmp/media.json" "$tmp/review.json" "$loader" "$native/SHA256SUMS" "$out/"
sha256sum "$pkg" "$native/snd-soc-aw88261.ko"
