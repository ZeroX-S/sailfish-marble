#!/bin/bash
# Validate the clean builder against the frozen incremental release, independently
# of build timestamps, and only package a byte-identical release tree.
set -euo pipefail
export LC_ALL=C
base=$(pwd -P)
[[ $base =~ ^/var/tmp/marble-kabi\.[a-zA-Z0-9]+$ && "$(id -u)" != 0 ]]
scratch=$(sed -n 's/^scratch=//p' clean-19.log)
[[ "$scratch" =~ ^/var/tmp/marble-clean\.[a-zA-Z0-9]+$ && ! -L "$scratch" && "$(realpath "$scratch")" = "$scratch" ]]
grep -Fxq 'result=0' clean-19.log
grep -Fxq 'complete_tree_identical=1' clean-19.log
echo '5b21361a6587ce84df9a1f426cbcd0597413e4a7d5975ec8d4f9e8af2f494fbf  clean-19.sh'|sha256sum --strict -c -
echo '04957995ef776b5ca9bcd0b22b6cbc834be28635221ee27bffa145c8e57eb82b  power-abi/release-tree/SHA256SUMS'|sha256sum --strict -c -
echo '5557aff0c2d2bacc757a192066783c23d1aa11e1701c59020bfa1c272f414955  power-abi/package.sh'|sha256sum --strict -c -
(cd power-abi/packaging;sha256sum --quiet -c SHA256SUMS)
for d in "$base" "$scratch";do
 (cd "$d/power-abi/release-tree";sha256sum --quiet -c SHA256SUMS)
 [ -z "$(find "$d/power-abi/release-tree" -type l -print -quit)" ]
done
cmp power-abi/obj/.config "$scratch/power-abi/obj/.config"
cmp power-abi/obj/Module.symvers "$scratch/power-abi/obj/Module.symvers"
diff -qr power-abi/release-tree "$scratch/power-abi/release-tree"
grep -Fxq 'scratch_build=started|object_inputs=0|prior_modules=0' "$scratch/power-abi/build.log"
[ ! -s "$scratch/power-abi/depmod-crc.log" ] && [ ! -s "$scratch/power-abi/depmod-system.log" ] || exit 13
echo 'binary_tree=identical'
# Use the frozen recipe in an independently named staging tree with only
# the new release, its logs and the original inventory as inputs.
d=$(mktemp -d /var/tmp/marble-kabi.XXXXXXXX)
echo "packaging_scratch=$d"
mkdir "$d/power-abi"
cp -a inventory rebuild power "$d/"
cp -a power-abi/package.sh "$d/power-abi/"
cp -a "$scratch"/power-abi/{build.log,board-coverage.log,board-crcs.log,power.diff,depmod-crc.log,depmod-system.log,release-tree} "$d/power-abi/"
(cd "$d";bash power-abi/package.sh)
cmp "$d/power-abi/packaging/SHA256SUMS" power-abi/packaging/SHA256SUMS
diff -qr "$d/power-abi/packaging" power-abi/packaging
cmp "$d/power-abi/root-candidate.sha256" power-abi/root-candidate.sha256
(cd "$d/power-abi/packaging";sha256sum -c SHA256SUMS)
echo 'package_rebuilt=identical|device=unchanged'
