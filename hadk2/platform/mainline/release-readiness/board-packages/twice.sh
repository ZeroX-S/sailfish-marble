#!/bin/bash
# Verify all 41 RPM file hashes across two clean builds.
set -euo pipefail
a=${1:?first directory}
b=${2:?second directory}
python3 -B build.py "$a"
python3 -B build.py "$b"
cmp "$a/packages.json" "$b/packages.json"
diff -qr "$a/specs" "$b/specs"
(cd "$a";sha256sum base/*.rpm board/*.rpm) > rpms.sha256
(cd "$b";sha256sum --quiet -c ../rpms.sha256)
[ "$(wc -l <rpms.sha256)" = 41 ]
echo "board_repeat=41|specs=41"
