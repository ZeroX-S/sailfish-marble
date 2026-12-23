#!/bin/bash
set -euo pipefail
mkdir qt old
for f in qt-inputs/*.rpm; do
    rpm2cpio "$f" | (cd qt && cpio -idm --quiet --no-absolute-filenames)
done
rpm2cpio baseline/*cover-alpha*.rpm | (cd old && cpio -idm --quiet --no-absolute-filenames)
old=old/usr/lib64/qt5/plugins/generic/libmarblecoveralpha.so
LD_LIBRARY_PATH=qt/usr/lib64 qt/usr/lib64/qt5/bin/moc -v
(cd source && nice -n 15 make -j1)
cp source/libmarblecoveralpha.so ./
strip --strip-unneeded libmarblecoveralpha.so
mkdir inspection
for variant in old new; do
    f=$old
    [ "$variant" = old ] || f=libmarblecoveralpha.so
    readelf -h -d -V "$f" > "inspection/cover-alpha-$variant.readelf"
    nm -D "$f" > "inspection/cover-alpha-$variant.nm"
    strings "$f" > "inspection/cover-alpha-$variant.strings"
    python3 - "$f" > "inspection/cover-alpha-$variant.qtmetadata" <<'PY'
import pathlib, sys
data = pathlib.Path(sys.argv[1]).read_bytes()
pos = data.index(b'QTMETADATA')
assert data[pos + 12:pos + 16] == b'qbjs'
size = int.from_bytes(data[pos + 20:pos + 24], 'little')
metadata = data[pos:pos + 20 + size]
for field in (b'org.qt-project.Qt.QGenericPluginFactoryInterface', b'MarbleCoverAlphaPlugin', b'marblecoveralpha'):
    assert field in metadata, field
print(metadata.hex(' '))
PY
done
diff -u <(grep -E 'NEEDED|SONAME' inspection/cover-alpha-old.readelf) \
        <(grep -E 'NEEDED|SONAME' inspection/cover-alpha-new.readelf)
diff -u inspection/cover-alpha-{old,new}.qtmetadata
