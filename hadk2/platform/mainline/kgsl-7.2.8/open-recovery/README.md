# KGSL failed-open reference balance

This is an isolated build and test. The patch is outside the parent driver's numbered default patch set. It has not been installed. A failed open of an Adreno device used to drop a runtime PM reference that the driver had skipped acquiring. A separate negative resume on a non-Adreno device retained a usage count. The patch tracks whether an open took a reference and uses the balanced resume helper. A rate-limited error includes the stage and the original return code.

On the ARM64 builder, export the KGSL commit 9ae39989ab1fe8e2bbcbd5245a0dc1e353e72473 into an empty directory. Use the r56 symbols and config, a clean 7.2.8 source tree and a new output directory. The offline builder applies the three original patches, builds the reference, then applies the fourth in the temporary copy only.

~~~sh
bash build-offline.sh "$RELEASE" "$LINUX" "$EXPORTED_KGSL" "$OUTPUT"
CC=gcc python3 test-open.py "$OUTPUT"
~~~

The fault tests compile the literal open functions with stubbed device operations. They check allocation, first open, process creation, missing device, failed resume and success. They do not identify the cause of the phone's initial failure. Avoid restarting HWC2 on a live desktop.

[Observed startup failure and comparison](../../../../../../work/marble-mainline/audio-right-path-20261218/graphics/RESULT.md)
