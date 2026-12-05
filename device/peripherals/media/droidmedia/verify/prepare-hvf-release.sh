#!/bin/sh
# Assemble a disposable acceptance image in Lima. Leave the camera build tree alone.
set -eu
base=/var/lib/marble-hadk
work=$base/build-droidmedia-v1
source=$work/device/peripherals/media/droidmedia/verify
prepared=$work/hvf-codec-root
camera=$base/build-camera-viewfinder/root
root=$(mktemp -d "$work/release-root.XXXXXX")
cp -a --reflink=auto "$camera/." "$root/"
mkdir -p "$root/worker9a/rpms"
install -m 644 "$work/native-codec/worker9a-mock-harbour-silisili-1-1.noarch.rpm" \
    "$work/native-codec/marble-droidmedia-0.20260902.0-1.aarch64.rpm" \
    "$work/native-codec/gstreamer1.0-droid-0.20260928.0-1.marble1.aarch64.rpm" "$root/worker9a/rpms/"
install -m 644 "$prepared/worker9a/graphics.sha256" "$prepared/worker9a/graphics-links.txt" \
    "$prepared/worker9a/h264.mp4" "$prepared/worker9a/vp9.mp4" "$root/worker9a/"
install -m 755 "$prepared/worker9a/mock-broker" "$prepared/worker9a/mock-broker-test" "$root/worker9a/"
install -m 755 "$prepared/usr/bin/worker9a-codec-test" "$prepared/usr/bin/ffprobe" \
    "$prepared/usr/bin/ffmpeg" "$root/usr/bin/"
install -m 644 "$source/worker9a-codec-test.desktop" "$root/usr/share/applications/"
install -m 755 "$source/guest-codec.sh" "$root/worker9a/guest-codec"

# Check the codecs after prewarm, preview and JPEG capture, in the same boot.
grep -qx 'step=rollback' "$root/qemu-check"
sed '/^step=rollback$/i\
step=codec-coexistence\
/worker9a/guest-codec check\
/worker9a/guest-codec rollback
' "$root/qemu-check" > "$root/qemu-check-camera"
chmod 755 "$root/qemu-check-camera"
cat > "$root/qemu-check" <<'WRAPPER'
#!/bin/sh
set -eu
if grep -qw marble.seed /proc/cmdline; then
    /worker9a/guest-codec seed
else
    systemctl is-enabled --quiet marble-droidmedia-codec.socket
    systemctl start marble-droidmedia-codec.socket
    systemctl is-active --quiet marble-droidmedia-codec.socket
    printf 'camera_v2_codec_packages_present=passed|boot_id=%s\n' "$(cat /proc/sys/kernel/random/boot_id)"
fi
exec /qemu-check-camera
WRAPPER
(cd "$root" && sha256sum --check --status worker9a/graphics.sha256)
image=$(mktemp "$work/hvf-release.XXXXXX")
truncate -s 2400M "$image"
mkfs.ext4 -q -F -d "$root" "$image"
chmod 644 "$image"
mv "$image" "$work/hvf-release.img"
printf 'hvf_release_root=%s\n' "$root"
