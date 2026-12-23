#!/usr/bin/env python3
"""The Qt 5 evdev QDataStream map contains only Marble's two volume keys."""
from pathlib import Path
import struct, sys
data = struct.pack('>4I', 0x514d4150,1,2,0)
for scan, key in [(114,0x01000070), (115,0x01000072)]:
    data += struct.pack('>HHIBBH',scan,0xffff,key,0,0,0)
assert len(data)==40
Path(sys.argv[1]).write_bytes(data)
