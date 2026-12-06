# Marble Sailfish OS 5.3.0.22 packaging

Run from a macOS host with the existing AArch64 `marble-hadk` Lima builder and Apple HVF QEMU.

```sh
device/packaging/build-rpms.sh
device/packaging/build-rootfs.sh
device/packaging/verify-reproducible.sh
device/packaging/verify-hvf.sh
```

The first command reads the production bundle payloads, checks `marble-sources.tsv`, and builds native RPMs in Lima. `inventory.tsv` records source-to-destination decisions, including earlier source layers superseded by later fixes. `rpm-files.tsv` describes the actual package payloads. The index and package checksums are in `work/builds/marble-rpms-v2/repo`.

The rootfs builder accepts the verified base runtime tarball as its optional first argument. The archive has the Sailfish RPM and systemd binaries but contains only a subset of the stock installation and omits its RPM database. The builder checks its release and protected EGL/GLES files against the original 466-package Sailfish installation in Lima and verifies the original package manifest and RPM database digest. The latter tree supplies the complete stock installation. Additional RPMs come from the sources in `stock-rpms.list`. The per-file stock provenance and the offline Device Lock solver plan are written under `work/builds/marble-rootfs-v2/evidence`.

The boot verifier unpacks the released tarball into a fresh ext4 image and attaches only a synthetic GPT disk to the Apple HVF guest. Stage 1A HAL artifacts, synthetic slot-A firmware partitions, and the guest evidence runner exist only in that disk fixture. Stage 1B supplies the exact Android boot v4 image components and kernel command line. The output serial log includes the kernel and boot-image digests.

The v2 build reads the five pinned P1 payloads via the source lock. The
USB adaptation owns the standard controller, MDM policy and ECM rescue files.
It replaces the stock developer-mode RPM and supplies the boot v5
`/usr/sbin/usb-moded` link to Sailfish's `usb_moded` executable. Keep the rescue
link enabled for v5 validation and fallback. USB Dropbear generates its host
key when the gadget starts, and a user must enroll a login public key for
key-only authentication.

The rootfs builder checks 234 module vermagic strings and runs the separate
symbol and CRC depmod gates with the pinned kernel build inputs. The recovered
full ZIP is exercised by the two-boot runner under
`work/builds/release-v2/evidence/`.
