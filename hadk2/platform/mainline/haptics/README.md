# Marble Halium vibration

The vibrator service adapts Qualcomm's Android 12 implementation to the Marble
SPMI force-feedback node. It registers the vendor-declared Android AIDL
`IVibrator/vibratorfeature` instance inside the Android container. Sailfish
NGFD uses the Binder plugin for feedback events.

Use the pinned [Qualcomm vibrator source](https://github.com/LineageOS/android_vendor_qcom_opensource_vibrator/tree/1a1e0f178b3e899ab6162bc164baee9eaf72b33b)
with [the Marble patch](qti-vibrator-marble-spmi.patch). Generate the NDK
interfaces from Android 12.1's frozen `android.hardware.vibrator` version 1.
Build the service and generated sources for `aarch64-linux-android32` with the
matching Binder NDK and Bionic C++ runtime.

Build the [NGFD Binder plugin](https://github.com/mer-hybris/ngfd-plugin-droid-vibrator/tree/31d717bbbe22fa54bd897d673d4a7e1933b555d4)
with [the Marble instance patch](ngfd-vibratorfeature.patch) and Sailfish
5.3.0.26's NGFD and libgbinder development packages.

The [RPM builder](../../halium/peripherals/build-sidecar-vibrator-rpm.sh)
consumes the Android service, its C++ runtime, the NGFD plugin and its
configuration and license, and the same-kernel haptics module with its import
list. Include SHA-256 checksums in the payload. The installed service prepares
the NGFD configuration before the Sailfish graphical session starts.

The [installed probe](../../halium/peripherals/phone-installed-vibrator-verify.sh)
takes the boot ID and the AArch64 [NGFD client](../../probe-ngfd-haptics.c).
It checks the active Binder plugin, sends the stock `feedback_press` event and
times the physical motor through the haptics driver.
