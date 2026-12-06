#!/usr/bin/env bash
set -euo pipefail
scripts=$(cd -- "$(dirname -- "$0")" && pwd)
project=$(cd "$scripts/../.." && pwd)
baseline=$project/work/builds/marble-rpms-v1
scratch=$(mktemp -d "$baseline/.repeat.XXXXXX")
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$scratch"' EXIT
MARBLE_RPM_OUTPUT="$scratch" "$scripts/build-rpms.sh" > "$scratch/second-build.log" 2>&1 ||
    { tail -100 "$scratch/second-build.log"; exit 1; }
status=0
for receipt in marble-nevra.tsv rpm-files.tsv inventory.tsv repo/SHA256SUMS; do
    printf '\n%s\n' "$receipt"
    if diff -u "$baseline/$receipt" "$scratch/$receipt"; then
        printf 'identical\n'
    else
        status=1
    fi
done
exit "$status"
