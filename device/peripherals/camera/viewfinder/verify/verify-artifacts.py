#!/usr/bin/env python3
"""Validate the HVF pixel assertions and the media recovered from its serial log."""
import hashlib
import re
import struct
import sys
from pathlib import Path


def screen(path: Path, log: str, corners: str, ratio: float) -> None:
    data = path.read_bytes()
    assert data.startswith(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"), path
    size = struct.unpack_from(">II", data, 16)
    match = re.search(
        rf"^camera_pixels={re.escape(path.stem)}\|screen=(\d+)x(\d+)\|box="
        rf"(\d+),(\d+),(\d+)x(\d+)\|aspect=[0-9.]+\|corners={corners}"
        r"\|matches=([0-9/,]+)\|result=passed$",
        log,
        re.M,
    )
    assert match, path
    width, height, x, y, canvas_width, canvas_height = map(int, match.groups()[:6])
    assert (width, height) == size and x + canvas_width <= width and y + canvas_height <= height, path
    if ratio:
        assert abs(canvas_width / canvas_height / ratio - 1) < 0.035, path
    if "1080x2400" in path.stem:
        assert size == (1080, 2400) and (canvas_width, canvas_height) == (1080, round(1080 / ratio)), path
    scores = [tuple(map(int, score.split("/"))) for score in match[7].split(",")]
    assert len(scores) == 4 and all(0 < total and 3 * total <= 4 * good <= 4 * total
                                    for good, total in scores), path
    print(match[0])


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


def verify_zoom(evidence: Path, log: str, sha256: dict) -> None:
    measurements = {}
    shutter = {}
    for level, crop in {1: "0,0,4000,3000", 2: "1000,750,2000,1500", 4: "1500,1125,1000,750"}.items():
        assert f"\nmarble_camera_zoom=applied|id=0|zoom={level:.2f}|crop={crop}\n" in log
        events = re.findall(rf"^qemu_qt_shutter=(exposed|saved)\|request=(\d+)\|zoom={level}$", log, re.M)
        assert len(events) == 2 and events[0] == ("exposed", events[1][1]) and events[1][0] == "saved", events
        shutter[level] = events[0][1]
        for kind, extension in (("preview", "png"), ("still", "jpg")):
            name = f"zoom-{level}-{kind}"
            path = evidence / f"{name}.{extension}"
            assert hashlib.sha256(path.read_bytes()).hexdigest() == sha256[path.name], path
            if kind == "preview":
                screen(path, log, "BRYG", 3 / 4)
            else:
                photo(path, 6)
            match = re.search(rf"^camera_zoom_pixels={name}\|zoom={level}\.0\|bounds=[0-9.,]+"
                              r"\|area=([0-9.]+)\|result=passed$", log, re.M)
            assert match, path
            print(match[0])
            measurements[level, kind] = float(match[1])
    assert len(set(shutter.values())) == 3, shutter
    for kind in ("preview", "still"):
        base = measurements[1, kind]
        assert 0.0007 <= base <= 0.0016, measurements
        for level in (2, 4):
            assert abs(measurements[level, kind] / base / level**2 - 1) <= 0.30, measurements

    limits = re.findall(r"qemu_qt_zoom=max\|id=([01])\|maximum=([48])\|current=1$", log, re.M)
    assert ("0", "8") in limits and ("1", "4") in limits, limits
    assert "\nqemu_zoom_software=passthrough\n" in log
    wire = re.findall(r"^fixture_zoom_wire=passed\|id=([01])\|transport=(socket|shm)"
                      r"\|handshake=(legacy|extended)\|partial=yes\|clamp=yes$", log, re.M)
    assert set(wire) == {(c, transport, mode) for c in ("0", "1")
                         for transport in ("socket", "shm") for mode in ("legacy", "extended")}, wire
    perf = {}
    for level in (2, 4):
        match = re.search(rf"^qemu_zoom_perf=passed\|zoom={level}\|fps=(\d+\.\d)"
                          r"\|frames=(\d+)\|ms=(\d+)$", log, re.M)
        assert match and 26 <= float(match[1]) <= 32 and int(match[2]) >= 120, match
        perf[level] = match[1]
        assert re.search(rf"^qemu_zoom_hal=passed\|zoom={level}\|marble_camera_frame_step=streaming"
                         r"\|id=0\|.*\|dropped=0$", log, re.M)
    video = evidence / "zoom-2-video.png"
    assert hashlib.sha256(video.read_bytes()).hexdigest() == sha256[video.name]
    screen(video, log, "RGBY", 16 / 9)
    assert re.search(r"^camera_zoom_pixels=zoom-2-video\|zoom=2\.0\|.*\|result=passed$", log, re.M)
    print(f"MARBLE_CAMERA_ZOOM_QEMU_PASS|rear_max=8.0|front_max=4.0|fps_2x={perf[2]}|fps_4x={perf[4]}"
          f"|dropped=0|preview=1x,2x,4x|jpeg=1x,2x,4x|h264=2x|imageExposed={len(shutter)}|software_zoom=off")


if __name__ == "__main__":
    evidence = Path(sys.argv[1])
    log = (evidence / "qemu-hvf.log").read_text()
    seed = (evidence / "qemu-hvf-seed.log").read_text(errors="replace")
    assert "\nqemu_capture_v3=passed\n" in log and "\nqemu_v3_rollback=passed\n" in log
    assert "\nqemu_v3_upgrade=passed|from=legacy-v3\n" in seed
    maps = re.findall(r"^qemu_video_backend=([\w-]+)\|pid=\d+\|map=.*"
                      r"/libgstmarblevideobackend\.so$", log, re.M)
    assert {"direct", "boosted", "playback", "geometry-960x1280-4x3", "geometry-720x1280-16x9",
            "geometry-1080x2400-4x3", "geometry-1080x2400-16x9"} <= set(maps), maps
    assert "\nqemu_playback_tag=rotate-90|file=recording-openh264.mp4\n" in log
    assert "\norientation_filter=passed|format=RGB32|samples=2\n" in log
    live = re.search(r"^qemu_sailjail_perf=passed\|fps=(\d+\.\d)\|frames=(\d+)\|ms=(\d+)"
                     r"\|transport=shm\|gl=R8/RG8$", log, re.M)
    assert live and float(live[1]) >= 24 and int(live[2]) >= 120 and int(live[3]) >= 3000
    fixture = dict(re.findall(r"^fixture_shm=passed\|id=([01])\|size=1920x1440\|frames=90\|ms=\d+"
                              r"\|fps=(\d+\.\d)\|slots=4\|seals=ok\|corrupt=0$", log, re.M))
    assert set(fixture) == {"0", "1"} and all(float(fps) >= 24 for fps in fixture.values()), fixture

    sha256 = dict(re.findall(r"^evidence_sha256=([\w.-]+)\|([a-f0-9]{64})$", log, re.M))
    screenshots = {
        "direct-rear": ("BRYG", 3 / 4),
        "rear-4x3": ("BRYG", 3 / 4),
        "front-4x3": ("YGBR", 3 / 4),
        "rear-return": ("BRYG", 3 / 4),
        "video-return": ("BRYG", 9 / 16),
        "rear-960x1280-4x3": ("BRYG", 3 / 4),
        "front-960x1280-4x3": ("YGBR", 3 / 4),
        "rear-720x1280-16x9": ("BRYG", 9 / 16),
        "front-720x1280-16x9": ("YGBR", 9 / 16),
        "rear-1080x2400-4x3": ("BRYG", 3 / 4),
        "front-1080x2400-4x3": ("YGBR", 3 / 4),
        "rear-1080x2400-16x9": ("BRYG", 9 / 16),
        "front-1080x2400-16x9": ("YGBR", 9 / 16),
        "playback-rotate-90": ("BRYG", 9 / 16),
    }
    photos = {"rear-still": 6, "front-still": 8, "rear-flash": 6, "rear-landscape": 1, "front-landscape": 1}
    movies = ("recording.mp4", "recording-openh264.mp4")
    for name in (*(image + ".png" for image in screenshots), *(image + ".jpg" for image in photos), *movies):
        data = (evidence / name).read_bytes()
        assert hashlib.sha256(data).hexdigest() == sha256[name], name
    for name, (corners, ratio) in screenshots.items():
        screen(evidence / (name + ".png"), log, corners, ratio)
    for name, orientation in photos.items():
        photo(evidence / (name + ".jpg"), orientation)
    for name in movies:
        movie(evidence / name)
    print(f"orientation_artifacts=passed|screenshots={len(screenshots)}|jpegs={len(photos)}|mp4s={len(movies)}")
    print(f"MARBLE_CAMERA_PERF_QEMU_PASS|rear_fps={fixture['0']}|front_fps={fixture['1']}|sailjail_fps={live[1]}"
          f"|pipeline_depth=4|transport=shm|slots=4|seals=ok|gl=R8/RG8"
          f"|screenshots={len(screenshots)}|jpegs={len(photos)}|mp4s={len(movies)}")
    verify_zoom(evidence, log, sha256)
