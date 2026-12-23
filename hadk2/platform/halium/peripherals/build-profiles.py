#!/usr/bin/env python3
"""Stage selected v9 Marble peripheral payloads into a Halium rootfs overlay."""

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
PLATFORM = HERE.parents[1]
RELEASE = "5.10.245-gki-g992742f9cdcc"
IMAGE_SHA = "da49d71e67f5545b70c68d5c4078e7ce674daed33c288e61209fa7f171643d67"
SYMVERS_SHA = "0d839e328524cc8710b6635ba3eabd86c2629af6868d4838b42d5c1ab4106e8b"
UNIT_DIR = "usr/lib/systemd/system"


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def unpack(repo, lock, package_dir):
    filename, expected = lock
    rpm = repo / filename
    if digest(rpm) != expected:
        raise ValueError(f"v9 RPM digest mismatch: {filename}")
    package_dir.mkdir()
    with subprocess.Popen(["rpm2cpio", rpm], stdout=subprocess.PIPE) as source:
        subprocess.run(["cpio", "-idm", "--quiet", "--no-absolute-filenames"],
                       cwd=package_dir, stdin=source.stdout, check=True)
        if source.wait():
            raise ValueError(f"failed to extract v9 RPM: {filename}")


def copy(source, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    if source.is_symlink():
        link = source.readlink()
        if destination.is_symlink() and destination.readlink() == link:
            return
        destination.symlink_to(link)
    elif source.is_file():
        if destination.exists():
            if destination.is_symlink() or digest(source) != digest(destination):
                raise ValueError(f"conflicting profile payload: {destination}")
            return
        shutil.copy2(source, destination)


def stage_files(package, target, patterns):
    for pattern in patterns:
        matches = sorted(package.glob(pattern))
        if not matches:
            raise ValueError(f"missing v9 payload {pattern} in {package.name}")
        for match in matches:
            members = (match.rglob("*") if match.is_dir() and not match.is_symlink() else [match])
            for member in members:
                copy(member, target / member.relative_to(package))


def name(path):
    return Path(path).name.removesuffix(".ko").replace("-", "_")


def stage_modules(package, overlay, roots):
    tree = package / f"lib/modules/{RELEASE}"
    subprocess.run(["depmod", "-b", package, RELEASE], check=True)
    entries = {}
    builtins = {name(line) for line in (tree / "modules.builtin").read_text().splitlines()}
    for row in (tree / "modules.dep").read_text().splitlines():
        path, deps = row.split(":", 1)
        key = name(path)
        if key in entries:
            raise ValueError(f"duplicate v9 kernel module: {key}")
        entries[key] = path, [name(dep) for dep in deps.split()]

    rules = []
    for config in sorted((package / "lib/modprobe.d").glob("*-marble*.conf")):
        for line in config.read_text().splitlines():
            fields = line.split()
            if not fields or fields[0] not in ("softdep", "blacklist", "options"):
                continue
            module = name(fields[1])
            rules.append((module, line))
            if fields[0] == "softdep" and module in entries:
                entries[module][1].extend(name(dep) for dep in fields[2:] if not dep.endswith(":"))

    selected = set()
    pending = [name(module) for module in roots]
    while pending:
        module = pending.pop()
        if module in selected or module in builtins:
            continue
        if module not in entries:
            raise ValueError(f"required v9 kernel module is missing: {module}")
        selected.add(module)
        pending.extend(entries[module][1])

    destination = overlay / tree.relative_to(package)
    for module in sorted(selected):
        module_path, _ = entries[module]
        copy(tree / module_path, destination / module_path)
    for filename in ("modules.builtin", "modules.builtin.modinfo"):
        copy(tree / filename, destination / filename)
    order = (tree / "modules.order").read_text().splitlines()
    order = [path for path in order if (destination / path).is_file()]
    (destination / "modules.order").write_text("".join(path + "\n" for path in order))
    config = overlay / "usr/lib/modprobe.d/92-marble-halium-peripherals.conf"
    config.parent.mkdir(parents=True, exist_ok=True)
    config.write_text("".join(line + "\n" for module, line in rules if module in selected))
    subprocess.run(["depmod", "-b", overlay, RELEASE], check=True)
    return destination, selected


def change(path, original, replacement):
    text = path.read_text()
    if text.count(original) != 1:
        raise ValueError(f"unexpected v9 unit content: {path}")
    path.write_text(text.replace(original, replacement))


def port_camera_release_guard(overlay):
    directory = overlay / "usr/libexec/marble-camera-capture-v3/camera"
    guard = directory / "check-capture.sh"
    manifest = directory / "SHA256SUMS"
    expected = "3372896314c2b40adc8849e98b20d6fe027dcf425a296c271a7fe88f845beff7"
    row = f"{expected}  {guard.name}\n"
    if digest(guard) != expected or manifest.read_text().count(row) != 1:
        raise ValueError(f"unexpected v9 camera release guard or digest: {guard}")
    change(guard, "grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release\n",
           "grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release\n")
    change(manifest, row, f"{digest(guard)}  {guard.name}\n")


def wire_camera(overlay):
    port_camera_release_guard(overlay)
    units = overlay / UNIT_DIR
    service = units / "marble-camera-hal.service"
    change(service, "After=marble-camera-hal.socket marble-hal-mounts.service marble-sscrpcd.service sensorfwd.service ohmd.service\n",
           "After=marble-camera-hal.socket marble-hal-mounts.service ohmd.service\n")
    change(service, "Wants=marble-hal-mounts.service marble-sscrpcd.service sensorfwd.service ohmd.service\n",
           "Wants=ohmd.service\n")
    change(service, "Requires=marble-camera-hal.socket\n",
           "Requires=marble-camera-hal.socket marble-hal-mounts.service\n")
    change(service, "\n[Install]\nWantedBy=multi-user.target\n", "\n")
    socket = units / "marble-camera-hal.socket"
    change(socket, "\n[Install]\nWantedBy=sockets.target\n", "\n")
    change(socket, "ConditionPathIsDirectory=/usr/share/jolla-camera\n",
           "ConditionPathIsDirectory=/usr/share/jolla-camera\n"
           "ConditionPathExists=/run/marble-halium-dedicated-kernel\n")
    environment = overlay / "usr/share/marble-halium-peripherals/camera.env"
    environment.parent.mkdir(parents=True, exist_ok=True)
    (overlay / "var/lib/environment/nemo/80-marble-camera.conf").rename(environment)


def wire_media(overlay):
    libraries = overlay / "usr/lib64"
    private = libraries / "marble-halium-media"
    (private / "gstreamer-1.0").mkdir(parents=True)
    for path in [libraries / "libdroidmedia.so", libraries / "libhybris-common.so.1",
                 *libraries.glob("libgstdroid-1.0.so.*")]:
        path.rename(private / path.name)
    (libraries / "gstreamer-1.0/libgstdroid.so").rename(private / "gstreamer-1.0/libgstdroid.so")
    socket = overlay / UNIT_DIR / "marble-droidmedia-codec.socket"
    change(socket, "[Unit]\n", "[Unit]\nConditionPathExists=/run/marble-halium-dedicated-kernel\n")
    change(socket, "\n[Install]\nWantedBy=sockets.target\n", "\n")
    copy(HERE / "media-inspect.sh", overlay / "usr/libexec/marble-halium-peripherals/media-inspect.sh")


def wire(overlay, profiles):
    units = overlay / UNIT_DIR
    for profile, filename in (("wifi", "marble-halium-wlan-prepare.service"),
                              ("audio", "marble-halium-audio-prepare.service")):
        if profile in profiles:
            copy(HERE / filename, units / filename)
    if "wifi" in profiles:
        copy(HERE / "90-halium-wlan-order.conf",
             units / "connman.service.d/90-halium-wlan-order.conf")
    if "audio" in profiles:
        filename = "99-marble-halium-audioreach.rules"
        copy(HERE / filename, overlay / "lib/udev/rules.d" / filename)
    if "sensors" in profiles:
        for unit in ("marble-slpi.service", "sensorfwd.service.d/95-marble.conf"):
            for directive in ("Requires", "After"):
                change(units / unit, f"{directive}=marble-hw-prep.service\n",
                       f"{directive}=marble-halium-audio-prepare.service\n")
    if "power" in profiles:
        change(units / "marble-suspend-config.service", " marble-hw-prep.service\n",
               " marble-halium-audio-prepare.service\n")
    mounts = units / "marble-hal-mounts.service"
    if mounts.exists():
        change(mounts, "Wants=marble-fingerprint-ssd.service\n", "")
        change(mounts, " systemd-udev-trigger.service marble-fingerprint-ssd.service\n",
               " systemd-udev-trigger.service\n")
        change(mounts, "\n[Install]\nWantedBy=multi-user.target\n", "\n")
        if "sensors" not in profiles:
            script = overlay / "usr/libexec/marble-hal/marble-hal-mounts"
            change(script, '    if unshare --mount "$libexec/seed-sensors"; then\n'
                   '        : > "$state/seed-ready"\n'
                   '    else\n'
                   '        printf \'%s\\n\' \'marble_hal_calibration=unavailable\' >&2\n'
                   '    fi\n', "")
    if "bluetooth" in profiles:
        bluetooth = units / "marble-bt-hal.service"
        change(bluetooth, "Requires=marble-hal-binder.service marble-hw-prep.service\n",
               "Requires=marble-hal-binder.service\n")
        change(bluetooth, "After=marble-hal-binder.service marble-hw-prep.service\n",
               "After=marble-hal-binder.service\n")
    if "camera" in profiles:
        wire_camera(overlay)
    if "media" in profiles:
        wire_media(overlay)
    if "gnss-bridge" in profiles:
        filename = "marble-halium-geoclue@.service"
        copy(HERE / filename, units / filename)
    for path in units.glob("marble-*.service"):
        text = path.read_text()
        if "ConditionPathExists=/run/marble-hardware\n" in text:
            change(path, "ConditionPathExists=/run/marble-hardware\n",
                   "ConditionPathExists=/run/marble-halium-dedicated-kernel\n")
    for script in ("prepare.sh", "probe.sh"):
        copy(HERE / script, overlay / "usr/libexec/marble-halium-peripherals" / script)
    copy(HERE / "marble-halium-peripheral-check@.service", units / "marble-halium-peripheral-check@.service")


def main():
    manifest = json.loads((HERE / "profiles.json").read_text())
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rpm_repo", type=Path)
    parser.add_argument("image", type=Path)
    parser.add_argument("symvers", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("profiles", nargs="*", help=" ".join(manifest["profiles"]))
    args = parser.parse_args()

    if digest(args.image) != IMAGE_SHA or digest(args.symvers) != SYMVERS_SHA:
        parser.error("use the audited production v9 Image and its compatible Module.symvers")
    if args.output.exists() or args.output.is_symlink():
        parser.error("output directory already exists")

    selected = set()
    pending = args.profiles or ["wifi", "audio", "bluetooth"]
    while pending:
        profile = pending.pop()
        if profile not in manifest["profiles"]:
            parser.error(f"unknown profile: {profile}")
        if profile not in selected:
            selected.add(profile)
            pending.extend(manifest["profiles"][profile]["requires"])

    with tempfile.TemporaryDirectory(prefix=".peripherals-", dir=args.output.parent) as temp:
        work = Path(temp)
        bundle = work / "bundle"
        overlay = bundle / "root"
        overlay.mkdir(parents=True)
        unpack(args.rpm_repo, manifest["packages"]["modules"], work / "modules")
        roots = []
        packages = set()
        for profile in sorted(selected):
            spec = manifest["profiles"][profile]
            roots.extend(spec["modules"])
            reference = overlay / "usr/share/marble-halium-peripherals/reference" / profile
            for key, target in (("packages", overlay), ("reference", reference)):
                for package, paths in spec.get(key, {}).items():
                    if package not in packages:
                        unpack(args.rpm_repo, manifest["packages"][package], work / package)
                        packages.add(package)
                    stage_files(work / package, target, paths)
        modules, closure = stage_modules(work / "modules", overlay, roots)
        result = subprocess.check_output(["python3", PLATFORM / "check-kernel-module-crcs.py",
                                          args.symvers, modules], text=True)
        dependency_audit = subprocess.check_output([
            "depmod", "-e", "-E", args.symvers, "-b", overlay, RELEASE
        ], stderr=subprocess.STDOUT, text=True)
        if dependency_audit:
            raise ValueError(f"v9 profile module dependency check failed:\n{dependency_audit}")
        (bundle / "module-audit.log").write_text(result + "marble_depmod_imports=ready\n")
        wire(overlay, selected)
        installed = (overlay / "usr/share/marble-halium-peripherals/installed-profiles")
        installed.parent.mkdir(parents=True, exist_ok=True)
        installed.write_text("".join(profile + "\n" for profile in sorted(selected)))
        metadata = [f"image_sha256={IMAGE_SHA}", f"kernel_release={RELEASE}",
                    f"profiles={','.join(sorted(selected))}", f"modules={len(closure)}"]
        for package in sorted(packages | {"modules"}):
            filename, checksum = manifest["packages"][package]
            metadata.append(f"rpm={filename}|sha256={checksum}")
        (bundle / "SOURCE").write_text("\n".join(metadata) + "\n")
        subprocess.run(["tar", "--owner=0", "--group=0", "--numeric-owner", "-C", overlay,
                        "-czf", bundle / "overlay.tar.gz", "."], check=True)
        (bundle / "SHA256SUMS").write_text(f"{digest(bundle / 'overlay.tar.gz')}  overlay.tar.gz\n")
        bundle.rename(args.output)
    print(result, end="")
    print(f"marble_halium_peripherals=ready|profiles={','.join(sorted(selected))}|modules={len(closure)}")


if __name__ == "__main__":
    main()
