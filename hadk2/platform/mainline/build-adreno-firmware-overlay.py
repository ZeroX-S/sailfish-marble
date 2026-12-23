#!/usr/bin/env python3
"""Pack the verified Marble v9 Adreno firmware under mainline Linux paths."""

import argparse
import gzip
from hashlib import sha256
from io import BytesIO
from pathlib import Path
import tarfile
import tempfile


# The pinned pmaports firmware-xiaomi-marble package installs these same filenames
# and paths. Digests cover the three files exported from the known-good v9 root.
FIRMWARE = {
    "qcom/a730_sqe.fw": "e67d1829f57fc8326d806234b932dc3b78e28a9940df34c70752f17d5f38b7aa",
    "qcom/gmu_gen70000.bin": "b2d3f0e2a98fd6259ab9ffef16df63265542e6cc9a970d53d476e823d432042a",
    "qcom/sm8475/xiaomi/marble/a730_zap.mbn": "5ad74315a7923046107f16df0e639443e8c20b4ebad4a87a720f9d7165b37036",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("v9_firmware", type=Path, help="Exported Marble v9 /lib/firmware directory")
    parser.add_argument("output", type=Path, help="New firmware overlay output directory")
    args = parser.parse_args()
    if args.output.exists() or args.output.is_symlink():
        parser.error("Output already exists")

    files = {}
    for name, expected_sha in FIRMWARE.items():
        source = args.v9_firmware / Path(name).name
        data = source.read_bytes()
        if sha256(data).hexdigest() != expected_sha:
            parser.error(f"Unexpected SHA-256 for {source}")
        files["lib/firmware/" + name] = data

    with tempfile.TemporaryDirectory(prefix="marble-adreno-", dir=args.output.parent) as temporary:
        bundle = Path(temporary) / "output"
        bundle.mkdir()
        overlay = bundle / "marble-mainline-adreno-firmware.tar.gz"
        with overlay.open("wb") as stream:
            with gzip.GzipFile(filename="", mode="wb", fileobj=stream, mtime=0) as compressed:
                with tarfile.open(fileobj=compressed, mode="w") as archive:
                    for name, data in files.items():
                        member = tarfile.TarInfo(name)
                        member.size = len(data)
                        member.mode = 0o644
                        archive.addfile(member, BytesIO(data))

        (bundle / "firmware.sha256").write_text(
            "".join(f"{sha256(data).hexdigest()}  {name}\n" for name, data in files.items())
        )
        (bundle / "SHA256SUMS").write_text(
            f"{sha256(overlay.read_bytes()).hexdigest()}  {overlay.name}\n"
        )
        bundle.rename(args.output)
    print(f"marble_mainline_adreno_firmware=packed|files={len(files)}|output={args.output}")


if __name__ == "__main__":
    main()
