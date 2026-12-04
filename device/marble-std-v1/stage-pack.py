#!/usr/bin/env python3
"""Stage the standard Marble adaptation from the verified proper-v1 inputs."""

import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess

RELEASE = "5.10.245-gki-g992742f9cdcc"
WLAN_SHA = "b3ef9b4c5aecbec269b08b2b45fcaffc51c9b414352eb4218453cc466c8cbd1d"
REPO = Path(__file__).resolve().parents[2]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def copy(source, destination, mode=0o644):
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination)
    destination.chmod(mode)


def copy_tree(source, target):
    for entry in sorted(source.rglob("*")):
        if entry.is_file():
            mode = 0o755 if entry.stat().st_mode & 0o111 else 0o644
            copy(entry, target / entry.relative_to(source), mode)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("proper_v1", type=Path)
    parser.add_argument("extracted_cust", type=Path)
    parser.add_argument("linux_assets", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    proper, base, linux, output = args.proper_v1, args.extracted_cust, args.linux_assets, args.output
    p0 = proper / "p0-pack-v2/payload"
    p0_actual = proper / "p0-pack-v2"
    for line in (p0_actual / "SHA256SUMS").read_text().splitlines():
        expected, name = line.split(maxsplit=1)
        if digest(p0_actual / name) != expected:
            raise ValueError(f"P0 Pack v2 checksum mismatch for {name}")

    output.mkdir()
    payload = output / "payload"
    device = REPO / "device/marble-std-v1"
    systemd = REPO / "systemd/marble-std-v1"
    copy_tree(device / "etc", payload / "etc")
    copy_tree(device / "usr", payload / "usr")
    copy_tree(systemd / "system", payload / "etc/systemd/system")
    copy_tree(systemd / "user", payload / "etc/systemd/user")

    module_root = payload / "lib/modules" / RELEASE
    module_dir = module_root / "extra/marble"
    inputs = [
        proper / ".p0-work/extract/lib/modules",
        base / "marble-display-modules",
        base / "marble-native-power",
        base / "marble-native-battery/modules",
        base / "marble-native-wlan/modules",
        p0 / "marble-native-haptics/modules",
    ]
    modules = {}
    for directory in inputs:
        if not directory.is_dir():
            raise ValueError(f"Missing module source {directory}")
        for module in sorted(directory.rglob("*.ko")):
            name = module.stem.replace("-", "_")
            if name in modules and digest(module) != digest(modules[name]):
                raise ValueError(f"Conflicting module payloads for {name}")
            modules[name] = module
    wlan = p0 / "marble-native-wlan/modules/qca_cld3_qca6490.ko"
    if digest(wlan) != WLAN_SHA or len(modules) != 159:
        raise ValueError("Unexpected matched module inventory or CFI-fixed WLAN checksum")
    modules[wlan.stem] = wlan
    for module in modules.values():
        copy(module, module_dir / module.name)
    for name in ("modules.builtin", "modules.builtin.modinfo"):
        copy(linux / name, module_root / name)
    # All shipped loadable modules are external. depmod generates the indices.
    (module_root / "modules.order").write_text(
        "".join(f"extra/marble/{module.name}\n" for module in sorted(modules.values(), key=lambda p: p.name))
    )

    firmware = payload / "lib/firmware"
    for path in (base / "firmware", base / "marble-native-battery/firmware",
                 base / "marble-native-wlan/firmware", base / "usr-lib/firmware"):
        copy_tree(path, firmware)
    subprocess.run(["/bin/sh", str(REPO / "device/peripherals/wlan/apply-qca6490-config.sh"),
                    str(payload / "lib")], check=True)
    for parent, patterns in [
        ("marble-gpu", ("lib/*.so*", "lib/gbm/*.so", "share/drirc.d/*", "share/vulkan/icd.d/*")),
        ("marble-direct-qt", ("lib/*.so*", "plugins/*/*.so", "kms.json")),
    ]:
        for pattern in patterns:
            for entry in sorted((base / parent).glob(pattern)):
                destination = payload / parent / entry.relative_to(base / parent)
                if entry.is_symlink():
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    destination.symlink_to(entry.readlink())
                else:
                    copy(entry, destination, 0o755 if entry.stat().st_mode & 0o111 else 0o644)
    links = []
    for entry in sorted(payload.rglob("*")):
        if entry.is_symlink():
            target = entry.readlink()
            if target.is_absolute() or not entry.resolve().is_relative_to(payload.resolve()) or not entry.is_file():
                raise ValueError(f"Invalid graphics symlink {entry}")
            links.append(f"{target}  {entry.relative_to(payload).as_posix()}\n")
    (output / "SYMLINKS").write_text("".join(links))

    copy(p0 / "usr/local/libexec/marble-dt2w-daemon",
         payload / "usr/local/libexec/marble-dt2w-daemon", 0o755)
    copy(base / "debug/dropbearmulti", payload / "usr/local/libexec/marble-dropbearmulti", 0o755)
    copy(base / "libexec/marble-netboot/busybox", payload / "usr/local/libexec/marble-busybox", 0o755)
    copy(p0 / "marble-native-haptics/lib/libngfd_ffmemless.so",
         payload / "usr/lib64/ngf/libngfd_ffmemless.so")
    copy(p0 / "marble-native-haptics/ngfd.LICENSE", output / "ngfd.LICENSE")
    for language in ("zh_CN.utf8", "en_US.utf8"):
        source = linux / language
        if not (source / "LC_CTYPE").is_file():
            raise ValueError(f"Missing target-built locale {language}")
        copy_tree(source, payload / "usr/lib/locale" / language)
    if (linux / "z1.75/icons").is_dir():
        copy_tree(linux / "z1.75", payload / "usr/share/themes/sailfish-default/silica/z1.75")
    copy(device / "install-marble-std.sh", output / "install-marble-std.sh", 0o755)
    copy(device / "README.md", output / "README.md")
    (output / "SHA256SUMS").write_text(
        "".join(f"{digest(file)}  {file.relative_to(output).as_posix()}\n"
                for file in sorted(output.rglob("*")) if file.is_file() and not file.is_symlink())
    )
    print(f"Staged {len(modules)} matched modules")


if __name__ == "__main__":
    main()
