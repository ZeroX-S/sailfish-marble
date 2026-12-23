#!/bin/bash
export COPYFILE_DISABLE=1
# Recreate the original three stages without any pre-existing objects.
# Run from the pinned offline workspace, never the rootfs or a handset.
set -euo pipefail
export PATH=/usr/lib/llvm-19/bin:$PATH LC_ALL=C
root=$(pwd -P)
[[ "$root" =~ ^/var/tmp/marble-kabi[.][A-Za-z0-9]+$ && $(id -u) != 0 ]]
[ "$(df -Pk . |awk 'END{print $4}')" -gt 23000000 ]
sha256sum --strict -c - <<'LIST'
035ada8c150995f2562508dfd3cce4fc8bdcc530aca77105639a7677dc4b7538  power-abi/serial-stages.py
074fe5902f0126f6293e02008d95d1ed9ec0793f999a4e397b2fcefaf2f2e54d  rebuild/build.sh
6e3edb46776eaa716545682faadd443317b8b05d6d9db84a71cfc4c21ba99088  rebuild/assemble.sh
eb448bd46f62bfda08fb84081cef9ed1c8eaffa98c150b04e08ed28c5221f495  rebuild/objects.sh
8a7fb03cc59cba62b8e95470a93c3e0bfeebe2d6d27e04538eefab13ce87ac21  rebuild/prepare.sh
5557aff0c2d2bacc757a192066783c23d1aa11e1701c59020bfa1c272f414955  power-abi/package.sh
9a1120e01aecb3f50c7f823f3bf2cfcd102170b4859d4890f0237d78d99a468b  power-abi/rebuild.sh
5e35283aabfcc4a02017f35c671aa1c359e53fbc7834ca2dabdc01fd0b522b09  board/overlay.sha256
0fe0b894cc85e0e110498c66979b01dd7d634114e7705a6c58f2623e02598484  board/external.sha256
4849354b385bc4675f1ff9b7a267f28cfa6b956edc300ce97628b239de4c9822  power-abi/mce-suspend.fragment
2e387d8380278295eeeedb19b46dc3edf63d3c0a2c69bdab6cbabcb47497bba7  rebuild/restore.sh
de22056cc687bdcd46b7e6b4cdb98db61e697fc1e6481813fb46c345023286f4  rebuild/patch-order.sha256
030bf236e7ea9f9f6682294d915072da4a5751c9955bdc98918836901c7a2558  rebuild/check-kernel-module-crcs.py
3ec247e9802e966bddb2a74c760ee644cb5cc8d890a099f0fb6d8f1c0a5d3e2b  new-abi/.config
107198ef6f46624491e3407cbad47719f4fca9ba6ca6f48f66da2f415b33edb5  ref/mer_verify_kernel_config
6f7435ab722f39e6780def0f0ca26f61510a196243042f41d444374e446a35f1  power/power.diff
6c145a6e4c2062fa72c6e2e08cd1307e9b0b6f25e27d6a7c617903c97fdc9124  built.sha256
b9d1b57c8205a2d68cc8b8e876e91d6fba5c2f2b2cd7a34c62589e5dacd4c00a  release-tree/SHA256SUMS
04957995ef776b5ca9bcd0b22b6cbc834be28635221ee27bffa145c8e57eb82b  power-abi/release-tree/SHA256SUMS
LIST
src=/var/lib/marble-hadk/halium-api32/mainline-validation/exact-source/linux-7.2.8
[ -z "$(find "$src" \( -name '*.o' -o -name '*.ko' -o -name .config -o -name Module.symvers \) -print -quit)" ]
cmp rebuild/patch-order.sha256 patch-order.sha256
sha256sum --quiet -c patch-order.sha256
dest=$(mktemp -d /var/tmp/marble-recipe.XXXXXXXX)
echo "scratch=$dest"
mkdir -p "$dest"/{board/overlay,board/external,power-abi}
tar --exclude='._*' --exclude='.DS_Store' -cf - rebuild board/{overlay,external}.sha256 current-boundaries.log module-summary.json new-abi/.config running-config.log power-abi/{mce-suspend.fragment,rebuild.sh,package.sh} power/power.diff ref/mer_verify_kernel_config |tar -C "$dest" -xf -
cut -c67- patch-order.sha256 |tar -cf - -T - |tar -C "$dest" -xf -
for subset in overlay external;do
 (cd board/"$subset";cut -c67- "../$subset.sha256"|tar -cf - -T -) |tar -C "$dest/board/$subset" -xf -
 (cd "$dest/board/$subset";sha256sum --quiet -c "../$subset.sha256")
done
[ -z "$(find "$dest" \( -name '*.o' -o -name '*.ko' -o -name Module.symvers -o -name Image -o -name '*.rpm' \) -print -quit)" ]
# Scope the transformation to the new scratch copy after checking the original pins.
python3 -I power-abi/serial-stages.py --prepare "$dest"
cpu=$(python3 -I -c 'import os; print(min(os.sched_getaffinity(0)))')
[[ "$cpu" =~ ^[0-9]+$ ]] && command -v taskset >/dev/null || exit 4
cat > "$dest/steps.sh" <<'STAGES'
#!/bin/bash
set -euo pipefail
export LC_ALL=C
echo "start=$(date -u +%FT%TZ)|objects=0|prior_modules=0"
bash rebuild/restore.sh > restore.log 2>&1
grep -Fx patches_applied=40 restore.log
bash rebuild/prepare.sh >prepare.log 2>&1
grep -Fx prepared=pass prepare.log
echo "stage=kernel|at=$(date -u +%FT%TZ)"
bash rebuild/build.sh >build.log 2>&1
grep -Fx linux_build=pass build.log
echo "stage=drivers|at=$(date -u +%FT%TZ)"
bash rebuild/objects.sh >objects.log 2>&1
grep -F board_objects=pass objects.log
bash rebuild/assemble.sh >follow.log 2>&1
grep -Fx board_result=0 follow.log
echo "stage=power|at=$(date -u +%FT%TZ)"
bash power-abi/rebuild.sh >power-abi/build.log 2>&1
grep -Fx power_build_result=0 power-abi/build.log
echo "stage=kernel-and-board-complete|at=$(date -u +%FT%TZ)"
STAGES
view(){
 sudo -n unshare --mount --propagation private -- /bin/bash -eu -c '
  [[ $1 =~ ^/var/tmp/marble-recipe\.[a-zA-Z0-9]+$ && $2 =~ ^/var/tmp/marble-kabi\.[a-zA-Z0-9]+$ ]]
  mount --bind "$1" "$2"
  cd "$2"
  test -f steps.sh && test -f power-abi/rebuild.sh
  exec nice -n 15 taskset -c "$7" setpriv --reuid="$3" --regid="$4" --clear-groups --no-new-privs env -i HOME="$5" PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C MAKEFLAGS=-j1 ZSTD_NBTHREADS=1 OMP_NUM_THREADS=1 /bin/bash "$6"
 ' bash "$dest" "$root" "$(id -u)" "$(id -g)" "$HOME" "$1" "$cpu"
}
view steps.sh
for tree in release-tree power-abi/release-tree;do
 (cd "$dest/$tree";sha256sum -c --quiet SHA256SUMS)
 (cd "$root/$tree";sha256sum -c --quiet SHA256SUMS)
done
# Old launcher scripts are metadata inputs to package tests only. They never
# enter the compiler tree until both builds and checksum checks have completed.
cmp "$dest/built.sha256" built.sha256
for tree in release-tree power-abi/release-tree;do
 cmp "$tree/SHA256SUMS" "$dest/$tree/SHA256SUMS"
 diff -qr "$tree" "$dest/$tree"
done
echo 'complete_tree_identical=1'
cp -a inventory "$dest/"
view power-abi/package.sh
cmp "$dest/power-abi/root-candidate.sha256" power-abi/root-candidate.sha256
diff -qr "$dest/power-abi/packaging" power-abi/packaging
echo 'rebuilt_rpm_identical=1'
