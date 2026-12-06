#!/bin/sh
set -eu
[ "$#" = 1 ] || { echo "usage: $0 BUNDLE_DIR" >&2; exit 2; }
source_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
mkdir -p "$1/payload"
cp -R "$source_dir/payload/." "$source_dir/../policy/payload/." "$1/payload/"
cp "$source_dir/install.sh" "$1/"
cd "$1"
LC_ALL=C find payload -type f | LC_ALL=C sort | sed 's,^payload/,,' > payload.list
if command -v sha256sum >/dev/null 2>&1; then
    set -- sha256sum
else
    set -- shasum -a 256
fi
{
    "$@" install.sh payload.list
    while IFS= read -r file; do "$@" "payload/$file"; done < payload.list
} > SHA256SUMS
