#!/usr/bin/env python3
"""Prepare a private copy of Marble's SDE library for a Halium RAM boot."""

import argparse
import hashlib
import struct
from pathlib import Path


STOCK_SHA256 = "79c8ae0e19b884743f66d027500cff07a4bdd5e21ff3cd7176e08492fd1c4c57"
ERROR_BRANCH = 0x52AE4
RETRY_TARGET = 0x52A3C
ADVANCE_TARGET = 0x52A38


def branch(address: int, target: int) -> bytes:
    offset = (target - address) // 4
    return struct.pack("<I", 0x14000000 | (offset & 0x03FFFFFF))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stock", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    image = bytearray(args.stock.read_bytes())
    if hashlib.sha256(image).hexdigest() != STOCK_SHA256:
        parser.error("unrecognized Marble libsdedrm.so")

    # The DPPS error path logs the failed property, then repeats the same
    # entry. Continue at the existing iterator advance after the error.
    instruction = slice(ERROR_BRANCH, ERROR_BRANCH + 4)
    if image[instruction] != branch(ERROR_BRANCH, RETRY_TARGET):
        parser.error("unexpected DPPS error branch")
    image[instruction] = branch(ERROR_BRANCH, ADVANCE_TARGET)

    with args.output.open("xb") as output:
        output.write(image)
    print(f"marble_sde_dpps_fix=ready|sha256={hashlib.sha256(image).hexdigest()}")


if __name__ == "__main__":
    main()
