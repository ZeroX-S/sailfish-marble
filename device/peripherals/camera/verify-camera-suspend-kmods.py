#!/usr/bin/env python3
"""Offline ABI, CRC, depmod and CFI gate for the Marble Wave 4 kernel delta."""

from collections import Counter
from pathlib import Path
import hashlib
import shutil
import struct
import subprocess
import sys

BUILD = Path("/var/lib/marble-hadk/build-camera-suspend")
PACK = BUILD / "camera"
MODULES = PACK / "modules"
RELEASE = "5.10.245-gki-g992742f9cdcc"
BASE = Path("/var/lib/marble-hadk/build-modem-gnss/combined/lib/modules") / RELEASE
KERNEL = Path("/var/lib/marble-hadk/marble-core-pidns")
EFFECTIVE_BASE = Path("/var/lib/marble-hadk/build-modem-gnss/effective.symvers")
SOURCES = BUILD / "camera-work"
VERIFY_ROOT = BUILD / "verify-root"
EXPECTED = {
    "camera.ko",
    "camcc-waipio.ko",
    "qcom-i2c-pmic.ko",
    "qcom_pm8008-regulator.ko",
    "wl2866d_ldo.ko",
    "qcom_ipc_lite.ko",
    "synx-driver.ko",
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def cfi(path):
    blob = path.read_bytes()
    require(blob[:6] == b"\x7fELF\x02\x01", f"{path}: not ELF64 little-endian")
    require(struct.unpack_from("<H", blob, 18)[0] == 183, f"{path}: not AArch64")
    shoff = struct.unpack_from("<Q", blob, 40)[0]
    entsize, count, names = struct.unpack_from("<HHH", blob, 58)
    sections = [
        struct.unpack_from("<IIQQQQIIQQ", blob, shoff + i * entsize)
        for i in range(count)
    ]

    def data(section):
        return blob[section[4] : section[4] + section[5]]

    def string(table, index):
        return table[index : table.index(b"\0", index)].decode()

    string_section = data(sections[names])
    by_name = {
        string(string_section, section[0]): index
        for index, section in enumerate(sections)
    }
    text_index = by_name[".text"]
    symtab = sections[by_name[".symtab"]]
    symbols = list(struct.iter_unpack("<IBBHQQ", data(symtab)))
    strings = data(sections[symtab[6]])
    named = {string(strings, symbol[0]): symbol for symbol in symbols}
    require(
        "__cfi_jt_start" in named
        and "__cfi_jt_end" in named
        and "__cfi_check" in named,
        f"{path}: missing CFI metadata",
    )
    start, end = (named[name][4] for name in ("__cfi_jt_start", "__cfi_jt_end"))
    checker = named["__cfi_check"]
    require(
        checker[3] == text_index
        and checker[4] == 0
        and sections[text_index][8] >= 4096,
        f"{path}: invalid CFI checker",
    )
    require(start <= end <= sections[text_index][5], f"{path}: invalid jump table bounds")
    entries = set()
    code = data(sections[text_index])
    for address in range((start + 7) & ~7, end, 8):
        bti, branch = struct.unpack_from("<II", code, address)
        require(
            bti == 0xD503245F and branch & 0xFC000000 == 0x14000000,
            f"{path}: invalid BTI/B jump-table entry at {address:#x}",
        )
        entries.add(address)

    branch_aliases = 0
    for name, _, _, section_index, value, _ in symbols:
        if string(strings, name).endswith(".cfi_jt"):
            require(section_index == text_index, f"{path}: CFI alias is outside .text")
            if value in entries:
                continue
            # LTO may emit a local function alias on the B instruction in a
            # BTI/B entry. Such aliases are valid only when no pointer
            # relocation targets the interior address; all indirect targets
            # are checked below and must point at the BTI word.
            require(
                value >= 4 and value - 4 in entries,
                f"{path}: {string(strings, name)} is not a BTI/B entry or branch alias",
            )
            branch_aliases += 1

    references = checks = 0
    for section in sections:
        if section[1] != 4 or not (sections[section[7]][2] & 2):
            continue
        for offset, info, addend in struct.iter_unpack("<QQq", data(section)):
            symbol = symbols[info >> 32]
            address = symbol[4] + addend
            if symbol[3] != text_index or not start <= address < end:
                continue
            if info & 0xFFFFFFFF not in (257, 261, 275, 277):
                continue
            require(
                address in entries,
                f"{path}: relocation {offset:#x} targets CFI interior {address:#x}",
            )
            references += 1
            checks += section[7] == text_index and offset < checker[5]
    require(
        (entries and references and checks)
        or (start == end and not entries and references == 0 and checks == 0),
        f"{path}: incomplete CFI jump-table evidence",
    )
    return len(entries), references, checks, branch_aliases


def add_symvers(table, path):
    for line in path.read_text().splitlines():
        fields = line.split()
        if len(fields) < 2:
            continue
        crc, symbol = int(fields[0], 16), fields[1]
        require(symbol not in table or table[symbol][0] == crc, f"conflicting CRC for {symbol}")
        table.setdefault(symbol, (crc, line))


def main():
    require(PACK.joinpath("kernel.release").read_text().strip() == RELEASE, "kernel release drift")
    require(EFFECTIVE_BASE.is_file(), "missing P3 effective.symvers")
    expected_files = sorted(MODULES.glob("*.ko"))
    require({path.name for path in expected_files} == EXPECTED, "camera module inventory drift")
    baseline_files = sorted(BASE.rglob("*.ko"))
    require(len(baseline_files) == 226, f"expected 226 baseline modules, found {len(baseline_files)}")

    build_inputs = (BUILD / "camera-work/build-inputs.txt").read_text()
    require("CONFIG_LTO_CLANG_THIN= (explicit make variable)" in build_inputs, "missing LTO override record")
    command_files = [
        path
        for root in (SOURCES / "camera-src", SOURCES / "supplier-src")
        for path in root.rglob(".*.o.cmd")
    ]
    commands = [path.read_text().splitlines()[0] for path in command_files]
    compile_commands = [
        command
        for command in commands
        if "clang" in command and " -c -o " in command and ".mod.o " not in command
    ]
    require(compile_commands, "no captured LLVM compile commands")
    require(
        all(" -flto " in command and " -fsanitize=cfi " in command and "-flto=thin" not in command
            for command in compile_commands),
        "LTO/CFI flags are not full-LTO CFI on every module compile",
    )

    effective = {}
    add_symvers(effective, EFFECTIVE_BASE)
    add_symvers(effective, KERNEL / "Module.symvers")
    for path in [SOURCES / "camera-src/Module.symvers"] + list(
        (SOURCES / "supplier-src").rglob("Module.symvers")
    ):
        add_symvers(effective, path)
    effective_path = BUILD / "effective.symvers"
    effective_path.write_text(
        "".join(effective[symbol][1] + "\n" for symbol in sorted(effective))
    )

    cfi_totals = Counter()
    versioned_imports = 0
    internal_names = set()
    for path in expected_files:
        name = output("modinfo", "-F", "name", str(path)).replace("-", "_")
        require(name not in internal_names, f"duplicate internal module name: {name}")
        internal_names.add(name)
        vermagic = output("modinfo", "-F", "vermagic", str(path))
        require(
            vermagic == f"{RELEASE} SMP preempt mod_unload modversions aarch64",
            f"{path.name}: vermagic mismatch: {vermagic}",
        )
        imports = output("modprobe", "--show-modversions", str(path)).splitlines()
        require(imports, f"{path.name}: no versioned imports")
        for item in imports:
            crc_text, symbol = item.split()
            require(
                effective.get(symbol, (None, None))[0] == int(crc_text, 16),
                f"{path.name}: CRC mismatch for {symbol} ({crc_text})",
            )
        versioned_imports += len(imports)
        for key, value in zip(
            ("entries", "relocations", "type-check bases", "branch aliases"), cfi(path)
        ):
            cfi_totals[key] += value

    if VERIFY_ROOT.exists():
        for child in VERIFY_ROOT.iterdir():
            if child.is_dir() and not child.is_symlink():
                shutil.rmtree(child)
            else:
                child.unlink()
    tree = VERIFY_ROOT / "lib/modules" / RELEASE
    tree.mkdir(parents=True)
    for source in baseline_files:
        relative = source.relative_to(BASE)
        target = tree / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.symlink_to(source)
    for metadata in ("modules.order", "modules.builtin", "modules.builtin.modinfo"):
        source = BASE / metadata
        if source.is_file():
            shutil.copy2(source, tree / metadata)
    extra = tree / "extra/marble"
    extra.mkdir(parents=True, exist_ok=True)
    for source in expected_files:
        (extra / source.name).symlink_to(source)
    order = tree / "modules.order"
    if order.exists():
        with order.open("a") as stream:
            for source in expected_files:
                stream.write(f"extra/marble/{source.name}\n")
    combined = list(tree.rglob("*.ko"))
    require(len(combined) == 233, f"combined module count is {len(combined)}, expected 233")

    results = []
    for option, table_path in (
        ("-F", KERNEL / "System.map"),
        ("-E", effective_path),
    ):
        result = subprocess.run(
            ["depmod", "-b", str(VERIFY_ROOT), "-a", "-e", option, str(table_path), RELEASE],
            text=True,
            capture_output=True,
        )
        require(
            result.returncode == 0 and not (result.stdout + result.stderr).strip(),
            f"depmod {option} diagnostics: {(result.stdout + result.stderr).strip()}",
        )
        results.append(option)
    for path in expected_files:
        depends = output(
            "modprobe", "-d", str(VERIFY_ROOT), "-S", RELEASE, "--show-depends", path.stem
        )
        require(path.name in depends, f"depmod did not index {path.name}")

    print(f"camera_kmods=ready|baseline=226|candidate=7|combined={len(combined)}")
    print(f"lto=full|cfi=full|compile_commands={len(compile_commands)}")
    print(f"abi=exact-vermagic|crc_mismatches=0|versioned_imports={versioned_imports}")
    print(f"depmod=clean|modes={','.join(results)}")
    print(
        "cfi=mismatches:0|"
        + "|".join(f"{key.replace(' ', '_')}={value}" for key, value in cfi_totals.items())
    )
    for path in expected_files:
        print(f"module={path.name}|sha256={sha(path)}")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"camera_kmods=blocked|reason={error}", file=sys.stderr)
        raise
