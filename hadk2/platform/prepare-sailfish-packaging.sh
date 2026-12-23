#!/usr/bin/env bash
set -euo pipefail

mkdir -- "$1"
cd -- "$1"

fetch_template() {
    local repository=$1 revision=$2 destination=$3
    git init -q "$destination"
    git -C "$destination" -c http.version=HTTP/1.1 fetch --depth=1 \
        "https://github.com/mer-hybris/$repository.git" "$revision"
    git -C "$destination" checkout -q --detach FETCH_HEAD
    [[ $(git -C "$destination" rev-parse HEAD) == "$revision" ]]
}

write_spec() {
    {
        if [[ $# == 3 ]]; then printf '%s\n\n' "$3"; fi
        sed -e 's/@DEVICE@/marble/g' -e 's/@VENDOR@/xiaomi/g' \
            -e 's/@DEVICE_PRETTY@/Redmi Note 12 Turbo/g' -e 's/@VENDOR_PRETTY@/Xiaomi/g' "$1"
    } > "$2"
    if grep -qE '@(DEVICE|VENDOR)(_PRETTY)?@' "$2"; then
        printf 'Unresolved adaptation placeholders in %s\n' "$2" >&2
        return 1
    fi
}

fetch_template droid-hal-device 775f6c05123ca7e58422df1fcfd51943eb56920f rpm/dhd
fetch_template droid-hal-configs 9dbdf14a36c784df1e0a2c4bba09b5bfe4768d75 hybris/droid-configs/droid-configs-device
fetch_template droid-hal-version 09c2745f7cd0eb5f5b941e97272914b03a9cadf2 hybris/droid-hal-version-marble/droid-hal-version

write_spec 'rpm/dhd/droid-hal-@DEVICE@.spec.template' rpm/droid-hal-marble.spec '%define droid_target_aarch64 1'
configs=hybris/droid-configs
mkdir -p "$configs/rpm" "$configs/patterns" hybris/droid-hal-version-marble/rpm
write_spec "$configs/droid-configs-device/droid-config-@DEVICE@.spec.template" \
    "$configs/rpm/droid-config-marble.spec" '%define android_version_major 15'
for kind in adaptation configuration; do
    write_spec "$configs/droid-configs-device/patterns/templates/patterns-sailfish-device-$kind-@DEVICE@.inc" \
        "$configs/patterns/patterns-sailfish-device-$kind-marble.inc"
done
write_spec 'hybris/droid-hal-version-marble/droid-hal-version/droid-hal-version-@DEVICE@.spec.template' \
    hybris/droid-hal-version-marble/rpm/droid-hal-version-marble.spec
printf '%s\n' 'sailfish_packaging_sources=ready|device=marble'
