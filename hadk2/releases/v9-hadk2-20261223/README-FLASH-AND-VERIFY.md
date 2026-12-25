# Redmi Note 12 Turbo (`marble`, SM7475) — Mainline `7.2.8-marble-hadk2` + Sailfish OS 5.3.0.26 Release v9

## Verified Artifacts (Wave 23 — 2026-12-23)
- `boot/boot-marble-7.2.8-hadk2-v9.img` (34,607,104 bytes, SHA-256 `fd1a47dab3cfa54041e7f8e48ee647f00ac9b82f2ad3966dc6c46695eb108ba4`):
  - UFS Stage-1 U-Boot loader + 1 MiB inner FIT (`a7dc79ee...`) containing `7.2.8-marble-hadk2` `#2 SMP PREEMPT Wed Dec 23 15:14:29 CST 2026` kernel (`854eca9e...`, **0/16,082 `vmlinux` symbol CRC drift**), 19-module production LVM2 ramdisk, and production v9 DTB (`a5e2c660...`).
  - **Retains Wave 22 fixes**: `pcie-qcom.c` `s2idle` OPP preservation (`patches/wave23-0002-pcie-qcom-keep-opp-and-icc-in-s2idle.patch`) and `ramoops@a7000000` `1M/1M/1M` panic dump slots.
  - **Wave 23 `dwc3-qcom.c` peripheral L2 fix** (`patches/wave23-0003-dwc3-qcom-host-only-l2-check.patch`): gates `port-1 HS-PHY not in L2` `dev_err` to host mode (`dwc3_qcom_is_host(qcom)`), eliminating 55+ spurious peripheral-mode errors across `s2idle` cycles (`dmesg_dwc3_l2_err=0`).
  - **Wave 23 DTB & cmdline hardening**:
    - Added `/soc@0/codec@33f0000/qcom,dmic-sample-rate = <600000>` (`0x927c0`, matching stock V9 `va-macro@33F0000`), eliminating `qcom,dmic-sample-rate dt entry missing` (`dmesg_dmic_missing=0`).
    - Added `oops=panic audit=0` (`dmesg_audit_lines=0`; combined with `panic=10` + `ramoops 1M/1M/1M`, any future kernel Oops cleanly reboots & preserves crash logs instead of hanging indefinitely).
    - Removed `clk_ignore_unused pd_ignore_unused regulator_ignore_unused` from both DTB `/chosen/bootargs` and U-Boot `bootargs=` after auditing all 34 DT regulators (0 unreferenced); verified on both two-stage RAM-boot (`1dfb5a09`, 5/5 clean `s2idle`) and permanent UFS cold boot (`ce8f7e67`), with camera/video/GPU/display power domains cleanly `suspended` and `APSS`/`Modem`/`SLPI`/`SLPI_island` deep-sleeping.
  - Live-flashed to `boot_a` (Slot A only; `boot_b` untouched), verified via byte-exact SHA-256 readback (`head -c 34607104 /dev/disk/by-partlabel/boot_a`), and passed full permanent cold-boot gate.
- `rpms/adaptation-marble-hadk2-dualboot-0.1-22.aarch64.rpm` (SHA-256 `10f6760ec41573377c2bc8e92e0dcfb93b3a30246b3088b1a08362169bdb3cab`):
  - **Wave A7 `ipa.ko` post-SSR filter-table SRAM corruption fix & TX-suspend wakeup** (`patches/wave23-0007-ipa-fix-filter-table-reset-index-and-wakeup.patch`, 168/168 symbols verified, 0 drift; compiled with `LLVM=-19` / `clang-19`, `.note.gnu.build-id` SHA-256 `771cbf41c99fedcac0fe69fd0e1c1224879959fba18fc05c227e46b0ff03b11c`):
    - Fixes upstream `drivers/net/ipa/ipa_table.c:ipa_filter_reset_table()` passing raw `endpoint_id` (`12`/`15` on IPA v5.1) instead of the dense filtered-endpoint index (`1`/`2`) to `ipa_table_reset_add()`, which previously overflowed by `+0x80` into slot 0 (the endpoint bitmap) of adjacent `IPA_MEM_V4_FILTER` / `IPA_MEM_V6_FILTER_HASHED` / `IPA_MEM_V6_FILTER` tables during `ipa_modem_crashed()` and broke post-SSR IPv6 RA (`DataFailCause 2250`) and VoLTE/VoNR IMS until reboot.
    - Adds `pm_wakeup_event(ipa->dev, 3000)` on `IPA_IRQ_TX_SUSPEND` in `ipa_interrupt.c`.
    - Live-verified via `systemctl restart marble-halium-modem.service`: without rebooting, `rmnet_data0` RX, global IPv6 RA (`proto kernel_ra`), IPv4 cellular data, 5G SA NR, and VoNR IMS (`Registered=true, VoiceCapable=true, SmsCapable=true`) all self-recover in ~9s.
  - **Wave A7 `qcom_glink_smem.ko` modem-only `s2idle` wakeup hold & `smp2p-modem` wakeup** (`patches/wave23-0008-glink-smem-modem-wakeup-hold.patch`, 37/37 imports + 2/2 KABI exports `0x26486fc6`/`0x4fe311b0` verified against `qcom_common.ko`):
    - Enables `device_init_wakeup` strictly on `label == "modem"` (`4080000.remoteproc:glink-edge`, leaving `adsp`/`slpi`/`cdsp` untouched) and holds a bounded 4000 ms `pm_wakeup_dev_event()` on RX IRQ so `autosleep` does not re-freeze userspace 10 us after `ath11k` cold-resume (preventing `nr5g_rrc_misc.c:639` modem watchdogs).
    - Installed via `/lib/modules/7.2.8-marble-hadk2/marble-overrides/qcom_glink_smem.ko` + `/etc/depmod.d/10-marble-overrides.conf`, SHA-256-verified in `phone-core-typec.sh`, and synchronized in `modem-ipa/` + `ipa.sha256`.
    - Enables `/sys/bus/platform/devices/smp2p-modem/power/wakeup` via `/etc/udev/rules.d/96-marble-modem-wakeup.rules`, `configure-fastwake`, and `%post` so modem SSR notifications wake `s2idle` immediately.
  - **Wave A7 `modem-start` post-SSR recovery fixes**: fixes `awk` quote escaping in `ofono_bool_true` / `ofono_str_val` (unit-tested at build time and live on BusyBox `awk`), tightens `remoteproc` (0.5s) and `rmnet_ipa0` (0.2s) polling, reconciles `ofono` `Online` state first (waiting up to 8s for `Online=false` and tolerating `InProgress`), and only clears `vendor.ims.modemssr` + restarts `marble-official-ims.service` if `org.ofono.IpMultimediaSystem` (`Registration=auto`) does not self-register within 6s.
  - **Wave A6 `msm_kgsl.ko` non-fatal AHB log-once override & `journald` retention** (`patches/wave23-0006-kgsl-log-once-benign-marble-ahb-error.patch`, 485/485 symbols verified, 0 drift; compiled with `LLVM=-19` / `clang-19`):
    - Logs the known non-fatal Marble UM/SQE AHB bus error (`0x10008e07 / 0x12144`) once per boot at `dev_info_once` while keeping all other real AHB bus errors at `dev_crit_ratelimited`, eliminating 2,000+ lines/hour of kernel/journald log flooding.
    - Installed cleanly via `/lib/modules/7.2.8-marble-hadk2/marble-overrides/msm_kgsl.ko` + `/etc/depmod.d/10-marble-overrides.conf` (zero RPM conflict with `kernel-adaptation-halium-marble-hadk2`) and synchronized into `/usr/share/marble-hadk2-dual/hwc2/gpu/msm_kgsl.ko` + `hwc2.sha256` (10/10 OK).
    - Tunes `/etc/systemd/journald.conf.d/90-marble-sync.conf` to `SyncIntervalSec=30s`, `SystemMaxUse=200M`, `SystemMaxFileSize=16M` so previous-boot journal files are retained across reboots.
  - **Wave A1 + A5 `qcom-iris.ko` v2 PAS lifecycle, null-IOVA & IRQ deadlock fix** (`patches/wave23-0001-qcom-iris-pas-context-and-null-iova-guard.patch`, `patches/wave23-0005-qcom-iris-fix-error-state-and-irq-deadlock.patch`, 156/156 symbols verified, 0 drift; compiled with `LLVM=-19` / `clang-19`):
    - Wave A1 migrates `iris_firmware.c` from legacy `qcom_mdt_load(..., NULL)` to `devm_qcom_scm_pas_context_alloc` + `qcom_mdt_pas_load` + `qcom_scm_pas_metadata_release` and guards `dma_free_attrs` on `arp_pool` / `fw_buf`, fixing the TZ XPU External Abort (`0x96000010` on `PA 0xfe406000`).
    - Wave A5 fixes the upstream `IRIS_CORE_ERROR` clobber in `iris_core_init()`, re-initializes `core_init_done`, guards ISR register reads with `core->vpu_powered`, switches `iris_vpu_power_off()` to `disable_irq_nosync()`, and calls `synchronize_irq()` outside `core->lock`, eliminating the `core->lock` / `disable_irq` AB-BA deadlock that froze `s2idle` tasks in `D` state after an SMMU `SYS_ERROR` fault.
  - **Wave A4 `ipa.ko` SSR deadlock fix** (`patches/wave23-0004-ipa-ssr-bounded-gsi-wait-and-channel-recovery.patch`, 167/167 symbols verified, 0 drift): bounds `gsi_trans_commit_wait` / `gsi_channel_trans_quiesce` / `ipa_cmd_pipeline_clear_wait` with timeouts instead of infinite `wait_for_completion()`, defers stalled AP command channel reset + table/memory cleanup to `QCOM_SSR_AFTER_SHUTDOWN` (`gsi_channel_recover()`), fixing the live-captured `rproc_recovery_wq` D-state deadlock in `ipa_modem_notify -> ipa_table_reset -> gsi_trans_commit_wait` that permanently froze `remoteproc2` and held `4080000.remoteproc` wakelock.
  - **Wave A2 + A5 `marble-halium-modem` SSR crash-recovery**: keeps `rmtfs`, `oem_tftp`, and `firmware_class.path` alive across up to 30s (`15x2s`) of transient kernel modem SSR before exiting, holds a short `marble-modem-ssr` wakelock across recovery (always released on return/exit), brings recreated `rmnet_ipa0` back `UP` after `ipa_modem_start()`, refreshes `marble-official-ims.service`, reconciles `ofono` modems (`/ril_0`, `/ril_1`) that are `Powered=true`, `Online=true`, `SimManager Present=true` (preserving Flight Mode when `Online=false`) when `qcrilNrd` lands in `Radio Off(0)`/LPM after SSR, updates `modem.sha256` (5/5 OK), and sets `Restart=on-failure` / `RestartSec=5s` / `StartLimitBurst=5`.
  - **Wave C system tuning**:
    - 2 GiB ZRAM (`/dev/zram0`, `lzo-rle`, priority 100, `vm.swappiness=60`, `vm.page-cluster=0`) via `marble-zram.service` (0 systemd ordering cycles, `/tmp` cleanly mounted `tmpfs`).
    - `95-marble-gpio-keys-ro.rules`: sets `/sys/devices/platform/gpio-keys/disabled_keys` to `0444` so `mce` cannot trigger kernel `-EINVAL` on `KEY_CAMERA_FOCUS`.
    - `90-marble-sync.conf`: tunes `journald` to `SyncIntervalSec=30s`, `SystemMaxUse=200M`, `SystemMaxFileSize=16M`.
    - Stages `gunyah_wdt.ko` (9/9 symbols verified) in `/usr/share/marble-hadk2-dual/diag/` (not auto-loaded; SM8475 runs SMCCC v1.0 without Gunyah hypervisor UUID discovery).
- `rpms/adaptation-marble-dsme-temperature-0.1-2.hadk2.aarch64.rpm` (SHA-256 `da0c83bc65f2d02f048bda36285eb5f70c6efa2a08bc93416117568e91e3551a`):
  - Bundles `marble-thermal.so` + `marble-iphb.so` (`EPOLLWAKEUP` + whole-seconds fix) + `/etc/dsme/modules.conf`; live-verified in `dsme-server` (`events: 20000019` on `CLOCK_REALTIME_ALARM` `timerfd`).
- `rollback/boot-marble-7.2.8-hadk2-v8.img`: previous verified Wave 22 v8 `boot_a` image.
- `rollback/boot-marble-7.2.8-v6-live.img`: untouched stock `Linux 7.2.8` v6 `boot_a` image.

## Verified Non-Blocking Findings (Documented Boundaries)
- **KGSL `CP: AHB bus error (0x10008e07 | 0x12144)`**: `0x8e07` (`RB_CCU_CNTL`) is userspace-writable and never accessed by either Stock Marble 5.10 KGSL or OOT KGSL; `gen7_0_0_protected_regs` and `UBWC 4.0 / HBB=16 / MAL=32` match Stock. Triggered during closed-source Adreno UM/SQE execution and handled as `non_fatal = true` with zero GPU hang or visual impact; Wave A6 (`dualboot 0.1-21`) suppresses repeated reports after logging once per boot at `info` level while preserving full `crit` reporting for any other AHB error.
- **`CXSD` / `AOSD` remaining blocker**: With `clk/pd/regulator_ignore_unused` removed, all camera, video, GPU, and display power domains cleanly `suspend`, and `APSS`, `Modem`, `SLPI`, and `SLPI_island` sleep cleanly. Remaining `CX` vote comes from `LPASS_HW_MACRO` / `LPASS_HW_DCODEC` (`sound tdm-vote` + LPASS audio codecs kept enabled for Audio 11 speaker/voicecall stability) and attached USB VBUS.
- **IR (`marble-ir` / `QUP SPI13`)**: Intentionally remains quarantined.
- **Runtime `ipa.ko` unload boundary**: On cold boot and after in-session modem SSR (`ipa_modem_crashed()`), Wave A4 + A7 automatically recover `remoteproc2`, `rmnet_ipa0 UP`, `rmnet_data*` IPv4/IPv6 RA data-plane, 5G NR registration, and VoLTE/VoNR IMS (`Registered=true, VoiceCapable=true, SmsCapable=true`) without reboot. Never run `rmmod ipa` at runtime on SM8475 as IPA HWP firmware cannot re-initialize without a SoC reboot.

## Verification & Flashing
```sh
../../../platforms/xiaomi/marble-sailfish/tools/check-packaging-hygiene.py rpms/
shasum -a 256 -c SHA256SUMS
fastboot flash boot_a boot/boot-marble-7.2.8-hadk2-v9.img
fastboot reboot
```

## Instant Rollback
```sh
# Roll back to v8 (Wave 22):
fastboot flash boot_a rollback/boot-marble-7.2.8-hadk2-v8.img && fastboot reboot
# Or roll back to stock 7.2.8 v6:
fastboot flash boot_a rollback/boot-marble-7.2.8-v6-live.img && fastboot reboot
```
