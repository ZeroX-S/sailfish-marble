#!/usr/bin/env python3
"""Check the coupled UFS bundle, bootstrap sources and persistent module ownership."""
import argparse
import gzip
import hashlib
from pathlib import Path
import tarfile
from types import SimpleNamespace

from repack_marble_fit import load


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("--identity", required=True, type=Path)
    parser.add_argument("--arm32-fixture", required=True, type=Path)
    parser.add_argument("--allow-legacy-v9", action="store_true", help="diagnostic verification only; legacy V9 selection is not ready for installation")
    args = parser.parse_args()
    here = Path(__file__).resolve().parent
    out = args.bundle.resolve()
    launcher = load(here / "run-post-usb-halium.py")
    candidate = SimpleNamespace(stage1=out / "loader/stage1-abl-ufs-fit.img",
        transport=out / "transport/stage2-fit-transport-v4.img",
        bootstrap_source=out / "bootstrap/SOURCE", ufs_boot=out / "capsule",
        identity=args.identity, arm32_fixture=args.arm32_fixture, development=True,
        archive=None, kgsl=True, panel_0d_0b=True)
    run, origin = launcher.validate(candidate)
    assert origin == "sidecar"
    capsule = load(here / "prepare-ufs-fit-capsule.py").validate(out / "capsule")
    if not args.allow_legacy_v9 and capsule.get("v9_board_profile") != "ukee-marble-matched-v1":
        raise ValueError("persistent installation requires the matched Marble V9 FDT")
    if not args.allow_legacy_v9 and capsule.get("v9_slot_policy") != "one-shot-preserve-default":
        raise ValueError("persistent installation requires the one-shot V9 slot marking policy")
    if not args.allow_legacy_v9 and capsule.get("v9_handoff_fdt") != "current-abl":
        raise ValueError("persistent installation requires current firmware additions for V9")
    if not args.allow_legacy_v9 and capsule.get("v9_bootconfig_policy") != "vendor-owns-hardware":
        raise ValueError("persistent installation requires the V9 bootconfig without redefined hardware")
    if capsule.get("v9_handoff_fdt") == "current-abl":
        built = launcher.read_fields(out / "loader/SOURCE")
        if built.get("abl_fdt_export_sha256") != launcher.digest(here / "uboot-marble-abl-fdt.h"):
            raise ValueError("ABL FDT preservation source differs from the selected loader")
    if capsule.get("boot_default", "mainline") != "mainline":
        raise ValueError("persistent installation requires the mainline default entry")
    for directory in ("loader", "transport", "bootstrap", "core-payload"):
        for row in (out / directory / "SHA256SUMS").read_text().splitlines():
            expected, name = row.split(maxsplit=1)
            relative = Path(name)
            assert not relative.is_absolute() and ".." not in relative.parts
            assert launcher.digest(out / directory / relative) == expected, name
    source = launcher.read_fields(candidate.bootstrap_source)
    assert source["runtime_mode"] == "persistent"
    assert source["persistent_core_payload_sha256"] == launcher.digest(out / "core-payload/SHA256SUMS")
    raw = gzip.decompress((out / "bootstrap/rootfs.cpio.gz").read_bytes())
    entries = {}
    offset = 0
    while raw[offset:offset + 6] == b"070701":
        values = [int(raw[offset + 6 + n * 8:offset + 14 + n * 8], 16) for n in range(13)]
        name_end = offset + 110 + values[11]
        assert 0 < values[11] and name_end <= len(raw) and raw[name_end - 1] == 0
        name = raw[offset + 110:name_end - 1].decode().removeprefix("./")
        offset = (name_end + 3) & ~3
        assert offset + values[6] <= len(raw)
        assert name not in entries
        entries[name] = raw[offset:offset + values[6]]
        offset = (offset + values[6] + 3) & ~3
        if name == "TRAILER!!!":
            break
    assert "TRAILER!!!" in entries
    prefix = "android/marble-initrd/"
    assert prefix + "persistent-boot" in entries
    checks = {
        "init": here / "phone-halium-init.sh",
        "runtime-init": here / "phone-halium-development-init.sh",
        "runtime-witness": here / "phone-halium-witness.sh",
        "stage": here.parent / "halium/phone/stage.sh",
        "sidecar-shutdown": here.parent / "halium/phone/sidecar-shutdown.sh",
        "usb-witness": here.parent / "preflight-usb.sh",
        "usb-ecm-witness": here.parent / "preflight-usb-ecm.sh",
        "debug/persistent-core": here / "phone-halium-persistent-core.sh",
        "debug/rescue-ssh": here / "phone-halium-rescue-ssh.sh",
        "debug/rescue-command": here / "phone-halium-rescue-command.sh",
        "debug/development-diagnostics": here / "phone-halium-development-diagnostics.sh",
        "debug/halium-mount": here.parent / "halium/sparse/usr/bin/droid/marble-halium-mount.sh",
        "debug/runtime-init": here.parent / "halium/phone/runtime-init.sh",
        "debug/serve-ssh": here.parent / "netboot-native-ssh.sh",
        "debug/audio-group": here / "phone-halium-audio-group.sh",
    }
    for name, path in checks.items():
        stored = name if name == "init" else prefix + name
        assert entries[stored] == path.read_bytes(), str(path)
    assert hashlib.sha256(entries[prefix + "debug/persistent-core.sha256"]).hexdigest() == source["persistent_core_manifest_sha256"]
    modules = set(entries[prefix + "modules.load"].decode().splitlines())
    assert {"msm_kgsl.ko", "evdev.ko"} <= modules
    assert not {"ecc.ko", "ecdh_generic.ko", "bluetooth.ko", "rfcomm.ko", "bnep.ko", "hci_vhci.ko"} & modules
    with tarfile.open(out / "ufs-stage.tar.gz", "r:gz") as archive:
        expected = {f"capsule/{path.name}": path for path in (out / "capsule").iterdir() if path.is_file()}
        expected["stage-ufs-fit-on-v9.py"] = here / "stage-ufs-fit-on-v9.py"
        members = archive.getmembers()
        assert len(members) == len(expected) and {member.name for member in members} == set(expected)
        for member in members:
            assert member.isfile() and archive.extractfile(member).read() == expected[member.name].read_bytes()
    print(f"marble_persistent_bundle=verified|id={run}|loader=bound|bootstrap_sources=current|core_payload=matched|bluetooth_modules=service-owned|scope=artifact-integrity")


if __name__ == "__main__":
    main()
