# Marble media reopen comparison

[Phone results and current installation state](../../../../../../work/marble-mainline/audio-reopen-20261218/RESULT.md)

The paired recordings here consist only of control events from the existing driver. There is no recorded audio. Both app runs used the same generated 12 s file layout. The user identified the first as clear and the second as noisy. The paired analysis pins those two IDs and the boot to avoid silently associating another test with those responses.

## Trace

The bounded observer uses its own tracing instance and the monotonic clock. It selects 13 functions plus the existing read/write events for the two amplifiers and a register subset. It never reads an I²C register directly. Reading SYSINT an extra time would clear evidence. The normal driver reads it twice at start and twice at stop. Neither an entry in q6apm_write_async nor an accepted start measures speaker output.

The comparison requires accounting for all CPUs, matching boot IDs, ordered events, both amplifier generations, a single open/close per run and clean teardown. Kernel log timestamps and tracing timestamps need not share an epoch. Intra-driver timings use only the trace clock. The latched status cannot locate the instant when a flag was set.

~~~sh
python3 compare-starts.py "$CAPTURE_DIR"
~~~

## Isolated candidate

The patch changes SYSCTRL[15] in the loaded profile image of the synchronous media path. It keeps the archived ACF immutable. Selection requires the exact machine, PID2032 chip, I²C device 0-0034, channel 0, Music index/name, phase sync, retained firmware I²S configuration, record length and six register/value pairs. Normal music still uses slot 0 at the top and slot 1 at the bottom. The automatic selection is limited to the existing MM1 synchronous media trigger, excluding voice triggers, profile editing and other deferred starts.

The root-only boolean `/sys/module/snd_soc_aw88261/parameters/marble_top_legacy` defaults to Y for this diagnostic build. Setting it to N while media and calls are idle restores the previous input selection at the next full speaker startup. It does not reprogram an already running amplifier. The stop log includes the actually applied selection, generation, both reads and error codes. Neither this parameter nor the diagnostic change guarantees a fix. The separate gain-only patch is excluded.

Build on ARM64 using the prepared 7.2.8 tree and exact AW3 source archive. Keep the sibling v9-lifecycle and v9-shmem directories. The test directory contains the released codec under codec, the literal retry fixture under test-retry-irq, and the newly built codec-new.

~~~sh
bash build-codec.sh "$KERNEL" "$AW3" "$BUILD/codec-new"
CC=gcc python3 test-media.py "$BUILD/test-retry-irq/candidate-literal-retry-irq.c" "$BUILD/codec" "$BUILD/codec-new"
bash build-rpm.sh "$NATIVE10" "$BUILD" "$MODULES_LOAD" "$OUT"
~~~

The 96 comparisons include both chips, Music/Receiver/Voice, read errors, repeated starts after PLL faults, auxiliary switch off, asynchronous start, identity mismatches and rollback. Tests run the literal startup and shutdown paths using in-memory I²C. They verify the control delta, preserve the number of bus operations and check the recorded status without a new read. Analog performance and effects on the top auxiliary input need physical validation.
