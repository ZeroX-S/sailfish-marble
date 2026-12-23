#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 ]]; then
    echo "usage: $0 OUTPUT_DIRECTORY" >&2
    exit 2
fi

source_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mkdir -p -- "$1"
cd -- "$1"

verify() {
    printf '%s  %s\n' "$1" "$2" | shasum -a 256 -c -
}

while read -r digest url; do
    [[ -n "$digest" && "$digest" != \#* ]] || continue
    rpm_name=${url##*/}
    if [[ -f "$rpm_name" ]]; then
        verify "$digest" "$rpm_name"
        continue
    fi
    temp_file=$(mktemp ".${rpm_name}.XXXXXX")
    trap 'rm -f -- "$temp_file"' EXIT
    curl --fail --location --silent --show-error --retry 2 --connect-timeout 15 \
        --max-time 120 --output "$temp_file" "$url"
    verify "$digest" "$temp_file"
    mv -- "$temp_file" "$rpm_name"
    trap - EXIT
done < "$source_dir/runtime-rpms.lock"
