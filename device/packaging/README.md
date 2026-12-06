# Marble Sailfish OS 5.3.0.22 packaging

Run from a macOS host with the existing AArch64 `marble-hadk` Lima builder and Apple HVF QEMU.

```sh
device/packaging/build-rpms.sh
device/packaging/build-rootfs.sh
device/packaging/verify-reproducible.sh
device/packaging/verify-hvf.sh
```

The first command reads the production bundle payloads, checks `marble-sources.tsv`, and builds native RPMs in Lima. `inventory.tsv` records source-to-destination decisions, including earlier source layers superseded by later fixes. `rpm-files.tsv` describes the actual package payloads. The index and package checksums are in `work/builds/marble-rpms-v1/repo`.

The rootfs builder accepts the verified base runtime tarball as its optional first argument. The archive has the Sailfish RPM and systemd binaries but contains only a subset of the stock installation and omits its RPM database. The builder checks its release and protected EGL/GLES files against the original 466-package Sailfish installation in Lima and verifies the original package manifest and RPM database digest. The latter tree supplies the complete stock installation. Additional RPMs come from the sources in `stock-rpms.list`. The per-file stock provenance and the offline Device Lock solver plan are written under `work/builds/marble-rootfs-v1/evidence`.

The boot verifier unpacks the released tarball into a fresh ext4 image and attaches only a synthetic GPT disk to the Apple HVF guest. Stage 1A HAL artifacts, synthetic slot-A firmware partitions, and the guest evidence runner exist only in that disk fixture. Stage 1B supplies the exact Android boot v4 image components and kernel command line. The output serial log includes the kernel and boot-image digests.
