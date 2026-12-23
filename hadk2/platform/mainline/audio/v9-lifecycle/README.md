> 候选6已部署；当前音频经首次手动服务恢复可用，完整自动启动门槛仍未通过，听感未测。
> 见[实际结果](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-v9-lifecycle-20261217/ACTUAL-RESULT.md)。

# V9 PID2032 reset / IRQ / device transaction alignment

This recipe pins the accepted AW3 source and ports the actual enabled V9 PID2032 device transactions and GPIO resources. The exact per-device ordered IRQ work is used; the reference disabled automatic IRQ reset/restart branch remains disabled.

Build the codec with `build-codec.sh KERNEL BASELINE_AW3 OUTPUT`, then package with `build-rpm.sh CODEC CANDIDATE5_MODULES OUTPUT`. `build-paired-boot.py` creates the paired DT image from the exact accepted boot image, preserving the kernel/initrd/loader code and UFS geometry.

Run the literal transaction, retry/IRQ, resource and paired-boot gates before deployment. Mainline ASoC/regmap/lifetime adapters remain; this does not claim whole GKI/PAL equivalence or acoustic acceptance. See the [concrete review](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-v9-lifecycle-20261217/REVIEW.md).
