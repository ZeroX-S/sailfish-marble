# Marble Sailfish OS 5.3.0.22 asset map

The source layout targets the Redmi Note 12 Turbo (marble). The archive paths
below are relative to the read-only artifact store
`/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble`. Kernel images,
rootfs archives, firmware, prebuilt modules, and device receipts stay there.

| Area | External artifacts |
| --- | --- |
| Matched kernel and modules | `matched-kernel-v1/` contains `Image`, `kernel.release`, `kernel.config`, `Module.symvers`, `core-modules.tar.gz`, `display-modules.tar.gz`, `display.symvers`, `SHA256SUMS`, and `SHA256SUMS.display`. The paired release is `5.10.245-gki-g992742f9cdcc`. |
| PID namespace candidate | `matched-kernel-pidns/Image` and `matched-kernel-pidns/qemu-5322.log`. Verify its module ABI separately before pairing it with a module bundle. |
| Sailfish 5.3.0.22 ARM64 root input | `sfos-5.3.0.22-inputs/final/` contains `rootfs.tar.gz`, `packages.txt`, `mount-helper`, and `SHA256SUMS`. The parent directory contains `qemu-sfos-5322.log` for the earlier root with the same package manifest. Feature-integrated roots and their manifests live under `native-audio/runtime*/`. |
| Graphics and WLAN | `native-basics-20261203/` holds `mesa-26.1.0-verified.tar.xz`, `mesa-vulkan-drivers.deb`, `libvulkan1.deb`, `android-qca6490-firmware.tar.gz`, and `android-qca6490-WCNSS_qcom_cfg.ini`. |
| Resident boot and graphics evidence | `resident-5322-native-ab3782468ea78913/` holds `boot.img`, `ramdisk.lz4`, `SHA256SUMS`, and `device-direct-kms-status.log`. See `resident-5322-native-88fe6fec60743658/device-native-weston-gl.log` for Zink over Turnip. |
| Audio and AudioReach | `native-audio/` holds `marble-audioreach-userspace.tar.gz`, `marble-pal-matched.tar.gz`, and `current-checkpoint.md`. The checkpoint records build and dynamic-link verification and tracks playback and routing work. |
| Bluetooth, haptics, NFC, and torch | `native-audio/` holds `marble-bt-device.tar.gz`, `hci_vhci.ko`, `haptics-matched.tar.gz`, `nfc-matched.tar.gz`, `nfc-integrated-runtime.log`, and `marble-native-torch.tar.gz`. |
| Sensors | `native-peripherals/` holds `marble-native-slpi.tar.gz`, `marble-native-ssc.tar.gz`, `slpi-probe.tar.gz`, and `ssc-bundle/sensors_ssc.ko`. |
| Modem and camera | `native-peripherals/modem/marble-rmtfs-native.tar.gz` and `native-peripherals/camera/` with `marble-native-camera.tar.gz`, `marble-camera-kmods.tar.gz`, `marble-camera-camcc-kmods.tar.gz`, and `marble-camera-provider-probe.tar.gz`. Camera verification covers metadata and configuration probes. |

The Lima build store is `marble-hadk:/var/lib/marble-hadk`. Recorded recipes
refer to `marble-core-dist-v1/` for the kernel and display symbol table,
`marble-matched-usb/depmod/` for the USB module tree, and
`sfos-5322/rootfs/marble-5322` for the unpacked ARM64 SDK root. Verify artifacts
against their accompanying checksum manifests before use.

## Live iteration

`tools/marble-health` reports process status, Wi-Fi addresses, the count of
ConnMan services, failed systemd units, and memory in a single SSH connection.

`tools/marble-hotsync LOCAL_FILE_OR_DIR /absolute/phone/target` publishes the
source at the exact target path. The parent directory must exist. Directory
updates replace the whole tree and require a filesystem that supports atomic
exchange. Use dedicated deployment directories without nested mounts.
The rootfs builder installs the exchange helper. On an older runtime, either
use an existing `exch` command or build the helper on ARM64 Linux and deploy it
as a single file before replacing existing directories.

```sh
cc -O2 -Wall -Wextra -Werror -static -o work/marble-rename-exchange device/base/marble-rename-exchange.c
tools/marble-hotsync work/marble-rename-exchange /usr/local/libexec/marble-rename-exchange
```

Hotsync stages the archive beside the target and checks the boot ID around
publication over one SSH connection. The sub-three-second target is for small
edits over an already available device link.
