# Marble Sailfish OS 5.3.0.22 packaging

Run from a macOS host with the existing AArch64 `marble-hadk` Lima builder and Apple HVF QEMU.

```sh
MARBLE_PACKAGING_REVISION=v7 device/packaging/build-rpms.sh
MARBLE_PACKAGING_REVISION=v7 device/packaging/build-rootfs.sh
```

The first command reads the production bundle payloads, checks `marble-sources.tsv`, and builds native RPMs in Lima. `inventory.tsv` records source-to-destination decisions, including earlier source layers superseded by later fixes. `rpm-files.tsv` describes the actual package payloads. The index and package checksums are in `work/builds/marble-rpms-v7/repo`.

The rootfs builder accepts the verified base runtime tarball as its optional first argument. The archive has the Sailfish RPM and systemd binaries and the original 466-package installation in Lima supplies the remaining stock files and complete RPM database. The builder pins the base package manifest and database and compares protected EGL/GLES files before and after building. Additional RPMs come from `stock-rpms.list` and are pinned by SHA-256 in `stock-rpms.lock`. The consumer request set is in `official-ux-packages.txt`. Its resolved RPMs are cached in `work/builds/sfos-5.3.0.22-official-ux-rpms`. The rootfs build records stock package provenance, the Device Lock solver plan, and the individual verification gates under `work/builds/marble-rootfs-v7/evidence`.

The two-boot runner under `work/builds/release-v7/evidence` installs each Recovery ZIP on a synthetic GPT disk in Apple HVF QEMU, then cold-boots the bytes read back from `boot_a`. The system-only test checks that the seeded firmware partitions retain their original hashes. Recovery checks for a pristine wizard state before applying the QEMU-only audit overlay, which supplies completion markers for the headless guest. The release rootfs leaves the official setup wizard enabled for first boot.

The USB adaptation owns the production confirmation file, MDM policy, and ECM
rescue files. USB Dropbear generates its host key when the gadget starts and
uses public-key authentication. Stock OpenSSH starts with the Remote Connection
listener and generates its keys on demand. The rootfs builder checks all 235 kernel module
vermagic strings, including `goodix_tee`, and runs separate depmod symbol and
CRC checks against the pinned kernel inputs.
