> Actual recovery completed on 2026-12-16. Sailfish reached the real desktop,
> the user confirmed its screen, and one ordinary `systemctl reboot` returned
> with a new boot ID and all quiet gates passing. Native audio was rolled back
> to release 3, and the early sensor graphics guard was installed separately
> from startup-readiness release 2. All six LUN GPT pairs passed post-boot
> CRC/mirror checks. See the
> [live recovery result](../../../../../work/marble-mainline/release-staging-20261220/retained/wave11i-ui-audio-ozwpswhz/readonly-rescue/live-recovery-20261216-194851/RECOVERY-RESULT.md).
> The investigation text below describes earlier states, not the current phone.

# Marble startup readiness repair

The filesystem repair and package installation were applied on 2026-12-16.
The root filesystem passed a full offline read-only check after installation.
Real startup validation is **blocked before Sailfish**. The initial boot
returned to OEM fastboot. The last USB observation after requesting the
temporary diagnostic mode was Qualcomm 9008. The reviewed raw GPT
activation plan was incomplete: it changed A/B boot attribute bytes without
swapping the corresponding partition type GUIDs or selecting the UFS boot LUN.
This can make Qualcomm reject both disk boot and every temporary RAM boot.
The original reviewed archive is retained as historical evidence, not a
validated recovery recipe. `plan-gpt-a-recovery.py` is disabled and cannot emit
patch files. Do not reuse historical `primary-after.bin`/`backup-after.bin`
as a complete slot recovery.

Two failed boots originally exited at the
existing `android-memfd` gate before desktop startup. The system root also has
confirmed inode/allocation metadata inconsistencies; its complete private
12 GiB backup is verified before any write.

The additive `adaptation-marble-startup-readiness-0.1-2.aarch64` package adds
five files. Android gets an `ExecStartPre` barrier that verifies a current-boot
config bind or completes the existing verified graphics preparation. The HWC
script confirms memfd readiness in the same Android session using bounded
RPCs and monotonic time. Existing hardware gralloc/EGL/HWC tests are retained.
Camera starts after the HWC readiness gate. Installation reloads systemd
metadata and starts no service. Kernel, audio modules and original scripts
are preserved.

The `zz-` drop-ins must sort after the vendor `90-` and `99-` resets. Tests
using the installed systemd 238 reproduced a draft numeric `100-` hook being
cleared by `90-`; the retained hook and camera ordering are checked in the
corrected transaction. This configuration test executes no service. Successful
package installation and these offline tests do not establish a successful boot.

`validate-startup.py` exercises nine barrier and seven memfd cases in a
private Linux mount namespace. Bind identity uses real bind mounts; external
hardware/container dependencies are fixtures. `validate-gpt-plan.py` now checks
that the retired activation planner refuses all calls and writes no artifacts,
including under Python optimization. The historical plan/commit tests verified
byte diffs and write mechanics but missed Qualcomm slot semantics.
These are configuration and lifecycle contracts, not real boot or acoustic
acceptance.

`build-rpm.sh STANDARD19_RPM OUTPUT` pins the complete baseline RPM digest and
the original HWC script before applying the small readiness change. The
package requires standard 19 and HWC base 56. `inspect-slot-gpt.py` checks the
captured Marble boot/ABL type GUIDs against the active boot attributes. It
explicitly reports UFS boot LUN as unobserved; GPT CRC validity alone is not
slot readiness.

Persistent application is separate from the read-only rescue work. Keep the
private root backup, raw GPT backups and exact reviewed hashes; repair and
verify the unmounted root and install/verify the new package. Slot recovery must
verify all coupled state before changing it. The older reference ABL erases
the LUN. In offline replays of the Marble HyperOS 3.0.5.0 and LineageOS 22.2
loaders, the normal GPT update path skipped that erase. Both moved the backup
entry array, resized `xbl_sc_logs`, and emitted a backup header with an invalid
self LBA. The installed Sailfish checker rejected both modeled outputs. The
factory template also changes the unique boot GUID pinned by U-Boot.
These tests used simulated storage and do not establish the installed ABL
version or the phone's current slot state. Never use a metadata-only rehearsal
image as a system backup. Real boot validation and the authorized one normal
OS reboot remain pending.

Further execution of the pinned attribute updater exposed another incompatibility.
Its backup window starts six sectors before the final GPT header, while the
historical capture advertises a later entry array. A subsequent retry update
invalidated the captured backup in both offline models. An aligned entry array
and corrected self-LBA passed two subsequent updates and the original Sailfish
checker. A backup-first direct sector sequence also passed interruption
fixtures. OEM Fastboot currently lacks that direct access path, and its normal
formatter has intermediate states with neither GPT copy valid in the conservative
fixture. No new phone write was performed. See the
[precise recovery validation](../../../../../work/marble-mainline/release-staging-20261220/retained/wave11i-ui-audio-ozwpswhz/readonly-rescue/gpt-precise-validation/GPT-RECOVERY-VALIDATION.md)
for exact write ranges and the unavailable device reads.

The December 16 journal comparison found an earlier failure in both failed
boots. Sensor preparation checks the graphics configuration bind before
Android's `ExecStartPre`. If the bind is absent, the installed 0.1-2 fallback
can prepare graphics too late to include the sensor fragment. An offline
sensor pre-start guard preserved both fragments in the test namespace. It has
not been installed. The first hardware preparation failure is absent from the
retained journal. See the [offline investigation](../../../../../work/marble-mainline/release-staging-20261220/retained/wave11i-ui-audio-ozwpswhz/readonly-rescue/OFFLINE-ROOT-CAUSE.md)
for evidence and test limits.
