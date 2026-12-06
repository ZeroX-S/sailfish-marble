#!/usr/bin/env python3
"""Read the compiled marble.xml camera table from the pinned OTA's CHI library.

Requires Python Unicorn. This executes the table constructor in emulated
memory with bounded allocator and standard-library stubs. It never loads
the vendor library into a process or initializes a sensor.
"""
import hashlib
import math
import re
import struct
import sys
from pathlib import Path
from subprocess import check_output

from unicorn import UC_ARCH_ARM64, UC_HOOK_CODE, UC_MODE_ARM, Uc
from unicorn.arm64_const import (
    UC_ARM64_REG_LR,
    UC_ARM64_REG_PC,
    UC_ARM64_REG_SP,
    UC_ARM64_REG_TPIDR_EL0,
    UC_ARM64_REG_X0,
    UC_ARM64_REG_X1,
    UC_ARM64_REG_X2,
)

blob = Path(sys.argv[1]).read_bytes()
digest = hashlib.sha256(blob).hexdigest()
expected = "c4b3528b685dddd549da2fa608b739a6da27c8c4ce5d5d9a4eaea70c6d38c8b1"
if digest != expected:
    raise SystemExit(f"These table offsets require SHA256 {expected}; received {digest}")

emu = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
emu.mem_map(0x1000, 0x600000)
emu.mem_map(0x18000000, 0x100000)
emu.mem_map(0x20000000, 0x1000000)
phoff = struct.unpack_from("<Q", blob, 32)[0]
phentsize, phnum = struct.unpack_from("<HH", blob, 54)
for index in range(phnum):
    kind, _, offset, address, _, size, _, _ = struct.unpack_from("<II6Q", blob, phoff + phentsize * index)
    if kind != 1 or not size:
        continue
    skip = max(0, 0x1000 - address)
    emu.mem_write(address + skip, blob[offset + skip : offset + size])

heap = 0x20000000


def library_call(uc, address, size, symbol):
    global heap
    x0, x1, x2 = (uc.reg_read(reg) for reg in (UC_ARM64_REG_X0, UC_ARM64_REG_X1, UC_ARM64_REG_X2))
    result = 0
    if symbol == "calloc":
        result = heap
        heap += (max(1, x0 * x1) + 15) & ~15
        if heap > 0x21000000:
            raise MemoryError("emulation arena exhausted")
    elif symbol == "memcmp":
        left, right = (uc.mem_read(ptr, x2) for ptr in (x0, x1))
        result = ((left > right) - (left < right)) & 0xFFFFFFFF
    elif symbol in ("memcpy", "stringcopy"):
        count = x2 if symbol == "memcpy" else 24
        if count:
            uc.mem_write(x0, bytes(uc.mem_read(x1, count)))
        result = x0
    elif symbol == "next_prime":
        result = max(2, x0)
        while any(not result % divisor for divisor in range(2, math.isqrt(result) + 1)):
            result += 1
    uc.reg_write(UC_ARM64_REG_X0, result)
    uc.reg_write(UC_ARM64_REG_PC, uc.reg_read(UC_ARM64_REG_LR))


# Addresses from this OTA's aarch64 PLT and _GLOBAL__sub_I_chimcxcameraconfig.cpp.
for addr, symbol in {
    0x45D810: "calloc",
    0x45D820: "atexit",
    0x45D830: "memcpy",
    0x45D860: "stringcopy",
    0x45EBC0: "memcmp",
}.items():
    emu.hook_add(UC_HOOK_CODE, library_call, symbol, addr, addr)
# Remaining PLT entries used by the constructor are read from the pinned ELF.
disassembly = check_output(
    ["objdump", "-d", "--start-address=0x204428", "--stop-address=0x20c6d8", sys.argv[1]], text=True
)
for name, symbol in (("free", "free"), ("_ZNSt3__112__next_primeEm", "next_prime")):
    match = re.search(r"\bbl\s+([0-9a-f]+) <" + name + r"@plt>", disassembly)
    addr = int(match[1], 16)
    emu.hook_add(UC_HOOK_CODE, library_call, symbol, addr, addr)

emu.reg_write(UC_ARM64_REG_TPIDR_EL0, 0x18000000)
emu.reg_write(UC_ARM64_REG_SP, 0x180FF000)
emu.reg_write(UC_ARM64_REG_LR, 0x17400000)
emu.emu_start(0x20C6D8, 0x17400000, count=5_000_000)
assert emu.reg_read(UC_ARM64_REG_PC) == 0x17400000, "constructor did not finish"


def address(ptr):
    return struct.unpack("<Q", emu.mem_read(ptr, 8))[0]


def string(ptr):
    return bytes(emu.mem_read(ptr, 100)).split(b"\0", 1)[0].decode("ascii")


# The constructor copies parallel name and camera-vector pointer arrays.
slot = next(i for i in range(36) if string(address(0x46E438 + i * 8)) == "marble.xml")
vector = address(0x46E558 + slot * 8)
begin, end = address(vector), address(vector + 8)
assert end - begin == 7 * 0x48
rows = []
for record in range(begin, end, 0x48):
    role = string(address(record))
    camera_id = struct.unpack("<I", emu.mem_read(record + 8, 4))[0]
    members = range(address(record + 0x18), address(record + 0x20), 0x20)
    rows.append((camera_id, role, ",".join(string(address(member)) for member in members)))
assert sorted(camera_id for camera_id, _, _ in rows) == list(range(7))
print(f"compiled_camx_table=marble.xml|elf_sha256={digest}|table_index={slot}|entries={len(rows)}")
for camera_id, role, members in sorted(rows):
    print(f"configured_camx_id={camera_id}|role={role}|physical={members}")
