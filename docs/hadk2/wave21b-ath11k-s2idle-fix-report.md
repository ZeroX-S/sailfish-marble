# Wave 21B · Black-Screen Hard-Reboot Root Cause & Persistent Fix Report

**Date**: 2026-12-23 CST  
**Device**: Redmi Note 12 Turbo (`marble`, SM7475/SM8475, WCN6855 hw2.1)  
**Software**: Sailfish OS 5.3.0.26 LVM2, permanent `boot_a` v7 (`7.2.8-marble-hadk2`), `adaptation-marble-hadk2-dualboot-0.1-15`

## 1. Proven Root Cause (Captured Live on Two Consecutive Hard Resets)

By enabling 2-second `journald` disk sync (`SyncIntervalSec=2s`, `SystemMaxUse=150M`) and running microsecond-level `tracefs` (`power:suspend_resume`, `power:device_pm_callback_*`, `mhi_host:*`, `interconnect:icc_set_bw`, `irq:irq_handler_entry`), we captured **two complete, byte-for-byte identical hard-reset chains**—one under controlled `s2idle` stress (`Boot 42`, `93605574`, `00:46:08 -> 00:46:13`) and one **100% unattended** idle boot (`Boot 43`, `f28051da`, `00:59:32 -> 00:59:37`, 12 minutes after boot):

1. **Trigger — Wave 15B `s2idle` + `WoWLAN: magic-packet` vs `pcie-qcom` OPP drop**:
   - Wave 15B (`updates/ath11k.ko` + `configure-fastwake`) armed `iw phy phy0 wowlan enable magic-packet` in `s2idle`, keeping WCN6855 (`0000:01:00.0`) powered in MHI M3 (`pcie->pci->suspended == false`).
   - Live `tracefs` proved that `1c00000.pcie` (`qcom,pcie-sm8450-pcie0`) uses `operating-points-v2` (`use_pm_opp == true`). On every `s2idle` entry (`PM_SUSPEND_TO_IDLE != PM_SUSPEND_MEM`), `qcom_pcie_suspend_noirq()` (`pcie-qcom.c:2241–2249`) called `dev_pm_opp_set_opp(dev, NULL)`, zeroing PCIe's `pcie-mem` / `cpu-pcie` votes and dropping PCIe's CX `required-opps` voltage corner while WCN6855 was placed into `D3hot` + MHI M3.
   - As a result, **100% of `s2idle` cycles** fired `IRQ 225` (`pcieport 0000:00:00.0: PME: Spurious native interrupt!`), and periodically (every ~5–20 cycles / ~12–35 minutes) both sides of the PCIe link suffered physical-layer corruption on resume:
     - `pcieport 0000:00:00.0: PCIe Bus Error: severity=Correctable, type=Physical Layer` (`status=00000041`: `RxErr` + `BadTLP`)
     - `ath11k_pci 0000:01:00.0: PCIe Bus Error: severity=Correctable, type=Physical Layer` (`status=00000001`: `RxErr`)
     - `ath11k_pci 0000:01:00.0: firmware crashed: MHI_CB_EE_RDDM`
     - `mhi mhi0: Did not enter M0 state, MHI state: M3, PM state: SYS ERROR Detect`
     - `ath11k_pci 0000:01:00.0: failed to resume mhi: -5` / `Uploading coredump`
     - `ieee80211 phy0: PM: dpm_run_callback(): wiphy_resume [cfg80211] returns -11` (`wlan0` torn down)
2. **Fatal Coup de Grâce — Re-entering `s2idle` 5 Seconds Later Mid-RDDM/Reset**:
   - Exactly **5 seconds** after `wiphy_resume returns -11` (`00:46:08 -> 00:46:13` and `00:59:32 -> 00:59:37`), `mce_rtc_wakeup` released its 5-second wakelock and `autosleep` immediately re-entered `s2idle` (`Freezing user space processes`) while WCN6855 was mid-`MHI_CB_EE_RDDM` coredump/reset.
   - Suspending/gating `1c00000.pcie` during active RDDM/reset triggered a fatal SoC `PS_HOLD` release -> PMIC `HARD_RESET` (verified in PMK8350 SDAM5 FIFO `0x7400`: `PON_SUCCESS -> PS_HOLD -> HARD_RESET`, zero PMIC/battery/thermal/power-key faults).

## 2. Implemented Persistent Fix (`adaptation-marble-hadk2-dualboot-0.1-15`)

- **RPM**: `adaptation-marble-hadk2-dualboot-0.1-15.aarch64.rpm` (`aarch64-linux`)  
  SHA-256: `8bd5d1e10f855006436080e2d422c54a47bf78758d8b4d720c7a0a8f4571bb07`
- **Changes**:
  1. Removed unstable Wave 15B `/lib/modules/7.2.8-marble-hadk2/updates/ath11k.ko` override and reverted `/usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-physical-radio/phone-core-wlan.sh` to load the verified stock in-tree `ath11k.ko` (`b8bd2fa268b1bb0a4474cf262e7f8795e2589c5c6566699e940bdd1bd7e725be`, `taint=[]`), which always performs clean `ATH11K_PM_DEFAULT` cold power-down on suspend.
  2. Updated `/usr/libexec/marble-hadk2-dual/configure-fastwake` to keep `[s2idle] deep` (preserving Goodix DT2W) and explicitly execute `iw phy "$phy" wowlan disable` (`marble_hadk2_fastwake=safe-cold|mem_sleep=s2idle|phy=phy0|wowlan=disabled`), exiting 0 gracefully even if Wi-Fi is off at boot.
  3. Packaged `/etc/systemd/journald.conf.d/90-marble-sync.conf` (`SyncIntervalSec=5s`, `SystemMaxUse=150M`) so crash tails are never lost to 5-minute sync windows or the 50M journal cap.

## 3. Live On-Device & Release Verification

| Gate | Result |
|---|---|
| Pre-reboot A/B isolation (`s2idle` + `wowlan disable`) | **20 / 20 cycles PASS**, `IRQ 225` delta `+0`, `0` AER/PME/RDDM/wiphy errors, `20 / 20` Wi-Fi reassoc (`1.39s–1.46s`). |
| Clean reboot into `0.1-15` (`boot 0a75e689`) | **PASS** — `taint=[]` stock `ath11k.ko`, `mem_sleep=[s2idle] deep`, `WoWLAN is disabled`, `SYS_FAILED=0`, `USER_FAILED=0`, `lipstick=active`, Card 0 / Wi-Fi / `saildroid-binder` / `ab-mark-successful` all `active`. |
| Post-reboot real `mce autosleep` `s2idle` verification | **PASS** — `up 18 min` (`boot=1114.41s`, `mono=447.57s`, >11 min cumulative `s2idle` across `S=8` real cycles including `5m43s` and `4m55s` continuous sleeps), same `boot_id`, **`IRQ 225 = 0`**, **`ZERO_ERRORS`** in `dmesg`, Wi-Fi reassoc `1.31s–1.39s`. |
| Rootfs & packaging hygiene | `rpm -V adaptation-marble-hadk2-dualboot` clean, `rootfs_hygiene|shared_dirs=8|rpm_owned_assets=4|errors=0`, `packaging_hygiene|passed=8|errors=0`. |
| Sealed v7 release bundle | Synced into `release-official-lvm2-hadk2-v7-20261221/`, `shasum -a 256 -c SHA256SUMS` **14 / 14 OK**, all Lima VMs `Stopped`, temporary wakelock `marble-reboot-audit` released. |

## 4. Secondary Observations & Optional Follow-Ups

- **Wake latency trade-off**: Cold `ath11k` suspend eliminates the hard-reset bug completely at the cost of ~1.7–2.1s kernel resume (WCN6855 firmware boot in `dpm_resume_early`) plus ~1.35s background Wi-Fi re-association. Restoring sub-second WoW wake safely in the future requires fixing `pcie-qcom.c` (`dev_pm_opp_set_opp(dev, NULL)` in `s2idle`) in a rebuilt `boot_a` kernel and adding an `ath11k` reset wakelock guard.
- **`ext4` journal on `sailfish-root` / `sailfish-home`**: Both volumes currently lack `has_journal`. Enabling `has_journal` offline via RAM rescue (`e2fsck -f && tune2fs -O has_journal && e2fsck -f`) is recommended in a future maintenance window for power-cut filesystem resilience.
- **`kgsl` `CP: AHB bus error (0x10008e07)`**: Confirmed non-fatal to the observed hard resets (Boot #30 survived 22.5h and Boot `0a75e689` has zero resets), though it remains a benign-so-far GPU driver anomaly worth tracking separately.
