# Marble GNSS integration

`build-rpm.sh OUTPUT` builds adaptation-marble-halium-gnss 0.1-56.10.1 in the
native aarch64 Linux builder, using the existing Sailfish 5.3.0.26 headers and
release libraries. The six package-owned paths add the root service, private
launcher, GeoClue discovery helper and provider environment, plus the boot link.

The enabled `marble-official-gnss.service` starts after the Android and modem
services. Its two stock vendor children run as GPS uid1021 in the host QRTR
network namespace with a local-hardware socket filter. Socket and vendor-location
state live in a private volatile directory. Stopping the service removes that
state and its child processes. The stock GeoClue user provider controls acquisition;
the installed package does not change the user's master location or GPS setting.

The vendor AIDL entry implements version discovery, while positioning is exposed
through its HIDL2.1 service. The package scopes the discovery-name redirect and
AIDL-disable environment to the stock GeoClue provider.

`gnss-cold-gates.sh` verifies boot registration and a disabled GPS state.
`gnss-normal-toggle.sh`, run with the project's bounded upload wrapper and its
`PROBE`/`space` variables, checks off-on-off provider states and restores the exact
location configuration. `probe-geoclue-client --fix` requires a fresh position and
used satellites, and prints only status and counts. It does not print coordinates.
The probe executable is not installed by the RPM.

The current indoor test reached acquisition with zero visible satellites, so
outdoor/window-side satellite positioning remains unaccepted. The user deferred
that physical placement test. See the [current release report](../../../../../work/marble-mainline/release-official-lvm2-v2/FINAL-VERIFICATION-REPORT.md).
