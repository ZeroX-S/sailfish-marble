# Marble V9 TDM bit clock

Use the [paired native8 build](paired/build.sh) for this experiment. **The unpaired native7 build in this directory failed on the phone.** Its driver accepted the inverted PRM request but the DSP rejected GRAPH_START on port 56. The earlier patches are retained as source inputs to native8. Use the exact native6 RPM for rollback.

Native8 keeps the native6 PCM, machine and amplifier binaries and adds a coordinated clock provider and LPASS backend. The two operations have different packet formats.

| Operation | Field values |
| --- | --- |
| PRM hardware clock 0x0800102c | Count 1, DSP ID 0x204, rate 12288000, attribute 4, root 0 |
| AudioReach TDM sink 0x0800113c | Automatic ID and frequency, attribute 4, root 0 |

The output module instance is looked up in the active graph. The vendor calibration instance 0x428f is not reused. The current topology uses 0x6061. The sink gets the matching setting after media format and before graph preparation. The DSP command uses the same shared APM lock, result and wait queue as the existing media path. The prepare path skips the existing voice bridge and capture. The underlying physical clock can still be shared with voice. The paired driver has no in-call acoustic qualification.

The clock switch is root-only and defaults on. A change applies on the next full clock prepare. The sink uses the attribute actually selected on a successful vote. Failed requests and release clear the selection. While idle, setting the switch to N returns future prepares to their original mode until reboot. This is a diagnostic fallback only. Persistent rollback uses the approved native6 RPM.

## Build and checks

Use the prepared ARM64 7.2.8 tree with LLVM 19. The build pins the original RPM, kernel configuration, exported symbols, relevant sources, and the reference LPASS module. Run from this directory in the builder.

~~~sh
bash paired/build.sh "$KERNEL" "$NATIVE6_RPM" "$OUTPUT" "$STANDARD19_LPASS_KO"
CC=gcc python3 paired/validate.py "$OUTPUT" "$CLOCK_FIXTURE" "$MODULES_LOAD"
~~~

The fixture is the output of [the offline encoder replay](../../../../../../work/marble-mainline/audio-noise-20261218/replay-clock.py). The exact [module list](../../../../../../work/marble-mainline/audio-v9-tdm-20261218/modules.load) has 40 entries. The install worker is specific to the audited 7 → 8 transition. It does not replace active modules. [check-live.sh](paired/check-live.sh) reads the exact deployed module IDs, activation and DSP logs. A pre-vote GET_SPF_STATE timeout is reported separately and is not a pass of the complete startup sequence.

[Phone result](../../../../../../work/marble-mainline/audio-v9-tdm-20261218/RESULT.md)
