#!/usr/bin/env python3
"""Validate the orientation and container structure of recovered guest files."""
import struct
import sys
from pathlib import Path


def photo(path: Path, orientation: int) -> None:
    data = path.read_bytes()
    assert data.startswith(b"\xff\xd8") and data.endswith(b"\xff\xd9"), path
    offset = 2
    size = None
    tag = None
    while offset + 4 <= len(data):
        marker = data[offset : offset + 2]
        if marker == b"\xff\xda":
            break
        assert marker[0] == 0xFF, path
        length = struct.unpack_from(">H", data, offset + 2)[0]
        assert length >= 2 and offset + 2 + length <= len(data), path
        body = data[offset + 4 : offset + 2 + length]
        if marker in (b"\xff\xc0", b"\xff\xc2"):
            height, width = struct.unpack_from(">HH", body, 1)
            size = (width, height)
        elif marker == b"\xff\xe1" and body.startswith(b"Exif\0\0"):
            tiff = body[6:]
            order = {"II": "<", "MM": ">"}[tiff[:2].decode("ascii")]
            directory = struct.unpack_from(order + "I", tiff, 4)[0]
            count = struct.unpack_from(order + "H", tiff, directory)[0]
            for entry in range(count):
                start = directory + 2 + 12 * entry
                key, kind, values = struct.unpack_from(order + "HHI", tiff, start)
                if key == 274 and kind == 3 and values == 1:
                    tag = struct.unpack_from(order + "H", tiff, start + 8)[0]
                    break
        offset += length + 2
    assert size == (1920, 1440), (path, size)
    assert tag == orientation, (path, tag, orientation)
    print(f"jpeg={path.name}|size={size[0]}x{size[1]}|exif_orientation={tag}")


def movie(path: Path) -> None:
    data = path.read_bytes()
    offset = 0
    boxes = []
    while offset + 8 <= len(data):
        size, tag = struct.unpack_from(">I4s", data, offset)
        header = 8
        if size == 1:
            size = struct.unpack_from(">Q", data, offset + 8)[0]
            header = 16
        assert header <= size <= len(data) - offset, (path, tag, size)
        boxes.append(tag)
        offset += size
    assert offset == len(data) and {b"ftyp", b"moov", b"mdat"} <= set(boxes), (path, boxes)
    print(f"mp4={path.name}|bytes={len(data)}|atoms={','.join(tag.decode() for tag in boxes)}")


if __name__ == "__main__":
    evidence = Path(sys.argv[1])
    photo(evidence / "rear-still.jpg", 6)
    photo(evidence / "front-still.jpg", 8)
    photo(evidence / "rear-flash.jpg", 6)
    movie(evidence / "recording.mp4")
    movie(evidence / "recording-openh264.mp4")
    if (evidence / "rear-landscape.jpg").exists():
        # This virtual display supplies the left-landscape orientation.
        photo(evidence / "rear-landscape.jpg", 1)
        photo(evidence / "front-landscape.jpg", 1)
