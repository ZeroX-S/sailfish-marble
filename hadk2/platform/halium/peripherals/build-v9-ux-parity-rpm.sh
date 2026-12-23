#!/bin/bash
export COPYFILE_DISABLE=1
# Assemble the pinned V9 assets and build with a Linux rpmbuild.
set -euo pipefail
[[ $# = 3 ]] || { printf 'Usage: %s V9_SOURCE_DIR RPM_SPEC OUTPUT_DIR\n' "$0" >&2; exit 2; }
v9=$1
spec=$2
output=$3
rev=80086bd
name=adaptation-marble-halium-v9-ux
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
src=$work/$name-0.1
assets=device/packaging/assets/droid-config-marble
layout=usr/share/maliit/plugins/com/jolla
copy_source()
{
    local source=$1 destination=$2
    mkdir -p "$src/${destination%/*}"
    git -C "$v9" show "$rev:$source" > "$src/$destination"
}
copy_source device/marble-std-v1/etc/dconf/db/vendor.d/90-marble-screen etc/dconf/db/vendor.d/90-marble-screen
grep -Fxq 'theme_pixel_ratio=2.0' "$src/etc/dconf/db/vendor.d/90-marble-screen"
grep -Fxq "theme_icon_subdir='z2.0'" "$src/etc/dconf/db/vendor.d/90-marble-screen"
cat > "$src/etc/dconf/db/vendor.d/zz-marble-pinyin" <<'KEYBOARD'
[sailfish/text_input]
enabled_layouts=['marble_zh_cn_pinyin.qml', 'en.qml']
active_layout='marble_zh_cn_pinyin.qml'
KEYBOARD
mkdir -p "$src/etc/mce"
git -C "$v9" show "$rev:device/marble-std-v1/etc/mce/90-marble.ini" |
    sed -n '/^\[EVDEV_TYPE\]/,$p' > "$src/etc/mce/90-marble.ini"
grep -Fxq 'pmic_pwrkey=INPUT' "$src/etc/mce/90-marble.ini"
grep -Fxq 'b0006v0000p0000=IGNORE' "$src/etc/mce/90-marble.ini"
for path in etc/profile.d/90-marble-soup.sh usr/lib/systemd/user.conf.d/90-marble-soup.conf \
    var/lib/environment/nemo/90-marble-soup.conf \
    "$layout/handlers/MarblePinyinInputHandler.qml" "$layout/handlers/MarblePinyinPredictor.qml" \
    "$layout/layouts/marble_zh_cn_pinyin.conf"; do
    copy_source "$assets/$path" "$path"
done
mkdir -p "$src/usr/lib/environment.d"
ln -s /var/lib/environment/nemo/90-marble-soup.conf "$src/usr/lib/environment.d/90-marble-soup.conf"
ln -s zh_cn_pinyin.qml "$src/$layout/layouts/marble_zh_cn_pinyin.qml"
ln -s MarblePinyinInputHandler.qml "$src/$layout/handlers/Xt9CpInputHandler.qml"
export SOURCE_DATE_EPOCH
SOURCE_DATE_EPOCH=$(git -C "$v9" show -s --format=%ct "$rev")
mkdir -p "$work/SOURCES" "$output"
tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/SOURCES/$name-0.1.tar.gz" "$name-0.1"
rpmbuild -bb --define "_topdir $work" --define 'use_source_date_epoch_as_buildtime 1' \
    --define 'clamp_mtime_to_source_date_epoch 1' "$spec"
rpm=$work/RPMS/noarch/$name-0.1-1.noarch.rpm
rpm -K --nosignature "$rpm"
rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$rpm"
install -m 0644 "$rpm" "$output/"
