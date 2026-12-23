#!/usr/bin/env python3
"""Read lane and output PLL settings from the verified Marble CamX module."""

import argparse
import hashlib
from pathlib import Path
import struct


MODULE_SHA256 = "37b9446f5076cacec9a040eece7e30ee0bdabe2d2966b5a6d30b38fdb2c09122"
BOARD_XCLK_HZ = 19_200_000
SYMBOL = struct.Struct("<I32s5I")
REGISTER = struct.Struct("<10I")
POWER_SETTING = struct.Struct("<3I")
POWER_CONTROL = {0: "mclk", 1: "avana", 2: "digital", 3: "io", 8: "reset"}
MODE_REGISTERS = {
    0x0112, 0x0113, 0x0114, 0x030D, 0x030E, 0x030F,
    0x034C, 0x034D, 0x034E, 0x034F,
}


def module_sections(blob):
    if not blob.startswith(b"QTI Chromatix Header\0"):
        raise ValueError("unexpected Chromatix header")
    offset, count = struct.unpack_from("<II", blob, 0xA0)
    if count != 3:
        raise ValueError("unexpected section count")
    sections = {}
    for index in range(count):
        kind, start, size = struct.unpack_from("<III", blob, offset + 12 * index)
        if start + size > len(blob):
            raise ValueError("section exceeds module size")
        sections[kind] = memoryview(blob)[start:start + size]
    return sections


def module_symbols(sections):
    values = sections[1]
    symbols = {}
    for index, name, _, _, _, offset, size in SYMBOL.iter_unpack(sections[0]):
        if offset + size > len(values):
            raise ValueError("symbol value exceeds data section")
        label = name.split(b"\0", 1)[0].decode("ascii")
        symbols[index] = (label, values[offset:offset + size])
    return symbols


def mode_tables(blob, symbols):
    modes = []
    # These register tables begin at offset 20 modulo their 40-byte stride.
    # The word after the address is the count. The next word is a symbol ID.
    for offset in range(20, len(blob) - REGISTER.size + 1, REGISTER.size):
        address, count, symbol, addr_type, data_type, op, delays, delay, _, mask = (
            REGISTER.unpack_from(blob, offset)
        )
        if address not in MODE_REGISTERS:
            continue
        if (count, addr_type, data_type, op, delays) != (1, 2, 1, 0, 1):
            continue
        if delay != symbol + 1 or mask != delay + 1:
            continue
        label, data = symbols[symbol]
        if label != "registerData" or len(data) != 4:
            raise ValueError(f"invalid register value reference for {address:#06x}")
        if address == 0x0112:
            modes.append({})
        if modes:
            modes[-1][address] = int.from_bytes(data, "little")
    if not modes or any(mode.keys() != MODE_REGISTERS for mode in modes):
        raise ValueError("incomplete resolution register tables")
    return modes


def power_sequences(symbols):
    # These symbol IDs belong to the sensor, ahead of the flash and EEPROM blocks.
    for direction, symbol in (("up", 9), ("down", 10)):
        label, data = symbols[symbol]
        if label != "powerSetting" or not data:
            raise ValueError("missing sensor power settings")
        for step, (control, value, delay_ms) in enumerate(POWER_SETTING.iter_unpack(data), 1):
            yield (
                f"power={direction}|step={step}|control={POWER_CONTROL[control]}"
                f"|value={value}|delay_ms={delay_ms}"
            )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("module", type=Path)
    args = parser.parse_args()
    blob = args.module.read_bytes()
    digest = hashlib.sha256(blob).hexdigest()
    if digest != MODULE_SHA256:
        parser.error("expected the verified Marble Ofilm IMX355 module")
    try:
        symbols = module_symbols(module_sections(blob))
        assignments = [
            int.from_bytes(data, "little")
            for label, data in symbols.values() if label == "laneAssign" and len(data) == 2
        ]
        if len(assignments) != 1:
            raise ValueError("expected one lane assignment")
        modes = mode_tables(blob, symbols)
        power = list(power_sequences(symbols))
        print(f"module_sha256={digest}")
        print(f"lane_assignment={assignments[0]:#06x}|source=chromatix-symbol")
        for index, mode in enumerate(modes, 1):
            lanes = {0x01: 2, 0x03: 4}[mode[0x0114]]
            width = (mode[0x034C] << 8) | mode[0x034D]
            height = (mode[0x034E] << 8) | mode[0x034F]
            multiplier = (mode[0x030E] << 8) | mode[0x030F]
            predivider = mode[0x030D]
            frequency = (BOARD_XCLK_HZ * multiplier) // (2 * predivider)
            print(
                f"mode={index}|size={width}x{height}|lanes={lanes}"
                f"|lane_register={mode[0x0114]:#04x}|bits={mode[0x0112]}/{mode[0x0113]}"
                f"|op_mul={multiplier}|op_prediv={predivider}"
                f"|board_xclk_hz={BOARD_XCLK_HZ}|link_hz={frequency}"
            )
        for step in power:
            print(step)
    except (KeyError, ValueError, ZeroDivisionError, struct.error) as error:
        parser.error(f"invalid module metadata: {error}")


if __name__ == "__main__":
    main()
