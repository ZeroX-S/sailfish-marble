# Wave 22 Closure Report — Offline `ext4 has_journal`, Kernel v8 (`pcie-qcom` + `ramoops`), `ath11k` Hardening & `0.1-16` Release

**Date:** 2026-12-23  
**Device:** Redmi Note 12 Turbo (`marble`, SM7475 / SM8475, WCN6855 hw2.1), Sailfish OS 5.3.0.26 LVM2  
**Live Kernel:** `7.2.8-marble-hadk2 #9-postmarketOS` (`boot_a` v8, SHA-256 `3c4f1e719a71edba2bb38744510e363f432fb0a82fedf069ea5526e071b05034`)  
**Live Adaptation RPM:** `adaptation-marble-hadk2-dualboot-0.1-16.aarch64.rpm` (SHA-256 `b19f2dc395cba027394bb6cace1a6fbbc3e6bf476d7a7cca8654c7cef4f3a18c`)  
**Sealed Release Bundle:** `work/marble-mainline/release-official-lvm2-hadk2-v8-20261223/`

---

## 1. Item 2 — Offline `ext4 has_journal` Migration (Completed & Verified)

1. Built a dedicated RAM rescue Stage-2 image (`stage2-rescue-ram.img`) from the production 19-module LVM2 initrd, replacing only `/init` so `sailfish` VG (`/dev/sda33`) is activated while **neither `sailfish-root` nor `sailfish-home` is mounted**, dropping directly into USB ECM SSH (`192.168.231.1:2222`).
2. Copied `/sbin/{e2fsck,tune2fs,dumpe2fs}` and their 7 shared libraries from a temporary read-only mount into `/run/fsck`, unmounted `/run/ro-root`, and verified zero `sailfish-*` mounts before modifying either volume.
3. Offline migration results (`e2fsck -f -y` → `tune2fs -O has_journal` → `e2fsck -f -y`):
   - `/dev/mapper/sailfish-root` (12 GiB): pre-check repaired unjournaled residue (`rc=1` → rerun `rc=0`), created 64 MiB journal (`Journal inode: 8`), post-check `rc=0`, `Filesystem state: clean`.
   - `/dev/mapper/sailfish-home` (212 GiB): pre-check `rc=0`, created 1 GiB journal (`Journal inode: 8`), post-check `rc=0`, `Filesystem state: clean`.
4. Live Sailfish OS boot verification:
   - `EXT4-fs (dm-0): mounted filesystem ... r/w with ordered data mode. Quota mode: none.`
   - `EXT4-fs (dm-1): mounted filesystem ... r/w with ordered data mode. Quota mode: journalled.` (`quota@home.service` succeeded cleanly.)

---

## 2. Item 1 — Kernel v8 (`pcie-qcom` + `ramoops`), `ath11k` Hardening & Honest `WoWLAN` vs `safe-cold` Verdict

### 2.1 Built & ABI-Verified Kernel / Module Changes
1. **`pcie-qcom.c` `s2idle` OPP Fix** (`patches/0001-pcie-qcom-preserve-s2idle-opp-when-link-active.patch`):
   - In `qcom_pcie_suspend_noirq()` and `qcom_pcie_resume_noirq()`, skip disabling `icc_cpu` and calling `dev_pm_opp_set_opp(dev, NULL)` during `PM_SUSPEND_TO_IDLE` when `!pcie->pci->suspended` (link remains active). Cold suspend (`pcie->pci->suspended == true`) still drops OPP and interconnect votes cleanly.
   - Incremental build (`#9-postmarketOS`) verified **0/16,082** `vmlinux` CRC drift and **0/20,847** `Module.symvers` drift.
2. **`ramoops@a7000000` DTB Fix**:
   - Patched `/reserved-memory/ramoops@a7000000` in `sm8475-xiaomi-marble-hadk2-v8.dtb` (`e1aadbdd...`) from `2M/2M/2M` (leaving 0 bytes for dmesg crash dumps) to `record-size=<0x100000>`, `console-size=<0x100000>`, `pmsg-size=<0x100000>` inside the 4 MiB region (`0xa7000000..0xa73fffff`), yielding 2×1 MiB dmesg panic slots + 1 MiB console + 1 MiB pmsg.
   - Passed `verify_kgsl_device_tree`, `verify_panel_0b_device_tree`, `verify_rtc_read_at_boot`, and exact 3-line canonical `dtc` diff check.
3. **`ath11k.ko` + `ath11k_pci.ko` Hardening** (`patches/0002-ath11k-s2idle-wow-reset-guard-and-d0-param.patch`):
   - Added `pm_stay_awake`/`pm_relax` + 15 s `pm_wakeup_dev_event` in `ath11k_core_reset()` and `-EBUSY` suspend guards (`ath11k_core_in_reset`) across `wow_op_suspend`, `core_suspend`, `core_suspend_late`, `pci_pm_suspend`, and `pci_pm_suspend_late`.
   - Fixed upstream `ath11k_core_restart()` leak where `ab->is_reset` and `reset_count` were never cleared when recovery completed with all radios `ATH11K_STATE_OFF` (after `cfg80211_shutdown_all_interfaces()`).
   - Reset `ab->actual_pm_policy = ab->pm_policy` on `PM_POST_SUSPEND`, `PM_POST_HIBERNATION`, `ath11k_wow_op_resume()`, and `ath11k_core_reset()`.
   - Added runtime-tunable `ath11k_pci.wow_keep_d0` parameter (`0644`, default `0`) to keep WCN6855 + Root Port in `D0` during `s2idle` WoW for A/B hardware testing.
   - Verified `vermagic=7.2.8-marble-hadk2 SMP preempt mod_unload modversions aarch64` and **0 mismatches** across `ath11k` (218 imports / 50 exports), `ath11k_pci` (103 imports), `ath11k_ahb` (99 imports), and `mhi` (117 imports).

### 2.2 Live RAM-Boot Evidence — Why `safe-cold` Remains the Default Policy
| Test Configuration (v8 RAM-boot `#9-postmarketOS`) | Cycles / Duration | `1c00000.pcie` OPP zero drops | `IRQ 225` (`PME/AER`) | PCIe AER errors | Wake latency (`machine_suspend`→`thaw`) | Outcome |
|---|---|---:|---:|---:|---|---|
| **Test A:** `WoWLAN` (`MHI M3`) + `pcie-qcom` fix (`wow_keep_d0=0`, `D3hot`) | 5 rapid cycles | 0 | **+5 (5/5)** | `PME: Spurious` ×2 | `271.8–328.3 ms` (avg `297.4 ms`) | `D3hot` still triggers 100% spurious `IRQ 225` |
| **Test B:** `WoWLAN` (`MHI M3`) + `pcie-qcom` fix + `wow_keep_d0=1` (`D0`) | 5 + 30 rapid cycles (+34 `s2idle`) | 0 | **+0** | 0/6 tables | **`234.3–294.2 ms` (avg `254.3 ms`)** | Passed rapid cycling (`6/6` gateway ping) |
| **Unattended Soak (Test B `wow_keep_d0=1`, `WoWLAN`)** | 16 min unattended (6 real cycles up to **5m 12s**) | 0 | **+2** at 5m 12s | `0000:00:00.0`: `RxErr+BadTLP`; `0000:01:00.0`: `RxErr` | — | **FAIL on 5m 12s idle sleep:** WCN6855 firmware (`WLAN.HSP.2.0.c2-00057`) crashed (`MHI_CB_EE_RDDM`) mid-sleep even with `D0`, `OPP` active, `ASPM=0`, `L1SS=0`, `CXSD=0`, `AOSD=0`. New `-EBUSY` reset guard **prevented hard reboot** (phone stayed alive!), and exposed the `ATH11K_STATE_OFF` `is_reset` clear bug (subsequently fixed). |
| **Final v8 RAM-boot + `0.1-16` (`safe-cold`, `wowlan=disabled`)** | **28 min unattended (14 real `s2idle` cycles)** | N/A (link powered down cleanly) | **0** | **0/6 tables** | `1835–1903 ms` (`ftrace`: `1256 ms` WCN6855 cold boot + `270 ms` FW ready + `~240 ms` rest) | **100% PASS** — zero AER, zero RDDM, zero reboots |

**Decision:** Honor the stability gate. Do **not** enable WCN6855 `WoWLAN` (`MHI M3`) by default in `0.1-16`; keep verified **`[s2idle] deep` + `wowlan=disabled` (`safe-cold`)** while shipping all verified improvements (`ext4 has_journal`, v8 `pcie-qcom` + `ramoops` `1M/1M/1M`, and hardened `ath11k`/`ath11k_pci` reset protection).

---

## 3. Permanent `boot_a` v8 Flash, Cold-Boot Audit & Release Sealing

- Flashed `boot-marble-7.2.8-hadk2-v8.img` to `boot_a` (Slot A only; `boot_b` untouched) via OEM fastboot.
- Permanent UFS cold boot (`67cf865f-7d3d-4117-af0f-320528c4b9fc`):
  - `boot_a` byte-exact SHA-256 readback: `3c4f1e719a71edba2bb38744510e363f432fb0a82fedf069ea5526e071b05034` (**exact match**).
  - GPT A/B flags (`/dev/sde14`): `boot_a` `attrs=0x007f000000000000` (`priority=3, active=1, tries=7, successful=1`); `boot_b` untouched (`priority=2, active=0, tries=7, successful=0`).
  - `uname`: `7.2.8-marble-hadk2 #9-postmarketOS`.
  - `ramoops@a7000000`: live DT verified `record-size=0x100000`, `console-size=0x100000`, `pmsg-size=0x100000`.
  - `ext4`: `dm-0` (`ordered data mode`), `dm-1` (`ordered data mode. Quota mode: journalled.`).
  - Health: `SYS_FAILED=0`, `USER_FAILED=0`, `lipstick=active`, `Card 0`, 3 camera sensors + `dw9768=suspended`, `modem=active`, `saildroid-binder=active`, `rootfs_hygiene|errors=0`, `rpm -V adaptation-marble-hadk2-dualboot` clean.
  - Post-flash `s2idle`: 2/2 real `autosleep=freeze` cycles passed (`wifi_ok=True`, `IRQ 225=0`, all 6 AER tables `ZERO`, 0 errors), and `marble-reboot-audit` wakelock released (`FINAL_WAKELOCK=` empty).
- Sealed release bundle `release-official-lvm2-hadk2-v8-20261223/`:
  - `shasum -a 256 -c SHA256SUMS`: **17/17 OK**.
  - `check-packaging-hygiene.py rpms/`: **`passed=8|errors=0`**.
  - Cleaned `/tmp/marble-rescue` and all phone `/tmp/w22_*` temporary scripts; all 3 Lima VMs confirmed `Stopped`.
