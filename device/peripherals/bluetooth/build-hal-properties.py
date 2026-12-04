#!/usr/bin/env python3
"""Build the read-only Bionic property page for the private Bluetooth HAL."""

import struct
import sys
from pathlib import Path


def property_page():
    header_size = 128
    trie_header_size = 20
    value_capacity = 92
    name = b"hwservicemanager.ready"
    value = b"true"
    page = bytearray(128 * 1024)
    next_offset = trie_header_size + value_capacity
    parent_offset = 0

    for token in name.split(b"."):
        node_offset = next_offset
        next_offset += (trie_header_size + len(token) + 4) & ~3
        struct.pack_into("<I", page, header_size + parent_offset + 16, node_offset)
        struct.pack_into("<I", page, header_size + node_offset, len(token))
        start = header_size + node_offset + trie_header_size
        page[start:start + len(token)] = token
        parent_offset = node_offset

    property_offset = next_offset
    next_offset += (4 + value_capacity + len(name) + 4) & ~3
    struct.pack_into("<I", page, header_size + parent_offset + 4, property_offset)
    offset = header_size + property_offset
    struct.pack_into("<I92s", page, offset, len(value) << 24, value)
    start = offset + 4 + value_capacity
    page[start:start + len(name)] = name
    struct.pack_into("<4I", page, 0, next_offset, 1, 0x504F5250, 0xFC6ED0AB)
    return page


if __name__ == "__main__":
    Path(sys.argv[1]).write_bytes(property_page())
