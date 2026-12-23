# Apply media ordering after topology registration

Candidate 5 was installed and activated on 2026-12-17. The real late-probe marker
and a captured media start confirm BE start and both amplifiers’ final readiness
checks/unmute precede the first FE submit. The user confirmed the first group
was clean, then reported recurrent distortion. The bounded rolling capture
contains two complete, correctly ordered starts in that bad interval; the
policy fix does not resolve the whole audible defect. [Actual record](../../../../../../work/marble-mainline/audio-resume-20261216/ACTUAL-CANDIDATE5-RESULT.md).

The synchronized normal-hearing sample still submitted two FE buffers before
BE graph and amplifier triggers. Candidate 4's loaded version therefore did not
prove that its intended POST policy reached the real media frontend.

Its helper ran before card registration and traversed predefined links. The
board DT contains BEs; topology creates ordinary media FE runtime links later.
This patch runs the helper from the existing late probe, after amp-off and voice
route setup and after topology/PCM construction, before ALSA card publication.
It traverses the actual runtime list.

Graph identity is CPU DAI 0. The expected topology PCM ID is independently
checked as 0 to agree with the unchanged AW3 synchronous scope. Exactly one
dynamic non-BE playback runtime and nonatomic operation are required. Other
frontends and capture order are preserved. Missing, duplicate, renumbered or
incompatible media runtimes return EINVAL; that intentionally prevents the
whole card registering, so this candidate is tied to the pinned current topology.
This is a compatibility risk and must be checked before deployment.

`validate-runtime-registration.py` compiles the actual old/new helpers, late
probe and ASoC FE/BE trigger functions. Its topology phase adds FE links after
the old helper, reproducing old early sends. The new path passes 18 silent
registration/order/failure cases with sanitizers. DSP/amp boundary callbacks
are fixtures; the earlier coupled driver tests cover their implementation.

`build-machine.sh KERNEL LIFECYCLE_INPUTS MACHINE_INPUTS OUTPUT` pins the same
7.2.8 build configuration, symbols and source bases. It builds only the machine
module as r56.media-start2; candidate-4 AW3 and Q6 life2 are retained unchanged.

This repairs an observed policy-attachment
defect. Because the normal-hearing sample also had early sends, the defect has
not been proved to explain every noisy interval. Acoustic acceptance still
requires a real bad-state comparison. The pinned V5 baseline is unchanged.
