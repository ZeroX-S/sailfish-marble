> 2026-12-17 update: candidate 5 now applies the intended media policy from the
> late runtime probe; the actual BE/both-AW-ready/unmute-before-FE order is
> confirmed; the first group was clean, then distortion recurred. Candidate 4’s missing
> policy attachment and noise remain historical results below. Recurrence
> qualification has failed due to recurrence. [Current result](../../../../../../work/marble-mainline/audio-resume-20261216/ACTUAL-CANDIDATE5-RESULT.md).

> Current implementation update, 2026-12-16: candidate 4 was reinstalled after
> the independent startup repair and activated by one ordinary reboot. The phone
> loaded AW `r56.aw88263s3`, machine `r56.media-start1` and unchanged Q6 life2;
> module/RPM/service/slot gates passed. **Physical noise persists**: the user confirmed that noisy intervals still
> remain noisy. The first observation window did not capture the actual playback,
> so the next group needs a synchronized callback/register-operation trace. See the
> [implementation record](../../../../../../docs/marble-v9-parity-implementation-wave1.md).
> The older preparation and interrupted activation notes below remain historical.

> Current status, 2026-12-16: the earlier candidate-4 activation was interrupted
> by the graphics startup failure. Safe recovery rolled audio back to release 3.
> The independent startup repair and boot-feedback release 2 have now passed
> physical boots; audio noise remains unresolved. A new release-4 phone dry run
> passed on the restored system. [Current activation review](../../../../../../work/marble-mainline/audio-resume-20261216/REVIEW.md).
> The original review below is retained; its historical not-installed statements
> describe preparation time, not the entire device history.

# Marble media startup order, candidate 4

Candidate 4 is prepared locally. The phone remains on release 3; the user
reports intermittent rasp during real UI feedback. During consecutive UI
operations a good interval stays good and a noisy interval stays noisy.
The changes below fix a specific startup ordering gap. They do not establish
that the gap explains the entire persistent audible state.

## Comparison with v9

The v9 reference is the original Sailfish 5.3.0.22/GKI 5.10.245 system, with
audio RPM `1.0-3.marble1`. Its `marble_pal_speaker` ALSA plugin source was
recovered from the original build directory; the compiled plugin there
matches the extracted v9 payload SHA-256
`864391611ef8ae6249a7ada2f36ca60b4adbe6d738ad3d97081e045d285d7cce`.

| Boundary | v9 | Active release 3 |
| --- | --- | --- |
| PulseAudio scheduling | `tsched=0` | `tsched=0`, confirmed by read-only module inspection |
| AW ACF register profiles | Six device/profile register sequences | All six byte-identical to v9 |
| Optional monitor sections | Two sections, each with firmware `monitor_switch=0` | Sections removed; register sequences preserved |
| PCM transport | Fresh user ring and bounce buffer; blocking PAL writes | ALSA shared ring with asynchronous AudioReach submissions |
| Start completion | `pal_stream_start()` returns before the PCM pump thread starts; AW startup is synchronous | FE submits queued PCM, BE starts, AW work runs asynchronously |

The register comparison covers Music, Receiver and Voice for both devices.
The monitor result describes the firmware defaults; it does not prove that
no later v9 sysfs override was ever applied. The v9 resource configuration
disables PAL speaker protection. Enabling a new protection/monitor path is
not part of this candidate.

The original PAL `StreamPCM::start()` starts output devices, prepares the
session and starts it before returning. The vendor `aw882xx_mute(false)`
calls `aw882xx_start_pa()` under its mutex; the asynchronous workqueue call
is explicitly commented out. The v9 plugin only creates its pump thread
after `pal_stream_start()` returns.

In the prepared 7.2.8 ASoC core, default DPCM PRE ordering triggers the FE
before the BE. Q6's FE START queues real data immediately. The BE DAI starts
the Q6 backend before calling the AW codec triggers; release 3's AW trigger
only schedules work. These source-level orders lack a completion boundary
between amplifier readiness and the first data submission. A later successful
register snapshot cannot prove how that first submission was ordered.

## Change and scope

Two changes are required together:

1. The Marble machine driver assigns DPCM POST to ordinary media FE 0
   playback, so the BE completes before the FE submits data.
2. AW88263S uses a synchronous, bounded readiness wait for that initiating
   media FE. Both amplifiers must finish their existing PLL/analog checks
   and unmute before the BE returns successfully. Startup errors propagate
   before FE data is submitted.

The board/card guard remains `xiaomi,marble` / `SM8475-Xiaomi-Marble`.
The AW scope requires a dynamic, non-BE FE with ID 0, the current FE-update
marker and the same runtime as the BE. A connected but idle media FE cannot
select the synchronous path for another trigger. The callback additionally
requires `substream->pcm->nonatomic`; an unexpected atomic path fails with
`-EWOULDBLOCK` before I2C operations. Qcom's existing parser sets DPCM links
nonatomic, and ASoC propagates the FE flag to its BE.

Native voice FEs 3/4, wired FE 1, capture and other boards retain their
existing trigger behavior. An intentionally disabled DAPM route keeps its
deferred route-enable behavior. The PCM module remains byte-identical to
release 3; no buffer protocol, sound asset, volume policy or DSP topology is
changed here.

## Verification and limits

- Existing register, amplifier (20 groups/100 cycles) and PCM
  (34 groups/100 cycles) fixtures pass.
- A new coupled test compiles the real ASoC trigger functions, Q6 frontend
  queue/trigger, Q6 backend trigger and both real AW lifecycles. It reproduces
  the current order and the gaps in POST-only and synchronous-only controls.
  The combined change passes 15 groups/100 starts with GCC and Clang,
  AddressSanitizer and UndefinedBehaviorSanitizer.
- The coupled fixture covers absent clocks, second-amplifier I2C failures,
  backend failure, atomic-context rejection, FE-before-BE STOP, inactive or
  different runtime connections and the native-voice backend bypass.
- A separate test executes the real preparation loader loop with intercepted
  `insmod`: three private modules are selected in the original load order,
  other voice overrides remain selected, and already-loaded modules block.
- LLVM 19 AArch64 build against the accepted 7.2.8 config and Module.symvers
  passes with `W=1` and no warnings. The Q6 module SHA-256 remains
  `2c3d7c00bded15d0b34173b1fd62c1d879ae3cf683de21ff65464cc0376f7143`.
- RPM review verifies exact payload/source digests, unchanged dependencies
  and scriptlets, four changed files, one added private module and two
  unchanged files. The AW driver adds only the public exported
  `snd_soc_dpcm_get_substream` import.

The test fixtures model external hardware and DSP transport. They validate
ordering and error handling, not acoustic quality, real suspend or every
possible shared-backend state. Candidate 4 has not had a phone-side RPM dry
run, installation, boot or audible validation. No new phone action was used
while preparing this candidate. V5 remains the accepted release baseline.

## Artifacts and reproduction

RPM: `adaptation-marble-native-aw88263s-0.1-4.aarch64.rpm`

SHA-256:
`4a7d20ccae12da846981f16a3c659bf735c3e97cf10a1793e66f4d95b091d924`.

Modules: AW `r56.aw88263s3`, machine `r56.media-start1`, and unchanged Q6
`r56.7.lifecycle2`.

```sh
bash build-modules.sh PREPARED_7_2_8_KERNEL RELEASE3_INPUTS EXTRA_INPUTS MODULE_OUTPUT
bash build-rpm.sh MODULE_OUTPUT RPM_OUTPUT
python3 review-rpm.py RELEASE3_RPM RELEASE4_RPM RELEASE3_MODULES MODULE_OUTPUT
```

`RELEASE3_INPUTS` retains the existing 26-file pinned manifest. The additional
manifest pins the matching machine source, `soc-pcm.c`, `soc-dai.c` and
`q6apm-lpass-dais.c`; neither historical manifest is edited. The scripts live
beside the retained register/lifecycle recipes and use only those exact bases.

Installation is a separate approved transaction, with exact release-3 rollback
RPM retained first and a phone-side dependency/ownership preflight. Activation
requires one ordinary reboot; installation only reloads systemd metadata.
The last release-3 ordinary reboot encountered an `android-memfd` graphics
session failure and needed manual power recovery. That issue remains open.

After activation, `probe-initialization.sh` checks modules, services, package
integrity and current stream metadata read-only. Playback, recording and
suspend are separate user-approved work. Rollback uses the retained release-3
RPM and a separately approved ordinary reboot; live sound-card unloading is
not part of either path.
