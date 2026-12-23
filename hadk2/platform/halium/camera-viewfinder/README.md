# Marble camera viewfinder 56.9.7

This is the NV21 Qt Quick video backend used by the normal stock Camera app on
Sailfish 5.3.0.26 / Linux 7.2.8. It validates stream generations, freezes only
already-uploaded GPU textures while a replacement stream starts, releases CPU
GStreamer buffer references, waits a bounded 180 ms for initial exposure frames, then blends over 140 ms. A
2.5-second hold limit prevents a failed replacement from freezing indefinitely.
Old geometry stays attached to the old textures, including front-camera mirroring.

Build in the native aarch64 Marble Linux builder with the installed Sailfish
header and loader roots described in `build.sh`, then run `check-offline.sh`.
The latter checks release-loader relocations, synthetic frame orientations,
stream identity, CPU-buffer release, and the installed lens-label data.

```sh
bash build.sh --check
bash check-offline.sh
bash build-rpm.sh /path/to/base-56.9.4.rpm ./libgstmarblevideobackend.so /path/to/output
```

The packaging input is the [pinned 56.9.4 package](../../../../../work/marble-mainline/release-official-lvm2-v1/adaptation-marble-halium-camera-viewfinder-0.1-56.9.4.aarch64.rpm).
The current standard adaptation requires the new version exactly; install its
std19 package and viewfinder56.9.7 in one transaction. The payload difference
from 56.9.4 is the backend library only; the Camera QML and saved-JPEG direction
calibration remain the stock and private-standard paths respectively.

Runtime evidence is recorded in the [Wave 11F release](../../../../../work/marble-mainline/release-official-lvm2-v3/FINAL-VERIFICATION-REPORT.md).
The startup blank buffer is covered by the held frame. Sensor auto-exposure may
still produce a darker first image, and screenshot sampling is not a frame-rate
benchmark.

The `tests` input source sends both MT and legacy pointer axes for a real shell
edge swipe. The lifecycle script records one sandboxed camera process, backgrounds
it twice for over three seconds, and requires new render generations after normal
foreground requests with the original PID and start time. Run it through the
project bounded upload wrapper with the compiled input helper.

Wave 11F adds exactly 180 degrees to both BackFace viewfinders, as requested
by the user after reporting both rear previews inverted. FrontFace correction
is zero. The change affects scene-graph UV coordinates; capture buffers and
HAL/JPEG/video orientation data keep the previous payload. The V2 rear-preview
upright acceptance is superseded by this correction.
