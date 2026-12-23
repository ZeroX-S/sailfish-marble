# Marble on Android Camera3

The Android build uses libcamera commit `df8e348d64b4932a0676256ed24f0da3ee9438bc` with the simple pipeline and CPU software ISP. Build for AArch64 Android API 32 using the Android 12.1 platform and VNDK headers. The Android HAL build uses libexif, libjpeg, libhardware and libyuv. The tested Android libyuv build keeps NEON and disables SME. [libcamera source](https://github.com/libcamera-org/libcamera/tree/df8e348d64b4932a0676256ed24f0da3ee9438bc)

Apply the patches in this order.

1. [Bionic CPU affinity](libcamera-0.8-bionic-affinity.patch)
2. [Android HAL board configuration path](libcamera-0.8-android-config-path.patch)
3. [Software ISP NV12 output](libcamera-0.8-softisp-nv12.patch)
4. [Internal NV12 allocation](libcamera-0.8-camera3-internal-nv12.patch)
5. [Android JPEG BLOB output](libcamera-0.8-camera3-jpeg-blob.patch)
6. [JPEG and preview sharing a source stream](libcamera-0.8-camera3-shared-jpeg-stream.patch)
7. [Android native buffer layout](libcamera-0.8-camera3-native-window-buffers.patch)
8. [Mapped YUV buffers and chroma order](libcamera-0.8-camera3-mapped-yuv.patch)
9. [VNDK mapper ownership of imported planes](libcamera-0.8-camera3-mapper-owned-planes.patch)
10. [Pending frames on pipeline stop](libcamera-0.8-simple-stop-pending-frames.patch)
11. [Preview with a larger JPEG stream](libcamera-0.8-camera3-large-jpeg-stream.patch)

The phone probe receives a verified `53-camera` boot directory, a SHA-256 manifest for the RAM payload and the session SSH key. Build the Android probes against the same API 32 headers. The Camera3 probe also uses libjpeg. For the provider probe, the payload includes the existing [CameraProvider Binder client](../../camera/probe-camera-provider.c) and its runtime libraries. The Android HAL libraries, IPA worker, control files and [board configuration](camera_hal.yaml) go in the payload under `android-camera3/runtime`. The complete payload also contains the matching camera overlay, kernel modules and media tools used by the [IMX355 probe](../camera-id-probe/probe-imx355-id.sh).

The [host probe](../../halium/peripherals/probe-phone-camera3.sh) supports direct Camera3 enumeration, sensor bars in NV12 or JPEG, the stock provider, the Android camera framework and ordinary-user DroidMedia preview. The GStreamer modes use the matching Sailfish release's plugin and tools from the payload. `--gst-camera` registers the release's camera and sink factories through [gst-droid-camera-only.c](../../halium/peripherals/gst-droid-camera-only.c).

`--sailfish-app-stock` opens the installed Jolla Camera through its original Sailjail profile with the full distribution GStreamer plugin. `--sailfish-app-capture` additionally needs the AArch64 [Goodix tap probe](../../probe-native-touch.c) under `sailfish-gst/bin/probe-native-touch`. It checks that the shutter event reached the foreground app, decodes the resulting hardware test-pattern JPEG, and cleans up the temporary photo directory. The [software Codec2 profile](../../halium/peripherals/phone-codec2-software-profile.sh) enables these modes on the independent R53 root. [Physical validation](../HALIUM-VALIDATION.md#r53-原版-jolla-camera-前台取景)

For the installed camera service, build the [sidecar camera RPM](../../halium/peripherals/build-sidecar-camera-rpm.sh) on AArch64 Linux using the verified camera payload and the Sailfish 5.3.0.26 GStreamer Droid RPM. Install it in the independent Sailfish root with the software Codec2 profile, then boot the camera transport prepared with `--enable-imx355`. The Marble development target starts the Camera3 provider and media services automatically. The [installed camera probe](../../halium/peripherals/phone-installed-camera-verify.sh) checks the launcher process and actual frame callbacks. [Cold-boot validation](../HALIUM-VALIDATION.md#r53-独立系统相机服务冷启动)

To build the AVC edition, apply the [preview encoder patch](gst-droid-20261102-preview-avc.patch) to gst-droid commit `7335ebcaff1f7a0207f30c3057b3ef8afad675a8`. Build `gst/libgstdroid.so` with Meson and Ninja using the Sailfish 5.3.0.26 AArch64 development libraries. Compile the [policy mount helper](../../halium/peripherals/set-swcodec-mount-readonly.c) for Android API 32 and name its executable `set-codec-mount-readonly`. [Pinned gst-droid source](https://github.com/sailfishos/gst-droid/tree/7335ebcaff1f7a0207f30c3057b3ef8afad675a8)

Put the two binaries in the optional `AVC_PLUGIN_BUNDLE` directory. The `SOURCE` file records `gst_droid_commit`, `gst_droid_patch_sha256`, and `avc_mount_helper_source_sha256`. Generate `SHA256SUMS` for `SOURCE` and both binaries. Pass this directory before `NEW_OUTPUT_DIR` to the RPM builder. The AVC edition is `0.1-3`. Its camera service prepares the Android codec and its user-environment generator selects software AVC for the IMX355 profile.

The [video probe](../../halium/peripherals/phone-sailfish-camera-app.sh) accepts `--installed-video` to check the installed codec service and GStreamer plugin, then exercise the original app's record and stop buttons. Provide the AArch64 Goodix tap probe and Sailfish GStreamer launcher under `bin/` in its payload. The probe decodes both tracks of the test recording and removes the temporary album and audio source. [Physical video validation](../HALIUM-VALIDATION.md#r53-android-软件编码录像诊断)
