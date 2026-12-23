# Native Marble camera focus and startup

This directory extends the pinned Linux 7.2.8 / Sailfish 5.3.0.26 camera
adaptation. Keep the accepted boot image, official camera 56.5.1 payload, viewfinder 56.9.7,
and board orientation calibration intact.

## HAL 15 on 2026-12-18

Installed on the handset. The still-running camera service currently maps HAL 14. Run probe-running-camera.sh after a normal service start to compare the mapped inode and SHA-256 in the actual provider and ISP processes with the installed library. verify-next-start.sh checks the on-disk package view without opening a camera.

After a stream restart, the last successful DAC only seeds a fresh scan. A pair of distinct sensor frames gates the first sample. A short, same-window continuous scan can finish after a lock request without restarting. A changed region restarts sampling. The existing two-frame confirmation and timeouts are preserved.

Use replay-af15.sh with the archived build inputs, four wrap downloads, HAL 14 RPM and a fresh directory in the ARM64 builder. The release packaging step signs the unchanged deployed soft ISP binary with the new build key. The two regression suites exercise the search and the request/stream boundaries separately.

~~~sh
python3 test-stream-af.py
python3 analyze-session.py "$EXTRACTED_AF_LOG"
~~~

[Phone results and validation](../../../../../work/marble-mainline/daily-after11-20261218/RESULT.md)

## HAL 14 on 2026-12-18

The fast search starts with the last confirmed target and expands in 160-count
steps. It refines the best measured point at 64 and 32 counts, skips repeated
positions, and requires two fresh sensor timestamps for confirmation. A poor
confirmation or a sample timeout cannot yield a successful state. Stream startup
reapplies the target. The sensor driver, overlay, zoom, orientation and GStreamer
binaries remain unchanged.

[The current phone report](../../../../../work/marble-mainline/usable-20261218/RESULT.md)
confirms the runtime shared-object hashes. The recorded 3-second scans and older
touch, JPEG and motor measurements belong to HAL 13. The subsequent HAL 15 report includes HAL 14 device timings. Use the following command to repeat the offline contrast tests
from the repository root.

~~~sh
python3 platforms/xiaomi/marble-sailfish/mainline/camera-autofocus/test-adaptive-af.py \
  work/marble-mainline/wave11h-camera-power-_n_78vht \
  --device-log work/marble-mainline/usable-20261218/incident.log
~~~

## Lens attachment

The main O-Film OV64B40 module has a GT9764 actuator at CCI bus 4, address
`0x0c`. The upstream DW9768 driver supports the compatible GT9769 register
interface. `marble-focus.dts` attaches that driver using the board's verified
1.8 V I/O and 2.8 V actuator supplies. The small overlay loader validates the
board, sensor address and supply phandles before applying the overlay.

Build against the prepared, ABI-checked native kernel tree with Clang 19:

```sh
bash build-rpm.sh PREPARED_KERNEL OUTPUT_DIRECTORY
```

The resulting `adaptation-marble-native-camera-focus` package installs an
optional oneshot ordered before `marble-halium-camera.service`. It adds the
lens before the sensor's async notifier registers. Installation does not
restart the camera or rebind a live sensor. The first activation needs a
normal boot. A live attachment after sensor registration is insufficient to
establish the lens node.

The overlay has no exported symbols because the native base DT has no
`__symbols__` node. Its local phandle fixups are retained. Both the generated
blob and its allocated input buffer meet libfdt's eight-byte alignment rule.

## Contrast autofocus

Apply `apply-libcamera-focus.py` to the reconstructed Wave11G libcamera tree
at commit `df8e348d64b4932a0676256ed24f0da3ee9438bc`, after the existing 17
camera/Android/zoom patches. The patch adds `contrast-af.h` to the simple
pipeline and translates Android AF controls and results in the Camera3 HAL.

Controls are advertised only if libcamera discovers a real `CameraLens`.
The search uses the processed luma plane, a weighted focus region when
provided, a coarse and fine sweep, a settling interval, and a confirming
frame at the best position. Driver errors, dark/flat scenes and insufficient
contrast variation report a failed focus state. The fixed-focus front and
ultrawide cameras retain their previous capabilities.

The native Qt client waits for the active camera, `FocusAuto` and
`FocusPointCustom` before submitting a point and trigger. The rear viewfinder's
additional 180-degree presentation correction is included in the inverse touch
transform and the focus-ring geometry. Front-camera mirroring keeps its normal
path. See `halium/camera-ui/apply-touch-focus.py` relative to the Marble platform.

Android's `CONTROL_ZOOM_RATIO` changes AF region coordinates to the field of
view after zoom. The HAL maps those regions back to sensor coordinates before
measuring contrast, because this adaptation crops and scales buffers after the
simple pipeline completes. Request/result coordinates retain Android's public
convention. [Android zoom and region coordinate contract](https://developer.android.com/reference/android/hardware/camera2/CaptureRequest#CONTROL_ZOOM_RATIO)

The DAC-to-dioptre mapping is explicitly uncalibrated. This implementation
provides contrast AF; it does not establish PDAF, focus-distance accuracy or
factory optical calibration. The public [libcamera focus control contract](https://libcamera.org/api-html/namespacelibcamera_1_1controls.html)
defines the controls being translated.

The simple pipeline owns the lens subdevice handle only while streaming.
Discovery closes its temporary handle after caching the control information;
stream start reopens it, and all stream-stop/error paths release it. A new
stream reapplies the cached target before accepting settled measurements.
This prevents an idle Camera3 provider from holding the actuator powered
indefinitely. The native focus oneshot sets the actuator's runtime autosuspend
delay to eight seconds, matching the sensor standby window. Quick lens returns
retain their state; longer inactivity lets both devices suspend.
[Linux runtime PM reference counting](https://docs.kernel.org/power/runtime_pm.html)

```sh
python3 apply-libcamera-focus.py PINNED_LIBCAMERA_SOURCE
ninja -C ANDROID_BUILD -j4
bash build-hal-rpm.sh ANDROID_BUILD BASELINE_HAL_METADATA OUTPUT_DIRECTORY
```

The HAL RPM carries a coherent private set of libraries, IPA, signature and
proxy, together with the unchanged board calibration. Its systemd drop-in
binds those files into the existing camera service namespace. The accepted
previous HAL remains installed and package removal restores that selection
at the next service start. Automatic host ELF dependencies are disabled for
these private Android/Bionic binaries; explicit adaptation dependencies
provide the corresponding Android runtime.

## Native GStreamer focus-region handling

The Sailfish client sends focus and metering areas together. With one supported
AF area and no supported metering areas, the original plugin serialized an
empty metering list as an empty string. Android Camera1 rejected the complete
parameter update, including the valid AF rectangle. `gst-droid-empty-roi.patch`
uses the neutral `(0,0,0,0,0)` rectangle for an empty list. It preserves the
reported metering capabilities.

Build the plugin using the five pinned patches and a private Sailfish 5.3.0.26
development sysroot. The sysroot needs GStreamer 1.28.6, its base/bad development
libraries, Nemo GStreamer interfaces, EGL, libexif, ORC and the matching
`droidmedia` headers/static bridge at version `0.20260902.0`.

```sh
python3 fetch-gst-build-inputs.py PRIVATE_RPM_DIRECTORY
bash build-gst-roi.sh PREPARED_SAILFISH_SYSROOT PINNED_GST_ARCHIVE OUTPUT_DIRECTORY
```

`gst-baseline/sailfish-5.3.0.26-inputs.json` pins the 32 official common
development inputs and their hashes. Downloading these files does not install
them. The SDK and DroidMedia development bridge are build inputs; extract or
copy them into a private sysroot. Keep the live phone and existing SDK unchanged.
The accepted plugin was reproduced byte for byte by this helper with warnings
treated as errors: SHA-256
`4ad81867f58c43e467840bba4a3c98bb73ed395b544e974a474007446241aad8`.

Pass the plugin as the sixth argument to `build-hal-rpm.sh`. Its private native
GStreamer directory is selected through the Camera booster's user-unit
environment. Android/Bionic libraries remain in their separate runtime tree.
Reload the user manager and restart the owned Camera process to activate this
client-side selection.

## Bounded sensor standby

`ov64b40-bounded-warm-start.patch` applies to the R56.4 sensor sources
(R56.1 sources plus `0002-ov64b40-publish-cphy-route.patch`). It preserves the
register tables and active output mode. Consecutive byte writes can share a
bounded CCI transfer. Sensor initialization is retained for eight seconds
after stream stop, then the existing runtime power-off path invalidates it.
Every stream start still applies current controls, test-pattern selection and
stream-on. Failed stream stops force immediate power-off.

This follows the sensor preparation and state reuse approach visible in
[Android community camera drivers](https://github.com/LineageOS/android_kernel_oneplus_sm8650-modules/blob/e6a88aa6b1b4d202e2811daaa4eccf6e8415c253/qcom/opensource/camera-kernel/drivers/oplus/cam_sensor_module/cam_sensor/oplus_cam_sensor_core.c).
The eight-second timeout is this adaptation's bounded policy. Android's
[logical multi-camera contract](https://source.android.com/docs/core/camera/multi-camera)
also explains why a persistent logical session is useful; this change does
not claim to implement that full HAL contract.

Pass the matched rebuilt `ov64b40.ko` and a new package release as the fourth
and fifth arguments to `build-hal-rpm.sh` to include it and update the complete
camera manifest. Live symbol/ABI checks, image validity, repeatable switch
timings and idle runtime-PM checks are required for each changed driver.

The Wave11H run verified all 66 imported kernel symbols, a 151 ms cold sensor
initialization using 543 table transfers, and retained starts using six
transfers in roughly 1–5 ms. The final three-pair UI run measured 1.14 s back
to the main camera against the 1.76 s AF-enabled baseline. Sensor and actuator standby retained state after one second and both
were suspended at the final check about eleven seconds after closing Camera. These measurements
include a remaining framework reconfiguration delay; they do not establish
seamless concurrent camera streams.

## Required device evidence

- Normal boot with a new verified boot ID, all camera/audio/IMS/power services
  active, clean owned package verification, and a real lens subdevice.
- V4L2 focus writes with independent actuator DAC readback. The initial
  bring-up verified 320, 560 and 512 and restored 512.
- A real preview contrast sweep and a physical touch focus trigger, each
  producing fresh measured results and a matching final lens position.
- Three physical main/ultrawide pinch cycles, paired switch and presentation
  timestamps, correct sensor selection, and unchanged app PID/start time.
- Valid photos/video, preserved rear orientation and front mirroring, Cover
  cycles, and sensor runtime suspension after the standby deadline.

A compiled package, a bound actuator or an AF status message alone does not
satisfy the autofocus or switch-latency acceptance checks.
