#!/usr/bin/env bash
# Run in Lima against a freshly extracted Stage 1A Sailfish rootfs.
set -euo pipefail
build=/var/lib/marble-hadk/build-p10-haptics-fix
candidate=$build/out
guest=$build/guest
bundle=$build/bundle
src=$(cd "$(dirname "$0")" && pwd)
release=5.10.245-gki-g992742f9cdcc
driver=lib/modules/$release/extra/marble/qcom-hv-haptics.ko
plugin=usr/lib64/marble-ngf/libngfd_ffmemless.so

for path in "$driver" "$plugin"; do
    install -D -m 644 "$guest/$path" "$bundle/rollback/$path"
    install -D -m 644 "$candidate/${path##*/}" "$bundle/payload/$path"
done
install -D -m 0755 "$candidate/marble-haptics-verify" "$bundle/payload/usr/bin/marble-haptics-verify"
install -D -m 0644 "$src/90-marble-fifo-events.ini" \
    "$bundle/payload/usr/share/ngfd/events.d/90-marble-fifo-events.ini"
install -D -m 0644 "$src/90.marble-haptics.ini" "$bundle/payload/etc/profiled/90.marble-haptics.ini"
install -D -m 0644 "$src/99-marble-haptics-fifo.rules" "$bundle/payload/etc/udev/rules.d/99-marble-haptics-fifo.rules"
install -D -m 0644 "$candidate/ngfd.LICENSE" "$bundle/ngfd.LICENSE"
install -m 0755 "$src/install.sh" "$bundle/install.sh"
install -m 0644 "$src/BUNDLE.md" "$bundle/README.md"
(
    cd "$bundle"
    find payload rollback -type f -print | LC_ALL=C sort | xargs sha256sum
    sha256sum install.sh README.md ngfd.LICENSE
) > "$bundle/SHA256SUMS"
