# Native audio initialization, recovery and PCM position candidate

Release 3 is installed and active on boot
`1a022ebd-774e-446c-999b-99d9187c31be`. Its offline tests, matching-kernel build,
phone-side RPM dry run and read-only initialization checks passed. The first
ordinary boot failed to start the graphics session at its `android-memfd`
guard; the user recovered the phone with the power key, and the current boot
has an active UI and camera service. This is not a clean ordinary-reboot pass.
The user confirms intermittent noise persists with release 3. During continuous
UI operation, good intervals remain good and noisy intervals remain noisy.
No controlled playback, recording or suspend test was performed after activation.

The subsequent [v9 startup-order comparison and candidate 4](../start-order/README.md)
are prepared locally. Release 3 remains active; the new candidate has not been
installed or acoustically validated.

The work prioritizes initialization, idle shutdown and suspend recovery.
Sound assets, user volumes, PulseAudio policy and the native voice PCM protocol
are preserved.

| Boundary | Candidate behavior |
| --- | --- |
| Initialization | Load/reset the ACF and calibration while hardware mute and power-down are asserted, before PCM data can start. |
| Start | Require a real PCM START; poll actual PLL, boost and class-D readiness, with a bounded timeout. |
| Stop | Publish cancellation before waiting for I2C work; mute, allow settling, then disable TX and amplifier power. |
| Idle controls | Cache target volume while idle or suspended instead of issuing I2C writes. |
| Suspend | Drain/cancel pending starts and invalidate retained hardware state through ASoC component callbacks. |
| Resume | Keep output disabled; force fresh initialization and PCM preparation before a new START. |
| Routing | Support a DAPM route being disabled/re-enabled while its PCM remains running. |
| PCM queues | Count DSP-owned periods, bound submissions to the ring, and resynchronize pointers during prepare/reset. |
| PCM position | Report exact completed periods, wrap the full ring to zero, and ignore a previous run's counter until a fresh completion. |
| Errors | Propagate I2C/graph errors; do not reuse a graph after an ambiguous management failure. |

The amplifier checks `0x0311`, including boost and class-D readiness. The
previous startup check only required the PLL/clock subset. Firmware loading
moves out of the asynchronous output-enable worker. Initial activation polls
readiness rather than waiting a fixed 30 ms and then resetting/reloading a
running audio path.

The raw PCM driver previously advertised pause/retained resume with empty
trigger handling. The candidate removes those unsupported capabilities so
ALSA userspace performs a complete prepare on resume. Playback buffers are
not sent before START, and stopped/suspended queues cannot submit stale
application pointers. Failed sends produce an XRUN; ambiguous graph-command
failures require closing/reopening the stream.

Queue credits and reset alignment are adapted from Perry Dale's proposed
[queue guard](https://lists.openwall.net/linux-kernel/2026/11/20/3275) and
[reset/credit](https://lists.openwall.net/linux-kernel/2026/11/20/3277) patches.
The START gate, native voice guards and full-prepare resume policy are local
adaptations. The proposed upstream series is not treated as device validation.

Release 2 missed a prerequisite in the pointer function: it still subtracted
one frame from completed periods. When the last queued period completes,
ALSA can remain RUNNING with `hw_ptr = appl_ptr - 1` even though the DSP queue
is empty. The release-3 patch backports the modulo calculation from accepted
Linux commit
[0ea3e0b196f9](https://github.com/torvalds/linux/commit/0ea3e0b196f9dcc17b40ac881a6efef06459975b).
The pinned core also retains its previous completion counter when allocating
new buffers. A frontend-local validity flag masks that counter until an
accepted completion in the new run. Prepare, STOP and SUSPEND invalidate the
flag under the existing PCM stream lock. Voice and push/pull paths keep their
existing pointer behavior. The frontend does not access the core's private
structure fields, and the core module is not replaced.

## Verification completed

The tests compile the actual driver functions against deterministic ALSA,
workqueue and register-bus fixtures, with AddressSanitizer and
UndefinedBehaviorSanitizer. They do not open an audio device.

- Amplifier: 20 test groups and 100 power/suspend cycles. Includes missing
  clocks, incomplete analog readiness, timeout, I2C failure, cancellation
  during the final unmute write, inactive/running route changes and idle
  volume caching.
- PCM: 34 groups and 100 suspend/reprepare cycles. Includes stop/drop ACK,
  pre-start writes, buffer credits, boundary wrapping, reset, send failure,
  graph failure, capture shutdown and the native voice bypass. The tests now
  compile the actual pointer function and feed its positions through ALSA
  wrap/stop-threshold bookkeeping. Rings with 2–8 periods, stale counters in
  playback/capture, and stopped/duplicate completions are covered.
- Negative control: the actual old ACK code submits 53,000 periods after STOP
  in a two-period ring fixture; the candidate submits none in that state.
- Release-2 negative control: the real old pointer leaves a drained stream at
  959/960 frames and RUNNING; reprepare reports the stale position 479. The
  candidate reaches 960, detects underrun and reports zero before a fresh
  completion. The original 25 groups used an idealized pointer and missed
  these failures.
- Native voice hardware descriptor remains byte-identical; its null private
  data bypass is tested explicitly.
- Native AArch64 kernel build uses LLVM 19, `W=1`, the accepted 7.2.8 config
  and Module.symvers. Both modules compile without warnings.
- Release 3 passed dependency and ownership checks with `rpm -Uvh --test`
  on the phone. Installed files and the loaded release-2 drivers stayed
  unchanged. The rebuilt amplifier module is byte-identical to release 2;
  the PCM module's imported symbols are unchanged.

The current boot has no successful whole-phone deep-suspend record. The
above cycles are offline simulations, not a phone suspend or acoustic pass.
Runtime PM is not newly enabled on the I2C devices, and shared supplies are
not toggled. The candidate uses the existing DAPM/ASoC power lifecycle.

## Artifacts and reproduction

The release-3 RPM SHA-256 is
`adc9a17f9152ee7d77473dd07df5eff409bf53a0623ed1160120bc0346632698`.
It contains private modules `r56.aw88263s2` and `r56.7.lifecycle2`, the verified
preparation helper, its service drop-in and the module autoload policy.
It upgrades only the existing private native audio package. The original
standard-19, audio-56.6 and voicecall-56.7 files are untouched.

`build-modules.sh PREPARED_KERNEL VERIFIED_INPUTS OUTPUT` verifies the input
manifest, config and symbols, applies the register, lifecycle and position
patches, runs all offline
tests and builds the modules. `build-rpm.sh MODULE_OUTPUT RPM_OUTPUT` packages
them. The source archive includes the exact r56/native base files, matching
headers, configs, symbols, patches and build/test scripts.

## Device activation and pending steps

Release 3 was separately approved and installed. Its ordinary boot required
manual power recovery after the graphics-session failure described above.
Installation
only reloads systemd metadata; it never hot-unloads the sound card or writes
boot images/Slot B. Release 3's initialization gate passed after USB, OS,
changed boot ID and kernel verification.
`probe-initialization.sh` defaults to release 3; pass `2` to inspect release 2.
It only
checks installed modules, initialization, services and logs. It does not play,
record, suspend or change configuration.

A later real suspend/wake test and any audible test are separate steps. Each
must be described and explicitly approved first. After one approved audible
group, wait for the user's result before doing anything audible again.

Rollback from release 3 uses the retained release-2 RPM
(SHA-256 `92046279958b6a7dd2202d25213e45fe82749e757b11ccc841988b8e542748c6`)
followed by an approved reboot. Hot card reload is not part of the procedure.
