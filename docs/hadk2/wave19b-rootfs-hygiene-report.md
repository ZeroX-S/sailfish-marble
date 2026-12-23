# Wave 19B · Marble root filesystem hygiene

The live repair and RPM rollout completed on Sailfish OS 5.3.0.26 with kernel `7.2.8-marble-hadk2`. All eight shared directories now have the expected metadata. Root-device scans found zero host ownership IDs and zero macOS sidecars. Full acceptance remains open on four pre-existing `systemd` group differences and SailDroid activation.

## Source changes and gate tests

- [build-live-rootfs.sh](../../platforms/xiaomi/marble-sailfish/build-live-rootfs.sh) suppresses CopyFile metadata and excludes existing Finder sidecars during rsync and tar. The NFC overlay copy assigns `0:0`. The full-root archive gate rejects host IDs while preserving valid system identities.
- [start-native-kms-session.sh](../../platforms/xiaomi/marble-sailfish/halium/graphics/start-native-kms-session.sh) probes for both protected GNU tar extraction flags. When unavailable, it uses BusyBox `tar -o` in private staging and publishes the two private renderer trees. [fetch-native-root.sh](../../platforms/xiaomi/marble-sailfish/fetch-native-root.sh) uses the same private-staging approach for its four boot overlays. The parity rootfs overlay uses both tar safeguards.
- [build-sensor-stack-rpm.sh](../../platforms/xiaomi/marble-sailfish/halium/peripherals/build-sensor-stack-rpm.sh) strips sidecars immediately after registry extraction and checks staging before writing the checksum manifest. The [sensor spec](../../platforms/xiaomi/marble-sailfish/halium/rpm/adaptation-marble-halium-sensors.spec) rejects metadata in the assets and declares `%defattr(-,root,root,-)`. The sweep added CopyFile suppression and exclusions to shell archive writers and explicit root defaults to adaptation specs.
- [check-packaging-hygiene.py](../../platforms/xiaomi/marble-sailfish/tools/check-packaging-hygiene.py) is executable and checks both RPM views. It passed clean RPM and tar fixtures and rejected the dirty baseline sensor RPM, independent header and cpio violations, tar sidecars and host IDs, an invalid archive, and an empty RPM directory. Shell syntax checks passed across 102 scripts, and the Python compile checks and `git diff --check` passed. [Gate self-test output](wave19b-rootfs-hygiene/evidence/gate-selftest.log)
- [check-rootfs-hygiene.sh](../../platforms/xiaomi/marble-sailfish/tools/check-rootfs-hygiene.sh) is executable and ships as `/usr/libexec/marble-hadk2-dual/check-rootfs-hygiene`. The live test passed its directory, RPM-owned asset, UID and sidecar checks. BusyBox on the phone supports `-user` and `-group` with numeric operands, so the final package uses `-user 501`. Its strict RPM group check failed on the four stock `systemd` rows below.

## Rebuilt and installed RPMs

| Filename | SHA-256 | Live RPM verification |
|---|---|---|
| `adaptation-marble-hadk2-dualboot-0.1-12.aarch64.rpm` | `8a2310aca02c936f167805aa1fd91cf39f4a7310255d3bd5c0a9f984a06d3633` | Exit 0 |
| `adaptation-marble-halium-fingerprint-0.1-56.9.aarch64.rpm` | `98233d08b8ae29378b028ec3e61ff2384f83624abc922e451af9fe9f05246880` | Exit 0 |
| `adaptation-marble-halium-official-std-0.1-21.aarch64.rpm` | `d907d8d1d55529a2b20c2e6bf93bf1088d55303fabd1113578aeb92f2b71dac8` | Exit 1 for SSU board-map mtime. `--nomtime` exit 0 |
| `adaptation-marble-halium-sensors-0.1-57.aarch64.rpm` | `c0c79bab057dd687ed6ba7eb77f7787a41573f5ff519622dff30d44406f93fe6` | Exit 0, zero missing AppleDouble rows |

macOS `rpmbuild` preserved the retained payload digests, file metadata and scriptlets against the exact v6 and v7 baselines. Dualboot adds the narrow, live-root-only OTA migration in `%post`. Official-std retains its HWC2 dependency and compatibility provides for releases 19 and 20. The first dry run exposed installed exact-version pins. The final builds provide fingerprint 56.8, sensors 56 and the sensors 56 configuration capability.

The four rebuilt RPMs and six original v7 RPMs passed the hygiene gate before the live repair. Transfer digests matched. The final four-RPM dry run and coordinated upgrade passed. Dualboot was then rebuilt and reinstalled at release 12 to correct the BusyBox scan predicate. Its replacement dry run and reinstall passed, and the final four artifacts passed the packaging gate again. Sensor verification matched all 221 lines of the installed `/usr/share/marble-halium/sensors/SHA256SUMS` and the pre-change live manifest. All 214 AppleDouble entries were dropped from the new RPM. The prior RPM emitted warnings while removing already-absent sidecars. [RPM build and deployment evidence](wave19b-rootfs-hygiene/evidence/)

## Live phone acceptance

Package managers were idle. The repair used the exact Wave 19A inventory. The 36 retained RPMs and the three real MCE/IR configuration files kept their SHA-256 digests and finished at `644 0:0`. The six Zypp cache directories finished at `755 0:0`. All three loose sidecars passed the AppleDouble magic and RPM ownership checks before removal. Both Marble voice directories, all three route blobs, and the fingerprint license directory are RPM-owned with the requested modes and `0:0` ownership. The voice blobs still match the three Wave 19A digests. [Exact live output](wave19b-rootfs-hygiene/evidence/acceptance-live.log)

```text
755 0:0 /
755 0:0 /usr
755 0:0 /usr/lib
755 0:0 /usr/lib/systemd
755 0:0 /usr/lib/systemd/system
755 0:0 /usr/libexec
755 0:0 /usr/share
755 0:0 /usr/share/licenses
```

```text
=== filesystem
.M.......  g /proc
VERIFY_EXIT=1
=== systemd
.M.......  g /etc/udev/hwdb.bin
.M.......  g /var/lib/systemd/random-seed
.M....G..  g /var/log/btmp
.M....G..    /var/log/journal
.M....G..  g /var/log/wtmp
.M....G..  g /var/run/utmp
VERIFY_EXIT=1
ROOT_SCAN|uid:501|count=0
ROOT_SCAN|gid:20|count=0
ROOT_SCAN|gid:50|count=0
ROOT_SCAN|appledouble_or_ds_store|count=0
rpm_verify|package=filesystem|ug=0
rpm_verify|package=systemd|ug=4
FAIL|check=rpm_verify_systemd
rootfs_scan|check=uid501|count=0
rootfs_scan|check=mac_metadata|count=0
rootfs_hygiene|shared_dirs=8|rpm_owned_assets=4|errors=1
ROOTFS_GATE_EXIT=1
```

Wave 19A recorded the same four residual group rows before remediation. They are outside the live repair allowlist. The `/var/run/utmp` entry resolves to `/run/utmp` on a separate filesystem. The gate correctly fails closed.

SailDroid activation was skipped after source inspection showed that the command rewrites launchers in `/home/defaultuser/.local/share`. It has no activation stdout, stderr, or exit code. The read-only check ran the release's own `trusted()` on both the executable and release directory, followed by `Setup.verify()`. Its output was:

```text
SAILDROID_TRUST=pass
SAILDROID_RELEASE_VERIFY=pass
SAILDROID_READONLY_EXIT=0
```

The root-only snapshot was mode `0600 0:0`. The snapshot and RPM staging directory were removed. Final health reported:

```text
CLEANUP=pass
SYS_FAILED=0
USER_FAILED=0
LIPSTICK=active
WAKELOCKS=mce_display_on
TEMP_WAKELOCKS=0
```

## Sealed v7 bundle

The bundle contains the four Wave 19B RPMs and four retained v7 RPMs. The superseded dualboot 11 and official-std 20 RPMs were removed. The release README has the Wave 19B upgrade and verification commands. Packaging hygiene passed **8/8** RPMs, and `shasum -a 256 -c SHA256SUMS` passed **14/14** entries. All three Lima VMs showed `Stopped`. [Release verification](wave19b-rootfs-hygiene/evidence/release-final.log) · [Lima status](wave19b-rootfs-hygiene/evidence/lima-final.log)
