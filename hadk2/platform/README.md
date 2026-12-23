# Sailfish OS on Redmi Note 12 Turbo

Current runtime: Sailfish 5.3.0.26 / Linux 7.2.8 / Halium 12.1 / official LVM2,
with std19, viewfinder56.9.7, GNSS56.10.1, Camera.marble4, native-focus2,
native-camera-hal13 and battery56.2. The real main-camera actuator now supports
continuous and touch autofocus; four 1×/4× point selections matched independent
hardware DAC readbacks. Native battery percentage and plugged/charging icons
are visible through the stock shell.

Rear zoom remains unified at 0.6×–4×. Bounded sensor/lens standby reduced the
main-camera return's first-stream-frame wait from 1.758 s to 1.141 s in the final
three-pair run. Longer inactivity suspends both devices. Three-lens photos,
H.264/AAC recording and Cover recovery passed. Rear previews retain the user's
180-degree correction and focus coordinates include that transform.

See the [current report and limits](../../../work/marble-mainline/release-official-lvm2-v5/FINAL-VERIFICATION-REPORT.md),
[native focus source](mainline/camera-autofocus/README.md), and
[camera UI source](halium/camera-ui/README.md). Boot image and native 12 GB remain
unchanged. The newest package combination has service-lifecycle evidence;
whole-phone reboot reliability and other unfinished hardware gates are recorded
in the report.

## Historical bring-up context

The hardware target is the China-market `23049RAD8C`, device `marble`, board `taro` (SM7475). The selected Android build base is LineageOS 22.2 plus `hybris-22.2`. Keep debug transport and build state separate from the Pixel 3a XL port.

The [porting plan](PORTING-PLAN.md) tracks the boot, hardware adaptation and recovery gates.

The [Halium adaptation](halium/README.md) builds a separate Sailfish 5.3.0.26 candidate with an API 32 Android LXC container. The [mainline build](mainline/README.md) tracks the community kernel and native Sailfish hardware path.

## Stock device baseline

On 2026-12-03 the handset booted MIUI `V14.0.27.0.TMRCNXM` (Android 13, vendor SDK/VNDK 32, kernel `5.10.149-android12-9`). ADB reported unlocked AVB with verified boot state `orange`. Bootloader fastboot confirmed `product=marble`, `unlocked=yes`, `anti=1`, slot `a` successful, and slot `b` without a successful-boot marker. The device returned to MIUI on `a` with a new boot ID after the read-only Fastboot check. Stock `/data` was file-encrypted.

| Partition layout observed in stock Android | Device nodes |
| --- | --- |
| `boot_a`, `boot_b` | `/dev/block/sde14`, `/dev/block/sde42` |
| `vendor_boot_a`, `vendor_boot_b` | `/dev/block/sde24`, `/dev/block/sde52` |
| `dtbo_a`, `dtbo_b` | `/dev/block/sde18`, `/dev/block/sde46` |
| `vbmeta_a`, `vbmeta_b` | `/dev/block/sde17`, `/dev/block/sde45` |
| `recovery_a`, `recovery_b` | `/dev/block/sde27`, `/dev/block/sde54` |
| `metadata`, `super`, `userdata` | `/dev/block/sda17`, `/dev/block/sda32`, `/dev/block/sda33` |

The stock VINTF manifests declare HIDL composer 2.4 and allocator 4.0 with mapper 4.0 passthrough. Recheck the running services on LineageOS before selecting the Sailfish Qt/HWC and Binder configuration. Recheck the UFS paths with the actual Hybris kernel because the SCSI enumeration can differ between kernel builds.

## Inputs

The archived [LineageOS 22.2 device configuration](https://github.com/LineageOS/lineage_wiki/blob/1755668d07ee5b461400812c395525203b217cf5/_data/devices/marble_variant3.yml) requires an Android 15 stock firmware baseline, and lists `boot`, `dtbo` and `vendor_boot` before loading the dedicated recovery. Treat the current MIUI 14 package as the recovery package for the initial baseline. The China-market HyperOS `OS3.0.5.0.VMRCNXM` package is the candidate Android 15 baseline. Verify product, package integrity and anti-rollback eligibility before any stock flash. A slot switch alone cannot restore shared `super`, `metadata` or `userdata`.

The selected [archived LineageOS OTA](https://lineage-archive.timschumi.net/build/35923) is `lineage-22.2-20251007-nightly-marble-signed.zip`. SHA‑256 `46a2d0c2b9bccab16ae33fcb6a4f91c21a637813609c64b2949d47dbc7d5ad20` matches the archive and the whole-file signature passed the [LineageOS verifier](https://wiki.lineageos.org/verifying-builds.html). The OTA metadata identifies an A/B update for `marble,marblein`, SDK 35 and a 2025‑09‑01 security patch. It includes boot, vendor boot, DTBO, recovery, AVB metadata, and firmware partitions. The stock procedure and firmware prerequisites are documented for the [China-market variant](https://wiki.lineageos.org/devices/marble/install/variant3/).

The extracted LineageOS boot and vendor boot images use header v4. The kernel and generic ramdisk are in `boot.img`. Vendor modules, board DTBs and bootconfig are in `vendor_boot.img`. Extract both from the same signed OTA. The Android 15 capture should log a new boot ID, slot, build fingerprint, USB identity, dynamic partitions, and the HAL service versions before attempting to start Sailfish.

| Stock Fastboot input | SHA‑256 |
| --- | --- |
| China MIUI `V14.0.27.0.TMRCNXM` | `9a564713fc5fe60660f75e3ad43704a3157016acf38a72b8ed47e3fa5d2098e8` |
| China HyperOS `OS3.0.5.0.VMRCNXM` | `8e64a24b354053aef34754380d997e626e86daf8263277cbbd86e95ec08e30e8` |

Both archives passed gzip integrity checks, matched the size reported by the Xiaomi CDN, and had the MD5 prefix embedded in their Xiaomi filenames. Both scripts' firmware sets use anti-rollback value `1`. HyperOS 3 was flashed through its stock partition sequence and the handset was returned to bootloader Fastboot with `anti=1`. The verified LineageOS boot stack and dedicated recovery were then installed on slot `a`.

The signed LineageOS OTA completed sideload with exit status `0` and `Total xfer: 1.00x`. After the reboot, the handset enumerated on macOS in normal MTP mode (`18d1:4ee1`). USB debugging was then enabled and authorized for the live checks below.

## LineageOS 22.2 device baseline

ADB on the China-market `23049RAD8C` confirmed `22.2-20251007-NIGHTLY-marble`, Android 15 SDK 35, build `544974f0d6`, a new boot ID and `sys.boot_completed=1` on slot `_b`. The running kernel is `5.10.240-gki-g7c16c16e527d` and the vendor SDK is 35. The fingerprint matches the signed OTA metadata. Verified Boot remains `orange`.

SurfaceFlinger reports HWC2 and Adreno 725 OpenGL ES 3.2. The running Qualcomm composer and allocator processes, composer VINTF declaration (HIDL 2.4), and allocator service (HIDL 4.0) are the initial targets for the Sailfish graphics adaptation. Android reports a 1080×2400 panel and enumerates `goodix_ts` as an input device. The physical USB controller is `a600000.dwc3`, matching `ro.boot.usbcontroller`. The pinned Hybris init script can read the controller from Android bootconfig.

The physical `boot`, `vendor_boot`, `dtbo`, `vbmeta`, `recovery`, `metadata`, `super` and `userdata` mappings match the stock observations above. LineageOS enables virtual A/B and maps `system_b`, `vendor_b`, `vendor_dlkm_b`, `product_b`, `system_ext_b`, and `odm_b` through device mapper. `/data` is F2FS on the mapped `userdata` device, with wrapped-key metadata encryption declared in `fstab.qcom`. Resolve logical partition names using the running slot. The first Hybris test should start the debug shell from the ramdisk before it depends on a persistent Sailfish rootfs or Android `/data`.

## Source checkout

The [local manifest](local-manifest.xml) was loaded with `mer-hybris/android` revision `4a43daf7abbd3913efb45b8b8772f8549d074f25` and validated by syncing these repositories in `MeeGo Build`:

```sh
repo sync -c -j4 --no-tags \
    device/xiaomi/marble device/xiaomi/sm8450-common hardware/xiaomi \
    kernel/xiaomi/sm8450 kernel/xiaomi/sm8450-devicetrees kernel/xiaomi/sm8450-modules \
    hybris/hybris-boot hybris-patches external/droidmedia \
    tools/extract-utils prebuilts/extract-tools
```

The original manifest references a `droidmedia` ref called `android15` which `git ls-remote` no longer advertises. The local manifest selects the pinned Android 15 camera-proxy branch identified by its maintainer as an Android 15 base. Building and testing its camera path remain separate tasks. [Porter discussion](https://irclogs.sailfishos.org/logs/%23sailfishos-porters/2026/%23sailfishos-porters.2026-05-15.log.html)

Use `device/xiaomi/marble/extract-files.py` with the verified LineageOS OTA to populate the two generated Xiaomi vendor trees. Keep the blobs and raw archives in the VM at `/opt/sailfish-marble` or on the build host. A complete Android checkout and `hybris-hal` build need suitable Linux build storage and host tools. The ADB/Fastboot VM is aarch64. [AOSP build requirements](https://source.android.com/docs/setup/start/requirements)

## First Sailfish boot

The configuration recovered from the signed LineageOS boot image enables BinderFS, USB ConfigFS/RNDIS, device mapper, F2FS and pstore. It leaves `DEVTMPFS`, `DEVTMPFS_MOUNT`, `FHANDLE`, `SYSVIPC` and tmpfs ACL support disabled. The [first-boot fragment](kernel-early-boot.fragment) was merged after the LineageOS GKI, Waipio, Xiaomi, `marble`, and debugfs fragments. Linux `make ARCH=arm64 olddefconfig` retained all five settings. Other checker findings still need review against the selected Sailfish features. [HADK kernel configuration checker](https://github.com/mer-hybris/mer-kernel-check)

Use the [Pixel 3a XL port](codex://threads/019f41cf-d3a2-7ed1-8569-559c0613c9c7) for host-side USB ownership, the init-debug shell and its separate post-boot check. Create the `marble` mount mapping from the new boot and confirm how the port will mount its rootfs with LineageOS metadata encryption and F2FS. Handle dynamic `super` partitions before bringing up Android HAL services. The first milestone is a reachable debug shell and a fresh boot ID paired with `ID=sailfishos`. Then validate binder, HWC/EGL and a real touch interaction in Lipstick. [HADK Android build](https://hadk.sailfishos.org/android/) · [HADK middleware](https://hadk.sailfishos.org/middleware/)

## Adreno EGL diagnostic

The [EGL probe](egl/) reproduces the Adreno 725 off-screen check while the phone runs the original LineageOS 22.2 slot B. It uses one private temporary mount namespace, checks the display driver through EGL and verifies the pixels read from an 8×8 GLES pbuffer. The host script verifies the boot ID and original non-root ADB state after cleanup.

On an aarch64 Linux build host, check out the two fixed revisions and build the probe. The build needs GCC, autotools, pkg-config and EGL/GLES development headers.

```sh
bash egl/build-probe.sh /path/to/libhybris /path/to/android-headers /new/path/marble-egl
```

Copy `SHA256SUMS`, `marble-egl.tgz` and `egl-probe-mount` into the same directory on the ADB host. From the directory containing this README, pass the phone serial and the probe output directory.

```sh
bash egl/probe.sh MARBLE_SERIAL /path/to/marble-egl
```

The expected marker is `marble_adreno_pbuffer=ready|renderer=Adreno (TM) 725|rgba=255,64,128,255`. The demonstrated setup uses the LineageOS Android 15 HAL. Standalone Sailfish still needs to start the Composer service and validate accelerated presentation. [Pinned libhybris source](https://github.com/wmww/libhybris/tree/ac17d9e228788f7da745609b7a6362d6242bbd71) · [Pinned Android headers](https://github.com/Halium/android-headers/tree/2c6ac3dcc4f8db593dd69906b0ec22822abfed91)

## Standalone Sailfish boot

The temporary RAM boot runs Sailfish OS 5.1.0.11 with `systemd` as PID 1 and serves the boot evidence to the host over USB Ethernet. A kernel and module set built together from LineageOS Linux 5.10.245 drives the 1080×2400 DSI panel. Weston DRM/KMS presents Jolla Settings and the original Lipstick lockscreen using software rendering. The Goodix evdev regression changes the Settings page and moves Lipstick from the lockscreen through Home to the app grid. The handset returns to LineageOS slot B after the timed test.

Pass `--require-native-ui settings` to `run-temporary-boot.py` for the Settings touch gate. Use `--require-native-ui lipstick` to also require the lockscreen and post-swipe frames and the corresponding Wayland touch trace. The `launcher` mode also requires the app grid frame. The `session` mode additionally requires a new Settings process launched from that grid, its Lipstick Wayland surface, and the app frame. These checks require `--native-full-id` and `--native-ecm-log`. See the [native run history](PORTING-PLAN.md) for device evidence and pending hardware gates.

On an aarch64 Linux builder, the native-full image can package both graphics overlays and a rebuilt kernel from verified inputs.

```sh
bash build-systemd-init-witness.sh "$STOCK_BOOT" "$MKBOOTIMG" "$SDK_ROOT" "$OUTPUT" \
    "$RUN_ID" native-full "$USB_PROBE_ROOT" "$ROOTFS_SHA256" "$DISPLAY_INPUT" "$MATCHED_IMAGE"
```

Use USB and display modules from the same build as `MATCHED_IMAGE`. The USB probe root contains `lib/modules/modules.dep` and `probe-modules`. The display input contains `modules/SHA256SUMS`, the module load order, `probe-native-drm`, and the two verified archives `native-weston.tar.gz` and `native-graphics.tar.gz` listed in `graphics.SHA256SUMS`. The builder writes the temporary boot image and checksums under `OUTPUT/packed`. Run the QEMU fallback check before testing the image with a matching USB root archive on the handset.

Use `MARBLE_SAILFISH_RUNTIME_VERSION=5.3.0.22` when pairing a 5.3.0.22 root archive with the temporary image. The official ARM64 packages used for the Redmi 5.3.0.22 test root were resolved separately from Pixel hardware packages. The early 5.3.0.22 systemd smoke has passed in QEMU.

The `native-resident` mode waits for the host's verified session receipt and keeps Sailfish running from RAM after the watchdog deadline. A new test can begin with the handset already in Fastboot using `--from-fastboot`. For acceleration tests, the display input can carry `native-gpu.tar.gz` and `gpu.SHA256SUMS` from `build-native-gpu.sh`, plus Weston packaged with the optional `gl` renderer. The evidence records Qualcomm Vulkan queue submission and readback separately from the renderer that drove the DSI panel.

## Bluetooth regression in Sailfish RAM mode

Build `btpower`, `hci_vhci` and `bnep` against the paired LineageOS kernel output. On an aarch64 Linux builder, pass those modules, the three pinned userspace source checkouts named in the build script, and the running kernel's symbol table and release. The userspace builder needs the GLib, GIO and Bluetooth development headers and the BinderFS Linux UAPI headers.

```sh
bash bluetooth/build-native-bluetooth-kmods.sh "$KERNEL" "$KERNEL_OUTPUT" "$LLVM_BIN" "$MODULES"
bash bluetooth/build-native-bluetooth-bundle.sh "$SOURCES" "$MODULES" \
    "$SYMVERS" "$KERNEL_RELEASE" "$OUTPUT"
```

Verify the archive checksum and extract it into a private RAM directory on the phone. In the verified Sailfish session, invoke the device's storage probe with the extracted Bluetooth probe as its command.

```sh
sh netboot-native-hal-storage.sh --system-ext -- "$BUNDLE/probe-native-bluetooth.sh" hci
sh netboot-native-hal-storage.sh --system-ext -- "$BUNDLE/probe-native-bluetooth.sh" bluez
```

The `hci` mode exercises the original Qualcomm service and reads the physical controller's HCI version. The `bluez` mode drives the controller through bluebinder and runs a short discovery over a private D-Bus. Both use the verified slot-B vendor and Bluetooth firmware mounts read-only. The BlueZ regression records only the number of new device events and restores its adapter power state.

## Sensor regression in Sailfish RAM mode

Build the SLPI probe from the verified firmware FAT image and the paired `sensors_ssc.ko`. The optional SSC bundle adds libssc, the verified FastRPC and QRTR modules, and `pd-mapper`. It requires Meson, GLib, libqmi and protobuf-c development files and compilers.

```sh
bash sensors/build-native-slpi-bundle.sh "$FIRMWARE_FAT" "$SENSORS_SSC_KO" "$SYMVERS" "$SLPI_OUTPUT"
bash sensors/build-native-sensorfw-plugins.sh "$SENSORFW_SOURCE" "$QT_SOURCE" "$QT_HEADERS" \
    "$SAILFISH_RUNTIME" "$SENSORFW_OUTPUT"
MARBLE_SENSORFW_PLUGINS_DIR="$SENSORFW_OUTPUT" bash sensors/build-native-ssc-bundle.sh "$LIBSSC_SOURCE" "$FASTRPC_ARCHIVE" \
    "$PD_MAPPER_ARCHIVE" "$QRTR_SMD_KO" "$SYMVERS" "$SSC_OUTPUT"
```

Verify both archives and extract them into private RAM directories. This command exercises the six sensors while SLPI is running, then stops the sensor processes and returns SLPI to `offline`.

```sh
sh netboot-native-hal-storage.sh --system-ext -- "$SLPI_BUNDLE/probe-native-slpi.sh" \
    "$BOOT_ID" -- "$SSC_BUNDLE/probe-native-ssc.sh"
```

Pass `orientation` to `probe-native-ssc.sh` to route the five physical inputs into Sailfish `sensorfwd` through dedicated evdev devices. The probe verifies accelerometer, orientation, ambient light, proximity, gyroscope, magnetometer and the derived compass output over a private D-Bus.

Set `MARBLE_SSC_PERSIST_REGISTRY=1` for the SSC command to seed its private RAM workspace with the device's sensor registry. The probe mounts `persist` read-only with journal replay disabled, copies the registry locally on the phone, and unmounts it before starting the vendor process.

Pass `orientation-system` to exercise the same seven channels on the live system bus as `defaultuser`. To integrate the service into a resident RAM image, set `MARBLE_NATIVE_SLPI_DIR` and `MARBLE_NATIVE_SSC_DIR` to extracted bundles with matching kernel releases before running `build-live-rootfs.sh`. The retained session starts `marble-native-sensors.service` after Wi-Fi initialization. The service reports readiness after a regular user can read all seven channels. Stop that service before running a standalone probe that manages SLPI.

## Camera kernel regression in Sailfish RAM mode

Build the Spectra camera module against the paired LineageOS kernel and MMRM output. Stage its dependency closure with the Cape camera clock and PM8008 regulator providers, using the aggregate symbol table from the matching display and kernel build.

```sh
bash build-marble-camera-kmods.sh "$KERNEL" "$KERNEL_OUTPUT" "$VENDOR_MODULE_SOURCES" \
    "$LLVM_BIN" "$MMRM_SYMVERS" "$CAMERA_MODULE_OUTPUT"
bash build-native-camera-bundle.sh "$MODULES" "$CAMERA_MODULE_OUTPUT/camera.ko" \
    "$MMRM_KO" "$DISPLAY_SYMVERS" "$CAMERA_OUTPUT"
```

Verify the archive and extract it into a private directory in the Sailfish RAM session. Run `probe-native-camera-kernel.sh "$BOOT_ID"` from that directory. The expected result lists four sensor subdevices, the camera request manager, the sync video node and the media controller.

Build the provider probe on aarch64 Linux against the pinned libgbinder and libglibutil sources. After the camera kernel probe passes, run it with the SSC services active. Verify and extract each bundle into a private RAM directory before launching the test.

```sh
bash camera/build-provider-bundle.sh "$BINDER_SOURCES" "$PROVIDER_OUTPUT"
sh netboot-native-hal-storage.sh --system-ext -- "$SLPI_BUNDLE/probe-native-slpi.sh" \
    "$BOOT_ID" -- "$SSC_BUNDLE/probe-native-ssc.sh" -- "$PROVIDER_BUNDLE/probe-native-camera-provider.sh" "$BOOT_ID"
```

The provider gate verifies the four sensor-name property updates and calls Camera3 for each published camera's static characteristics. The camera registry, firmware staging and property service are scoped to the test.

When `marble-native-sensors.service` is already active, the provider regression can use its verified, read-only `/mnt/marble-hal` mounts. Set `MARBLE_HAL_ROOT=/mnt/marble-hal` for the provider command in that session. Keep the sensors service running until the camera probe exits.

The Redmi exposes seven Camera3 interfaces with the verified LineageOS B-slot vendor files. The primary rear and front interfaces also passed open, 640×480 YUV stream configuration and close in separate RAM tests. Submitting a frame has caused the Redmi to reboot, so the metadata regression leaves capture disabled. The [device results](PORTING-PLAN.md#qualcomm-spectra-相机) record the last observed driver calls.

## Modem and QMI regression in Sailfish RAM mode

Build from the verified `modem_b` FAT image, the matched RMTFS runtime, the PD mapper runtime, `qmicli`, and the paired `qrtr-smd.ko` and kernel symbols. The aarch64 builder must have the runtime libraries for `qmicli` available to `ldd`.

```sh
bash build-native-modem-bundle.sh "$MODEM_FAT" "$RMTFS_ARCHIVE" "$PD_MAPPER_ARCHIVE" \
    "$QMICLI" "$QRTR_SMD_KO" "$SYMVERS" "$MODEM_OUTPUT"
```

Verify the archive and extract it into a private directory in the verified Sailfish session. Run `probe-native-modem-qmi.sh "$BOOT_ID"` from that directory. It starts the modem, uses read-only EFS shadow storage, queries DMS, UIM, NAS and LOC, then stops the modem. This gate reads the baseband, card, registration and location API states.

## Isolated Lipstick preview

The live rootfs uses a Weston 10.0.1 graphics overlay on the installed LineageOS kernel. With that rootfs and overlay running, compile its input module on a Linux arm64 builder and restart the `lipstick` preview from the ADB host.

```sh
preview/build-seat.sh "$WESTON_SOURCE" "$MODULE"
preview/deploy-on-marble.sh "$SERIAL" "$LIVE_ID" "$MODULE" "$EVIDENCE" lipstick
```

Open the address stored in `device-lipstick-preview.url` on the handset. It uses the handset's loopback interface. Swipe in from the left edge of the preview to leave the Sailfish lock screen, then swipe up from its lower edge to open the app grid. Settings opens on the Wayland socket served by Lipstick. Leave the preview by closing the browser tab. Android supplies the physical display and touch drivers during this preview.
