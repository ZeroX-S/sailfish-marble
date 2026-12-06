#!/usr/bin/env python3
"""Derive the Marble Recovery preflight contract using read-only image inspection."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import sys

PARTS = ("boot", "dtbo", "vendor_boot", "vbmeta", "vbmeta_system")
AVB_ALGORITHMS = {
    1: ("sha256", 2048), 2: ("sha256", 4096), 3: ("sha256", 8192),
    4: ("sha512", 2048), 5: ("sha512", 4096), 6: ("sha512", 8192),
}
DIGEST_INFO = {
    "sha256": bytes.fromhex("3031300d060960864801650304020105000420"),
    "sha512": bytes.fromhex("3051300d060960864801650304020305000440"),
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def hash_file(path, length=None, salt=b"", algorithm="sha256"):
    value = hashlib.new(algorithm, salt)
    with path.open("rb") as stream:
        left = path.stat().st_size if length is None else length
        while left:
            chunk = stream.read(min(left, 1024 * 1024))
            if not chunk:
                raise ValueError(f"{path}: short hash preimage")
            value.update(chunk)
            left -= len(chunk)
    return value


def inventory(path):
    return {"size": path.stat().st_size, "sha256": hash_file(path).hexdigest()}


def read(path, size, offset=0):
    with path.open("rb") as stream:
        stream.seek(offset)
        data = stream.read(size)
    if len(data) != size:
        raise ValueError(f"{path}: truncated range {offset}+{size}")
    return data


def zstring(data):
    return data.split(b"\0", 1)[0].decode("utf-8")


def align(size, page=4096):
    return ((size + page - 1) // page) * page


def avb_footer(path):
    data = read(path, 64, path.stat().st_size - 64)
    if data[:4] != b"AVBf":
        return None
    major, minor, original, offset, size = struct.unpack_from(">IIQQQ", data, 4)
    return {"version": f"{major}.{minor}", "original_size": original, "offset": offset, "size": size}


def avb_signature(algorithm, auth, auxiliary, header, public_key, ho, hs, so, ss):
    if algorithm == 0:
        return None
    hash_alg, bit_count = AVB_ALGORITHMS[algorithm]
    hashed = hashlib.new(hash_alg, header + auxiliary).digest()
    width = bit_count // 8
    if struct.unpack_from(">I", public_key)[0] != bit_count or ss != width:
        return False
    modulus = int.from_bytes(public_key[8:8 + width], "big")
    signature = int.from_bytes(auth[so:so + ss], "big")
    decoded = pow(signature, 65537, modulus).to_bytes(width, "big")
    digest_info = DIGEST_INFO[hash_alg] + hashed
    padding = b"\xff" * (width - len(digest_info) - 3)
    return hashed == auth[ho:ho + hs] and signature < modulus and decoded == b"\0\1" + padding + b"\0" + digest_info


def avb(path, files, candidate=None, offset=0):
    header = read(path, 256, offset)
    if header[:4] != b"AVB0":
        raise ValueError(f"{path}: missing AVB magic at {offset}")
    auth_size, aux_size, alg = struct.unpack_from(">QQI", header, 12)
    ho, hs, so, ss, ko, ks, _, _, start, size, rollback, flags, location = struct.unpack_from(">11QII", header, 32)
    auth = read(path, auth_size, offset + 256)
    aux = read(path, aux_size, offset + 256 + auth_size)
    key = aux[ko:ko + ks]
    good = avb_signature(alg, auth, aux, header, key, ho, hs, so, ss)
    if good is False:
        raise ValueError(f"{path}: invalid embedded-key AVB signature")
    info = {"offset": offset, "flags": flags, "hashtree_disabled": bool(flags & 1),
            "verification_disabled": bool(flags & 2), "rollback_index": rollback,
            "rollback_index_location": location, "algorithm_id": alg,
            "embedded_key_sha256": sha(key) if key else None, "embedded_signature_valid": good,
            "descriptors": []}
    cursor = start
    if start + size > len(aux):
        raise ValueError(f"{path}: truncated AVB descriptors")
    while cursor < start + size:
        tag, length = struct.unpack_from(">QQ", aux, cursor)
        body = aux[cursor + 16:cursor + 16 + length]
        if length % 8 or len(body) != length or cursor + 16 + length > start + size:
            raise ValueError(f"{path}: malformed AVB descriptor size")
        cursor += 16 + length
        row = {"tag": tag}
        if tag in (1, 2):
            if tag == 1:
                ver, image, to, ts, db, hb, fec, fo, fs, alg, nl, sl, dl, flags = struct.unpack_from(
                    ">IQQQIIIQQ32sIIII", body)
                row.update(type="hashtree", verity_version=ver, tree_offset=to, tree_size=ts,
                           data_block_size=db, hash_block_size=hb, fec_roots=fec, fec_offset=fo, fec_size=fs)
                off = 164
            else:
                image, alg, nl, sl, dl, flags = struct.unpack_from(">Q32sIIII", body)
                row.update(type="hash")
                off = 116
            name = body[off:off + nl].decode()
            salt = body[off + nl:off + nl + sl]
            root = body[off + nl + sl:off + nl + sl + dl].hex()
            algo = zstring(alg)
            row.update(partition=name, image_size=image, hash_algorithm=algo, salt=salt.hex(), digest=root, flags=flags)
            if tag == 2 and name in files and image <= files[name].stat().st_size:
                digest = hash_file(files[name], image, salt, algo).hexdigest()
                row.update(captured_digest=digest, captured_match=digest == root)
            if tag == 2 and name == "boot" and candidate:
                count = min(image, candidate.stat().st_size)
                candidate_hash = hash_file(candidate, count, salt, algo)
                candidate_hash.update(bytes(image - count))
                row.update(candidate_bytes=candidate.stat().st_size,
                           candidate_padded_digest=candidate_hash.hexdigest(),
                           candidate_padded_match=candidate_hash.hexdigest() == root)
        elif tag == 4:
            loc, nl, kl, flags = struct.unpack_from(">IIII", body)
            name = body[76:76 + nl].decode()
            k = body[76 + nl:76 + nl + kl]
            row.update(type="chain", partition=name, rollback_index_location=loc, flags=flags, key_sha256=sha(k))
        elif tag == 3:
            flags, n = struct.unpack_from(">II", body)
            row.update(type="kernel_cmdline", flags=flags, cmdline=body[8:8 + n].decode())
        elif tag == 0:
            keylen, vallen = struct.unpack_from(">QQ", body)
            row.update(type="property", key=body[16:16 + keylen].decode(),
                       value=body[17 + keylen:17 + keylen + vallen].decode(errors="replace"))
        else:
            row.update(type="unknown", bytes=length, sha256=sha(body))
        info["descriptors"].append(row)
    return info


def boot(path, files, candidate=None):
    h = read(path, 4096)
    if h[:8] != b"ANDROID!" or struct.unpack_from("<I", h, 40)[0] != 4:
        raise ValueError(f"{path}: boot v4 expected")
    kernel, ramdisk, os_ver, header = struct.unpack_from("<4I", h, 8)
    result = {
        **inventory(path), "version": 4, "header_size": header, "kernel_size": kernel,
        "kernel_sha256": sha(read(path, kernel, 4096)), "ramdisk_size": ramdisk, "os_version_raw": os_ver,
        "cmdline": zstring(h[44:1580]), "gki_signature_size": struct.unpack_from("<I", h, 1580)[0],
        "footer": avb_footer(path),
    }
    if result["footer"]:
        result["footer_avb"] = avb(path, files, candidate, result["footer"]["offset"])
    return result


def fdt_props(blob):
    if blob[:4] != b"\xd0\x0d\xfe\xed":
        raise ValueError("Wrong FDT magic")
    total, start, strings, _, _, _, _, strings_size, structure_size = struct.unpack_from(">9I", blob, 4)
    if total > len(blob) or strings + strings_size > total or start + structure_size > total:
        raise ValueError("Truncated FDT")
    cursor = start
    path = []
    result = {}
    while cursor < start + structure_size:
        token = struct.unpack_from(">I", blob, cursor)[0]
        cursor += 4
        if token == 1:
            end = blob.index(b"\0", cursor)
            path.append(blob[cursor:end].decode())
            cursor = align(end + 1, 4)
        elif token == 2:
            path.pop()
        elif token == 3:
            length, name_pos = struct.unpack_from(">II", blob, cursor)
            cursor += 8
            name = zstring(blob[strings + name_pos:strings + strings_size])
            if name == "bootargs" or (len(path) == 1 and name in ("model", "compatible")):
                result["/".join(path) + ":" + name] = [
                    value.decode(errors="replace") for value in blob[cursor:cursor + length].rstrip(b"\0").split(b"\0")
                ]
            cursor = align(cursor + length, 4)
        elif token == 9:
            break
        elif token != 4:
            raise ValueError(f"Invalid FDT token {token}")
    return result


def fdt_list(data):
    result = []
    offset = 0
    while (offset := data.find(b"\xd0\x0d\xfe\xed", offset)) >= 0:
        length = struct.unpack_from(">I", data, offset + 4)[0]
        blob = data[offset:offset + length]
        result.append({"offset": offset, "size": length, "sha256": sha(blob), "properties": fdt_props(blob)})
        offset += length
    return result


def unpack_ramdisk(blob):
    if blob[:2] == b"\x1f\x8b":
        compression, data = "gzip", gzip.decompress(blob)
    elif blob[:4] in (b"\x02\x21\x4c\x18", b"\x04\x22\x4d\x18"):
        compression = "lz4"
        data = subprocess.run(("lz4", "-dc"), input=blob, stdout=subprocess.PIPE, check=True).stdout
    else:
        compression, data = "none", blob
    entries = []
    cursor = 0
    while cursor < len(data):
        header = data[cursor:cursor + 110]
        if header[:6] not in (b"070701", b"070702"):
            raise ValueError(f"Unexpected vendor ramdisk cpio header at {cursor}")
        fields = [int(header[i:i + 8], 16) for i in range(6, 110, 8)]
        mode, uid, gid, size, name_size = (fields[i] for i in (1, 2, 3, 6, 11))
        cursor += 110
        name = zstring(data[cursor:cursor + name_size])
        if name == "TRAILER!!!":
            return compression, entries
        cursor = align(cursor + name_size, 4)
        item = data[cursor:cursor + size]
        if len(item) != size:
            raise ValueError(f"Truncated ramdisk item {name}")
        entries.append({"path": name, "mode": f"{mode:o}", "uid": uid, "gid": gid, "size": size, "sha256": sha(item)})
        cursor = align(cursor + size, 4)
    raise ValueError("No vendor ramdisk trailer")


def vendor_boot(path):
    h = read(path, 4096)
    if h[:8] != b"VNDRBOOT":
        raise ValueError(f"{path}: no vendor boot header")
    ver, page, kaddr, raddr, rsize = struct.unpack_from("<5I", h, 8)
    tags = struct.unpack_from("<I", h, 2076)[0]
    hdr, dtb_size, dtb_addr = struct.unpack_from("<IIQ", h, 2096)
    if ver != 4 or hdr != 2128:
        raise ValueError(f"{path}: unsupported vendor boot header")
    tbl_size, count, width, cfg_size = struct.unpack_from("<IIII", h, 2112)
    base = align(hdr, page)
    dtb_start = base + align(rsize, page)
    dtb = read(path, dtb_size, dtb_start)
    table_start = dtb_start + align(dtb_size, page)
    table = read(path, tbl_size, table_start)
    cfg = read(path, cfg_size, table_start + align(tbl_size, page))
    rows = []
    for entry in range(count):
        position = entry * width
        size, off, kind = struct.unpack_from("<III", table, position)
        name = zstring(table[position + 12:position + 44])
        board = struct.unpack_from("<16I", table, position + 44)
        if off + size > rsize:
            raise ValueError(f"{path}: ramdisk fragment outside section")
        blob = read(path, size, base + off)
        fmt, files = unpack_ramdisk(blob)
        rows.append({"type": kind, "name": name, "board_id": board, "size": size,
                     "sha256": sha(blob), "compression": fmt, "files": files})
    return {**inventory(path), "version": ver, "page_size": page, "header_size": hdr,
            "kernel_addr": kaddr, "ramdisk_addr": raddr, "tags_addr": tags, "dtb_addr": dtb_addr,
            "cmdline": zstring(h[28:2076]), "bootconfig": cfg.decode().splitlines(),
            "dtb": {"size": dtb_size, "sha256": sha(dtb), "fdts": fdt_list(dtb)},
            "vendor_ramdisks": rows, "footer": avb_footer(path)}


def dtbo(path):
    magic, size, header, width, count, start, page, ver = struct.unpack(">8I", read(path, 32))
    if magic != 0xd7b7ab1e or width < 32:
        raise ValueError(f"{path}: invalid DTBO table")
    rows = []
    for i in range(count):
        length, offset, dt_id, rev, *custom = struct.unpack(">8I", read(path, 32, start + i * width))
        if offset + length > size:
            raise ValueError(f"{path}: DTBO overlay out of range")
        blob = read(path, length, offset)
        row = {"index": i, "size": length, "offset": offset, "id": dt_id, "revision": rev,
               "custom": custom, "sha256": sha(blob)}
        if blob[:4] == b"\xd0\x0d\xfe\xed":
            row["properties"] = fdt_props(blob)
        else:
            row["magic"] = blob[:4].hex()
        rows.append(row)
    return {**inventory(path), "table_bytes": size, "header_size": header, "entry_size": width,
            "page_size": page, "version": ver, "overlays": rows, "footer": avb_footer(path)}


def firmware(args):
    images = {}
    image_paths = {}
    for folder in args.image_dir:
        for path in sorted(folder.glob("*.img")):
            if path.stem in ("boot", "system", "system_ext", "vendor", "modem", "dsp", "bluetooth",
                              "tz", "keymaster", "vendor_boot", "dtbo", "vbmeta", "vbmeta_system"):
                row = inventory(path)
                name = path.stem
                if name in images and images[name] != row:
                    raise ValueError(f"Conflicting OTA image for {name}")
                images[name] = row
                image_paths[name] = path
    reference = {}
    if args.reference_radio_dir:
        for name in ("modem", "dsp", "bluetooth", "tz", "keymaster"):
            path = args.reference_radio_dir / f"{name}.img"
            row = inventory(path)
            reference[name] = {**row, "matches_exact_ota": row == images.get(name)}
    mounts = {}
    for name in ("firmware_mnt", "dsp", "bluetooth"):
        root = args.bluetooth_dir if name == "bluetooth" else args.ota_dir / name
        if root is None:
            continue
        tree = {path.relative_to(root).as_posix(): inventory(path)
                for path in sorted(root.rglob("*")) if not path.is_symlink() and path.is_file()}
        if not tree:
            raise ValueError(f"Missing/empty firmware tree {root}")
        mounts[name] = tree
    manifests = {}
    pin_paths = set()
    for name in ("FW-SHA256SUMS", "FIRMWARE-SHA256SUMS", "ipa-firmware.sha256"):
        pin_paths.update(args.repo_dir.glob(f"work/builds/*/payload/**/{name}"))
    for pin in sorted(pin_paths):
        entries = []
        for line in pin.read_text().splitlines():
            digest, path = line.split(maxsplit=1)
            path = path.removeprefix("./")
            asset = mounts["firmware_mnt"].get(path)
            entries.append({"path": path, "expected": digest, "matches_ota": bool(asset and asset["sha256"] == digest)})
        manifests[pin.relative_to(args.repo_dir).as_posix()] = entries
    exact = {name: avb(image_paths[name], image_paths) for name in ("vbmeta", "vbmeta_system")}
    approved = {"system", "system_ext", "vendor"}
    avb_verified = {}
    for metadata in exact.values():
        for descriptor in metadata["descriptors"]:
            name = descriptor.get("partition")
            if descriptor["type"] != "hashtree" or name not in approved:
                continue
            path = image_paths[name]
            data_size, hash_size = descriptor["data_block_size"], descriptor["hash_block_size"]
            subprocess.run((
                "veritysetup", "verify", "--no-superblock",
                f"--format={descriptor['verity_version']}", f"--hash={descriptor['hash_algorithm']}",
                f"--hash-offset={descriptor['tree_offset']}", f"--data-block-size={data_size}",
                f"--hash-block-size={hash_size}", f"--data-blocks={descriptor['image_size'] // data_size}",
                f"--salt={descriptor['salt']}", path, path, descriptor["digest"]
            ), check=True)
            avb_verified[name] = descriptor["digest"]
    if set(avb_verified) != approved:
        raise ValueError("Missing signed OTA logical hashtree descriptors")
    return {"ota_zip": inventory(args.ota_zip), "ota_images": images, "ota_avb": exact,
            "ota_hashtree_full_data_verified": avb_verified, "local_oem_radio_reference": reference,
            "readonly_trees": mounts, "repo_firmware_pin_checks": manifests}


def compare(args):
    pinned = {name: digest for digest, name in map(str.split, (args.backup_dir / "SHA256SUMS").read_text().splitlines())}
    slots = {}
    for slot in "ab":
        files = {part: args.backup_dir / f"{part}_{slot}.img" for part in PARTS}
        for file in files.values():
            if hash_file(file).hexdigest() != pinned[file.name]:
                raise ValueError(f"Backup integrity mismatch: {file}")
        slots[slot] = {
            "boot": boot(files["boot"], files, args.candidate_boot),
            "dtbo": dtbo(files["dtbo"]),
            "vendor_boot": vendor_boot(files["vendor_boot"]),
            "vbmeta": {**inventory(files["vbmeta"]), **avb(files["vbmeta"], files, args.candidate_boot)},
            "vbmeta_system": {**inventory(files["vbmeta_system"]), **avb(files["vbmeta_system"], files)},
        }

    fw = json.loads(args.firmware_evidence.read_text())
    ota = fw["ota_images"]
    for slot in "ab":
        for part in ("vbmeta", "vbmeta_system"):
            raw = args.backup_dir / f"{part}_{slot}.img"
            slots[slot][part]["matches_lineage_ota_prefix"] = hash_file(raw, ota[part]["size"]).hexdigest() == ota[part]["sha256"]
        chain = next(row for row in slots[slot]["vbmeta"]["descriptors"]
                     if row["type"] == "chain" and row["partition"] == "vbmeta_system")
        chain["matches_captured_secondary_key"] = chain["key_sha256"] == slots[slot]["vbmeta_system"]["embedded_key_sha256"]
    for part in ("boot", "vendor_boot", "dtbo"):
        for slot in "ab":
            slots[slot][part]["matches_lineage_ota_full_image"] = (
                {key: slots[slot][part][key] for key in ("size", "sha256")} == ota[part]
            )

    live_dtb = fdt_props(args.live_dtb.read_bytes()) if args.live_dtb else {}
    kernel_cmdline = re.search(r'^CONFIG_CMDLINE="(.*)"$', args.kernel_config.read_text(), re.MULTILINE)[1]
    return {
        "contract_version": 1,
        "device": "marble",
        "kernel_release": "5.10.245-gki-g992742f9cdcc",
        "source_profile": "lineage-22.2-20251007-marble",
        "release_flash_authorized": False,
        "validated_universal_flash_set": None,
        "recovery_preflight": {
            "target": "Unlocked marble with a qualified, rollback-compatible bootloader/TEE chain",
            "on_unqualified_or_missing_identity": "abort before writing",
            "slot_policy": "Qualify the selected boot slot separately from the physical firmware slot. Existing runners select firmware from B regardless of the boot slot. Preserve the recovery/fallback slot until qualified.",
            "candidate_minimum_for_qualification": {
                "boot": {"action": "write candidate to selected slot after preflight", "source": "matched Sailfish kernel/ramdisk"},
                "vendor_boot": {"action": "require exact known Lineage image or qualify writing it to the selected slot", **ota["vendor_boot"]},
                "dtbo": {"action": "require exact known Lineage image or qualify writing it to the selected slot", **ota["dtbo"]},
                "vbmeta": {"action": "require proven unlocked ABL policy for custom boot, with approved per-slot AVB handling",
                           "reason": "Stock flags=0 enforce descriptors in the verification path. The unsigned candidate differs. Captured Lineage flags=3 do not prove every ABL accepts the candidate or prevents rollback."},
                "modem": {"action": "require known or separately qualified firmware on the actual loaded slot and B mount",
                          "mount": "firmware_mnt", **ota["modem"]},
                "bluetooth": {"action": "require known or separately qualified firmware on B", "mount": "bt_firmware", **ota["bluetooth"]},
                "dsp": {"action": "require known or separately qualified firmware on B and validate actual DSP load source",
                        "mount": "dsp", **ota["dsp"]},
            },
            "preflight_verify_only": {
                "tz": {**ota["tz"], "reason": "Secure monitor/QTEE services and PAS authenticate the relevant TAs or subsystem firmware. Exact cross-version compatibility has not been proven."},
                "keymaster": {**ota["keymaster"], "reason": "KeyMint/Gatekeeper and existing keys cross the TEE/RPMB boundary. No evidence justifies a standalone downgrade or rewrite."},
                "vbmeta_system": {"reason": "Android chained logical AVB metadata. Phase 1A independently verifies HAL files. Preserve unless a tested boot-policy transaction explicitly requires updating the chain."},
            },
            "never_blind_flash": ["xbl", "xbl_config", "xbl_ramdump", "abl", "aop", "aop_config", "devcfg",
                                  "hyp", "qupfw", "uefi", "uefisecapp", "tz", "keymaster", "modemst1",
                                  "modemst2", "fsg", "fsc", "persist", "rpmb", "ssd", "super"],
            "remaining_release_evidence": [
                "Genuine matching CN slot-A vendor_boot/dtbo/boot preimages for comparison or an independently qualified Lineage boot-stack installation.",
                "Recovery commissioning on each supported ABL/TEE/rollback profile, persistent slot boot and rollback/rescue path.",
                "On-board modem/DSP/PAS/SMC/Goodix/KeyMint behavior and physical loaded-slot provenance under the chosen compatible firmware tuple."
            ]
        },
        "slot_comparison": {
            "equal_captured_images": [part for part in PARTS if slots["a"][part]["sha256"] == slots["b"][part]["sha256"]],
            "slots": slots,
            "candidate_boot": boot(args.candidate_boot, {}),
            "cmdline_provenance": {"kernel_config_cmdline": kernel_cmdline, "archived_live_fdt": live_dtb,
                                   "fingerprint_source": "captured vendor_boot v4 cmdline; captured in live FDT bootargs",
                                   "governor_source": "captured DTB /chosen/bootargs and archived live FDT, not the candidate boot header or CONFIG_CMDLINE"}
        },
        "firmware": fw,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(required=True, dest="operation")
    collect = sub.add_parser("collect-firmware", help="Collect the read-only Lima OTA firmware and partition evidence")
    collect.add_argument("--ota-dir", required=True, type=Path)
    collect.add_argument("--ota-zip", required=True, type=Path)
    collect.add_argument("--image-dir", required=True, action="append", type=Path)
    collect.add_argument("--reference-radio-dir", type=Path)
    collect.add_argument("--bluetooth-dir", type=Path)
    collect.add_argument("--repo-dir", required=True, type=Path)
    audit = sub.add_parser("compare", help="Audit archived boot-chain images and generate the Recovery contract")
    audit.add_argument("--backup-dir", required=True, type=Path)
    audit.add_argument("--candidate-boot", required=True, type=Path)
    audit.add_argument("--kernel-config", required=True, type=Path)
    audit.add_argument("--live-dtb", type=Path)
    audit.add_argument("--firmware-evidence", required=True, type=Path)
    for command in (collect, audit):
        command.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    try:
        result = firmware(args) if args.operation == "collect-firmware" else compare(args)
        # Exclusive create keeps accidental output/input overlap from overwriting evidence.
        with args.output.open("x") as stream:
            json.dump(result, stream, sort_keys=True, indent=2)
            stream.write("\n")
    except (OSError, ValueError, KeyError, struct.error, subprocess.CalledProcessError) as error:
        sys.exit(f"firmware contract: {error}")


if __name__ == "__main__":
    main()
