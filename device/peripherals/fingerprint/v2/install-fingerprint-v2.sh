#!/bin/sh
set -eu
usage() { echo 'usage: install-fingerprint-v2.sh [--dry-run] [--root /offline-sailfish-root]' >&2; exit 2; }
root=/
dry=no
offline=no
while [ "$#" -gt 0 ]; do
    case $1 in
    --dry-run) dry=yes; shift ;;
    --root) [ "$#" -ge 2 ] || usage; root=$2; offline=yes; shift 2 ;;
    *) usage ;;
    esac
done
case $root in /*) ;; *) usage ;; esac
pack=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=$(CDPATH='' cd -P "$root" && pwd)
cd "$pack"
rel=5.10.245-gki-g992742f9cdcc
if [ "$root" = / ]; then offline=no; fi
grep -qx ID=sailfishos "$root/etc/sailfish-release"
grep -qx VERSION_ID=5.3.0.22 "$root/etc/sailfish-release"
sha256sum -c SHA256SUMS >/dev/null
test "$(cat KERNEL-GATE)" = PASS
ko=payload/lib/modules/$rel/extra/marble/goodix_tee.ko
printf '%s  %s\n' e05f5804b0210449861d6deb06c014ab2a64a7b4ea1709a76df39b802cc9511a "$ko" | sha256sum -c - >/dev/null
test "$(modinfo -F vermagic "$ko")" = "$rel SMP preempt mod_unload modversions aarch64"
test "$(modinfo -F name "$ko")" = goodix_tee
if [ "$offline" = no ]; then test "$(uname -r)" = "$rel"; fi
scratch=$(mktemp -d)
stage=
trap 'rm -rf "$scratch"; [ -z "$stage" ] || rm -f "$stage"' 0
trap 'exit 1' HUP INT TERM
modprobe --show-modversions "$ko" > "$scratch/imports"
awk 'NR==FNR {crc[$2]=$1; next} {if (!($2 in crc) || crc[$2]!=$1) bad=1; delete crc[$2]; count++}
    END {for (key in crc) bad=1; exit (bad || count!=65)}' goodix.symvers "$scratch/imports"
tree=$scratch/lib/modules/$rel
mkdir -p "$tree/extra"
cp "$ko" "$tree/extra/"
for index in modules.order modules.builtin modules.builtin.modinfo; do : > "$tree/$index"; done
depmod -b "$scratch" -ae -E "$pack/goodix.symvers" "$rel" > "$scratch/depmod" 2>&1
if [ -s "$scratch/depmod" ]; then cat "$scratch/depmod" >&2; exit 1; fi
echo 'KERNEL-GATE=PASS (goodix_tee, 65 CRCs, depmod, CFI-verified digest)'

set --
for rpmfile in rpms/common/aarch64/*.rpm rpms/jolla/non-oss/aarch64/*.rpm rpms/jolla/oss/noarch/*.rpm; do
    name=$(rpm -qp --qf '%{NAME}' "$rpmfile")
    case $name in sailfish-fpd|sailfish-fpd-slave-binder|ssu-vendor-data-jolla) ;; *) exit 1 ;; esac
    identity=$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$rpmfile")
    if rpm --root "$root" -q "$name" >/dev/null 2>&1; then
        test "$(rpm --root "$root" -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$name")" = "$identity"
    else
        set -- "$@" "$pack/$rpmfile"
    fi
done
if [ "$#" -gt 0 ]; then rpm --root "$root" -i --test "$@"; fi
if [ "$dry" = yes ]; then echo "Dry-run passed. Additional RPMs required: $#"; exit 0; fi
test "$(id -u)" = 0
if [ "$offline" = no ]; then
    for unit in marble-fp-hal sailfish-fpd; do
        if systemctl is-active --quiet "$unit.service"; then echo "Installation requires inactive $unit.service" >&2; exit 1; fi
    done
fi
while read -r digest path; do
    case $path in payload/*) ;; *) continue ;; esac
    target=$root/${path#payload/}
    mkdir -p "${target%/*}"
    stage=$(mktemp "${target%/*}/.fingerprint.XXXXXX")
    cp "$path" "$stage"
    if [ -x "$path" ]; then chmod 0755 "$stage"; else chmod 0644 "$stage"; fi
    mv -f "$stage" "$target"
    stage=
done < SHA256SUMS
if [ "$#" -gt 0 ]; then rpm --root "$root" -i "$@"; fi
depmod -b "$root" "$rel"
if [ "$offline" = no ]; then systemctl daemon-reload; udevadm control --reload-rules; fi
echo 'Fingerprint v2 installed for manual activation.'
