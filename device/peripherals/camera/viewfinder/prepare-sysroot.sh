#!/bin/sh
# Run as root in marble-hadk. Extract the pinned release RPMs into a private copy.
set -eu
work=/var/lib/marble-hadk/build-camera-viewfinder
base=/var/lib/marble-hadk
cd "$work"
mkdir -p rpms
if [ ! -d root ]; then cp -a --reflink=auto "$base/sfos-complete-bBe2dW/rootfs" root; fi
index=$base/build-camera-suspend/package-audit/jolla/primary.xml.gz
printf '%s  %s\n' b8f3a9aef77f1d254f64ce8c97b2686e10175300acf334989515349c5e0c7e4d "$index" | sha256sum -c -
gzip -dc "$index" > primary.xml
for name in "$@"; do
    awk -v name="$name" '
      /<name>/ { want = index($0,"<name>" name "</name>") > 0 }
      want && /<arch>/ { arch = $0 ~ />(aarch64|noarch)</ }
      want && /<checksum type="sha256"/ { hash=$0; sub(/^.*">/,"",hash); sub(/<.*/,"",hash) }
      want && arch && /<location href=/ { split($0,p,"\""); print hash, p[2]; exit }
    ' primary.xml > rpm-record
    read -r hash path < rpm-record
    file=rpms/${path##*/}
    if [ ! -f "$file" ]; then
        curl --connect-timeout 10 --max-time 90 --retry 2 -fsSL "https://releases.jolla.com/releases/5.3.0.22/jolla/aarch64/$path" -o "$file.part"
        mv "$file.part" "$file"
    fi
    printf '%s  %s\n' "$hash" "$file" | sha256sum -c -
    chroot root /usr/bin/rpm2cpio < "$file" > contents.cpio
    (cd root && cpio -idmu --quiet --no-absolute-filenames < ../contents.cpio)
done
