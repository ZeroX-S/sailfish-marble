#!/bin/sh
# Run in marble-hadk with the matched module build. Creates an offline test disk.
set -eu
[ "$#" -eq 1 ] || exit 2
build=$(realpath "$1")
base=/var/lib/marble-hadk
case "$build" in "$base"/build-vpu20-diag-v1/run-*) ;; *) exit 2 ;; esac
src=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
root=$(mktemp -d "$build/guest.XXXXXXXX")
mkdir -p "$root"/bin "$root"/dev "$root"/proc "$root"/sys "$root"/var/log \
    "$root"/fixture "$root"/providers "$root"/vpu20/kmods "$root"/vpu20/bin
install -m 755 "$base/build-droidmedia-v1/hvf-codec-root/usr/bin/busybox" "$root/bin/"
for app in cat cmp cp dirname id mkdir mktemp mv rm rmdir sh sleep sync tr uname; do
    ln -s busybox "$root/bin/$app"
done
for tool in awk dmesg findmnt flock grep insmod modinfo mount readlink rmmod sha256sum stat umount; do
    program=$(command -v "$tool")
    cp -L --parents "$program" "$root"
    ldd "$program" | awk '{for (i=1;i<=NF;i++) if ($i ~ /^\//) print $i}' |
        while IFS= read -r library; do cp -L --parents "$library" "$root"; done
done
install -m 755 "$src/qemu-checks.sh" "$root/init"
install -m 755 /bin/busybox "$root/fixture/busybox"
install -m 755 "$src/probe-vpu20-traced.sh" "$root/vpu20/"
install -m 644 "$build/out/"*.ko "$root/vpu20/kmods/"
install -m 755 "$build/out/stream-sync" "$root/vpu20/bin/"
install -m 644 "$build/clock/qemu-clock-fixture.ko" "$root/fixture/"
(cd "$root/vpu20" && sha256sum kmods/*.ko bin/stream-sync probe-vpu20-traced.sh > SHA256SUMS)

python3 - "$base/build-droidmedia-v1/fixture-providers" "$root" <<'PY'
from pathlib import Path
import shutil
import subprocess
import sys

providers, root = map(Path, sys.argv[1:])
if not providers.is_dir():
    raise SystemExit("missing providers")

def info(field, path):
    return subprocess.check_output(["modinfo", "-F", field, str(path)], text=True).strip()

def key(name):
    return name.replace("-", "_")

def provider_closure(module, stack=()):
    for dependency in filter(None, info("depends", module).split(",")):
        name = key(dependency)
        if name in stack:
            raise ValueError(f"cyclic module dependency {name}")
        if name in ordered:
            continue
        paths = [path for path in providers.rglob("*.ko") if key(path.stem) == name]
        if len(paths) != 1:
            raise ValueError(f"expected one {name} provider, found {paths}")
        provider_closure(paths[0], (*stack, name))
        ordered[name] = paths[0]

ordered = {}
for module in sorted((root / "vpu20/kmods").glob("*.ko")):
    provider_closure(module)
lines = []
for provider in ordered.values():
    shutil.copyfile(provider, root / "providers" / provider.name)
    lines.append(f"/providers/{provider.name}\n")
(root / "providers/load-order").write_text("".join(lines))
PY
dtc -q -@ -I dts -O dtb -o "$build/vpu20-faults.dtbo" "$src/qemu-faults.dts"
image=$(mktemp "$build/hvf.XXXXXXXX")
truncate -s 96M "$image"
mkfs.ext4 -q -F -d "$root" "$image"
chmod 644 "$image"
mv "$image" "$build/hvf.img"
