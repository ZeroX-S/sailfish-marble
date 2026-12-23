#!/bin/bash
export COPYFILE_DISABLE=1
# Run by an unprivileged builder. Only a private mount namespace reuses
# the original absolute path, with an entirely new, empty object directory.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH
base=$(pwd -P)
[[ $base =~ ^/var/tmp/marble-kabi\.[a-zA-Z0-9]+$ && $(id -u) != 0 ]]
old=$base/power-abi
seed=/var/lib/marble-hadk/halium-api32/mainline-validation/exact-source/linux-7.2.8
[ "$(df -Pk "$base"|awk 'END{print $4}')" -gt 21000000 ]
sha256sum -c - <<'SUM'
9a1120e01aecb3f50c7f823f3bf2cfcd102170b4859d4890f0237d78d99a468b  power-abi/rebuild.sh
ed26da2838e7cbacb8fc37a3fe5da31bf1a351940308f714fd42148eb437cece  power-abi/obj/.config
5e35283aabfcc4a02017f35c671aa1c359e53fbc7834ca2dabdc01fd0b522b09  board/overlay.sha256
0fe0b894cc85e0e110498c66979b01dd7d634114e7705a6c58f2623e02598484  board/external.sha256
4849354b385bc4675f1ff9b7a267f28cfa6b956edc300ce97628b239de4c9822  power-abi/mce-suspend.fragment
2e387d8380278295eeeedb19b46dc3edf63d3c0a2c69bdab6cbabcb47497bba7  rebuild/restore.sh
de22056cc687bdcd46b7e6b4cdb98db61e697fc1e6481813fb46c345023286f4  rebuild/patch-order.sha256
030bf236e7ea9f9f6682294d915072da4a5751c9955bdc98918836901c7a2558  rebuild/check-kernel-module-crcs.py
3ec247e9802e966bddb2a74c760ee644cb5cc8d890a099f0fb6d8f1c0a5d3e2b  new-abi/.config
107198ef6f46624491e3407cbad47719f4fca9ba6ca6f48f66da2f415b33edb5  ref/mer_verify_kernel_config
6f7435ab722f39e6780def0f0ca26f61510a196243042f41d444374e446a35f1  power/power.diff
04957995ef776b5ca9bcd0b22b6cbc834be28635221ee27bffa145c8e57eb82b  power-abi/release-tree/SHA256SUMS
SUM
[ -z "$(find "$seed" \( -name '*.o' -o -name '*.ko' -o -name .config -o -name Module.symvers \) -print -quit)" ]
(cd "$old/release-tree";sha256sum --quiet -c SHA256SUMS)
cmp rebuild/patch-order.sha256 patch-order.sha256
sha256sum -c --quiet patch-order.sha256
dest=$(mktemp -d /var/tmp/marble-clean.XXXXXXXX)
echo "scratch=$dest"
mkdir -p "$dest"/{board/overlay,board/external,power-abi}
tar --exclude='._*' --exclude='.DS_Store' -cf - rebuild/{restore.sh,validate-tree.py,patch-order.sha256,check-kernel-module-crcs.py} board/{overlay,external}.sha256 current-boundaries.log module-summary.json new-abi/.config power-abi/{mce-suspend.fragment,rebuild.sh} power/power.diff ref/mer_verify_kernel_config |tar -C "$dest" -xf -
cut -c67- patch-order.sha256 |tar -cf - -T - |tar -C "$dest" -xf -
for subset in overlay external;do
 (cd board/"$subset";cut -c67- "../$subset.sha256"|tar -cf - -T -) |tar -C "$dest/board/$subset" -xf -
 (cd "$dest/board/$subset";sha256sum --quiet -c "../$subset.sha256")
done
[ -z "$(find "$dest" \( -name '*.o' -o -name '*.ko' -o -name Module.symvers \) -print -quit)" ]
cd "$dest"
bash rebuild/restore.sh > restore.log 2>&1
cmp patch-order.sha256 rebuild/patch-order.sha256
[ "$(tail -1 restore.log)" = 'patches_applied=40' ]
cp -a board/overlay/. linux/
(cd linux;sha256sum -c --quiet ../board/overlay.sha256)
# Reuse only the verified recipe. Omit all hadk1 output reads and copies.
python3 - <<'PY'
from pathlib import Path
p=Path('power-abi/rebuild.sh')
s=p.read_text()
start=s.index('[ "$(cat obj/include/config/kernel.release)"')
stop=s.index('trap ',start)
s=s[:start]+s[stop:]
s=s.replace('cp -a --reflink=auto obj "$out/obj"','''test ! -e obj && test ! -e release-tree
mkdir "$out/obj"
test -z "$(ls -A "$out/obj")"
echo 'scratch_build=started|object_inputs=0|prior_modules=0' ''')
s=s.replace('(cd ../release-tree;sha256sum -c --quiet SHA256SUMS)','')
assert 'cp -a --reflink=auto obj' not in s and 'scratch_build=' in s
Path('power-abi/fresh.sh').write_text(s)
PY
echo "kernel_seed=clean|patches=40|board_overlay=30|external_sources=302"
diff -u power-abi/rebuild.sh power-abi/fresh.sh > clean.diff || [ "$?" = 1 ]
sha256sum power-abi/fresh.sh
# Remove the old working directory from this process's view. No changes
# to mounts in the parent namespace. Only the builder compiles the sources.
cd /
sudo -n unshare --mount --propagation private -- /bin/bash -eu -c '
 [[ $1 =~ ^/var/tmp/marble-clean\.[a-zA-Z0-9]+$ && $2 =~ ^/var/tmp/marble-kabi\.[a-zA-Z0-9]+$ ]]
 mount --bind "$1" "$2"
 cd "$2"
 test ! -e obj && test ! -e power-abi/obj && test -f power-abi/fresh.sh
 exec setpriv --reuid="$3" --regid="$4" --clear-groups --no-new-privs env -i HOME="$5" PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C /bin/bash power-abi/fresh.sh
' bash "$dest" "$base" "$(id -u)" "$(id -g)" "$HOME" > "$dest/power-abi/build.log" 2>&1
cd "$dest/power-abi"
grep -Fx 'power_build_result=0' build.log
cmp "$old/obj/.config" obj/.config
(cd "$old/release-tree";sha256sum -c --quiet SHA256SUMS)
cmp "$old/release-tree/SHA256SUMS" release-tree/SHA256SUMS || exit 7
echo "complete_tree_identical=1"
