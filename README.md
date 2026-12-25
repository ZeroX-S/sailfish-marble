# Sailfish OS for Xiaomi Redmi Note 12 Turbo (`marble`)

[![Release](https://img.shields.io/badge/release-v9--hadk2--20261223-blue)](https://github.com/ZeroX-S/sailfish-marble/releases/tag/v9-hadk2-20261223)
[![Sailfish OS](https://img.shields.io/badge/Sailfish%20OS-5.3.0.26%20(LVM2)-teal)]()
[![Kernel](https://img.shields.io/badge/Kernel-7.2.8--marble--hadk2-green)]()

小米 Redmi Note 12 Turbo（代号 `marble`，SoC Qualcomm SM7475 / SM8475，WCN6855 hw2.1，12 GiB RAM）的 **Sailfish OS 5.3.0.26** 完整硬件适配与维护仓库。

本仓库同时收录：
- **当前正式主线（`hadk2/`）**：基于 **Linux `7.2.8-marble-hadk2` + Sailfish OS 5.3.0.26 LVM2** 的完整适配源码、内核与驱动补丁、RPM spec、运行时配置叠加层、刷机/双阶段 U-Boot RAM-boot 工具与根文件系统卫生门禁（当前正式基线：**`v9-hadk2-20261223`**）。
- **早期 GKI 5.10 适配历史（根目录 `boot/`、`device/`、`systemd/`、`patches/`、`tests/`、`tools/`）**：保留 2026-12-04 至 2026-12-07 第一阶段 Halium/GKI 移植的完整提交历史与工具链参考。

> 二进制刷机镜像（`boot-marble-7.2.8-hadk2-v9.img`）与 9 个已校验的 `aarch64` RPM 安装包归档在 GitHub Releases：
> 👉 **[Releases · `v9-hadk2-20261223`](https://github.com/ZeroX-S/sailfish-marble/releases/tag/v9-hadk2-20261223)**

---

## 当前正式基线状态（`v9-hadk2-20261223`）

| 子系统 | 状态 | 说明 |
| --- | --- | --- |
| **内核与启动链** | ✅ 已实机验证 | `7.2.8-marble-hadk2 #2`（Slot A `boot_a`，`ext4 has_journal` LVM2，`oops=panic audit=0`，`ramoops 1M/1M/1M`，移除 `clk/pd/regulator_ignore_unused`） |
| **显示 / 触控 / 封面** | ✅ 已实机验证 | HWC2 + Wayland 合成、`marblecoveralpha` 透明封面、双击唤醒（DT2W）、Wave 18b `evdevtouch/evdevkeyboard` 合成器隔离（彻底修复非沙盒 `generic` 应用双重触控卡死） |
| **蜂窝 5G / VoLTE / IMS** | ✅ 已实机验证 | 5G NR / LTE 注册、通话、VoLTE/VoNR IMS 与短信正常；Wave A4 + A7 `ipa.ko` 修复基带 SSR 时的 `gsi_trans_commit_wait` 死锁以及上游 `ipa_filter_reset_table()` SRAM 越界覆写（并增加 `IPA_IRQ_TX_SUSPEND` 3s 唤醒保护）；Wave A7 `qcom_glink_smem.ko`（仅 modem 节点 4s 唤醒保持，KABI 导出符号 100% 兼容）+ `smp2p-modem` wakeup 彻底根治 `s2idle` 期间 10µs 瞬时复睡导致的 `nr5g_rrc_misc.c:639` 崩溃；Wave A5 + A7 `modem-start` 实机验证 SSR 后无需重启即可自动恢复 5G NR、双栈 IPv6 RA 与 VoNR/VoLTE IMS |
| **音频与通话** | ✅ 已实机验证 | Audio 11 外放/听筒/免提/通话全通路正常（Wave 16b 媒体专用 TDM 时钟 + Wave 16d AW88261 语音 ULS + DTB DMIC `600000`） |
| **相机与视频硬解** | ✅ 已实机验证 | 多镜头/缩放/自动对焦正常；Wave A1 + A5 `qcom-iris.ko` v2 迁移至 `devm_qcom_scm_pas_context_alloc` + `qcom_mdt_pas_load`、修复空 IOVA 释放，并根治 `IRIS_CORE_ERROR` 状态覆盖与 `core->lock`/`disable_irq` AB-BA 死锁 |
| **Wi-Fi / 蓝牙 / NFC** | ✅ 已实机验证 | WCN6855 `ath11k` + Wave 22 `pcie-qcom` `s2idle` OPP/ICC 保护 + Wave A8 `cfg80211`/`ath11k`/`qrtr-mhi` 异步延迟冷恢复（`s2idle` 期间保持零崩冷断电，`dpm_resume_early` 从 1,256 ms 降至 5.64 ms，息屏唤醒提速至 ~0.3–0.4s，3 小时无人值守 125/125 次 `s2idle` 零故障）、BlueBinder 蓝牙、NFC |
| **指纹 / 传感器 / 振动** | ✅ 已实机验证 | Goodix TEE 指纹（`adaptation-marble-halium-fingerprint 0.1-56.10`，含 `sailfish-devicelock-fpd` 锁屏桥接依赖与 `%posttrans` 自愈，实测 `/fingerprint/sensor` `HasSensor=true`）、`sensorfwd`、高通 SPMI 线性马达 |
| **休眠与系统硬化** | ✅ 已实机验证 | `s2idle` 稳定唤醒；`adaptation-marble-dsme-temperature` 内置 `marble-iphb.so`（`EPOLLWAKEUP`）+ `marble-thermal.so`；2 GiB `lzo-rle` ZRAM；`dwc3-qcom` 主机模式 L2 校验；Rootfs 属主与 macOS 元数据卫生门禁全绿 |
| **已知边界（有意保留）** | ℹ️ 已记录 | 红外 `marble-ir` (`QUP SPI13`) 保持隔离；闭源 Adreno UM/SQE 偶发非致命 KGSL `AHB bus error (0x10008e07 / 0x12144)` 无功能影响且已由 Wave A6 改为每次开机 `info` 级别仅记一次；`LPASS_HW_MACRO`/`LPASS_HW_DCODEC` 保持投票以保障 Audio 11 通话稳定性；运行时严禁 `rmmod ipa`（SM8475 IPA HWP 固件无法在模块卸载后重载） |

---

## 目录结构

```text
.
├── hadk2/                          # 【当前主线】Sailfish OS 5.3.0.26 LVM2 + Linux 7.2.8-marble-hadk2
│   ├── platform/                   #   核心适配源码树（mainline/、halium/、audio/、bluetooth/、camera/、sensors/、tools/）
│   ├── patches/                    #   v9 正式内核与驱动补丁集（共 16 个 patch：PCIe/ath11k/cfg80211/qrtr-mhi/TDM/AW88261/Iris/DWC3/IPA SSR/GLINK wakeup/KGSL）
│   ├── rpm/
│   │   ├── specs/                  #   当前 8 个正式适配 RPM 的 .spec 文件（含 dualboot 0.1-23、dsme-temperature 0.1-2.hadk2 等）
│   │   └── sources/                #   关键组件源码与纯文本运行时配置叠加层（evdev-isolation、dsme-temperature、dualboot-overlay）
│   ├── build/                      #   Wave 19b / 22 / 23 补丁应用、镜像打包、双阶段 RAM-boot 与校验脚本
│   └── releases/
│       └── v9-hadk2-20261223/      #   正式发布说明（README-FLASH-AND-VERIFY.md）、SHA256SUMS 与镜像校验元数据
├── docs/
│   ├── ASSET-MAP.md                #   早期 GKI 资产映射
│   └── hadk2/                      #   HADK2 架构设计、evdev 隔离、rootfs 卫生、ath11k/pcie/journal 工程报告
├── boot/                           # 【早期 Phase-1】GKI 5.10 启动与 ramdisk 工具链
├── device/                         # 【早期 Phase-1】GKI 5.10 HAL 桥接与外设适配
├── systemd/                        # 【早期 Phase-1】GKI 5.10 systemd 单元
├── patches/                        # 【早期 Phase-1】ngfd / haptics 补丁
├── tests/                          # C 单元测试与 ABI 校验
└── tools/                          # 主机与设备辅助脚本
```

---

## 核心补丁清单（`hadk2/patches/`）

1. `0001-pcie-qcom-preserve-s2idle-opp-when-link-active.patch` & `wave23-0002-pcie-qcom-keep-opp-and-icc-in-s2idle.patch` — 修复 `s2idle` 期间 PCIe 链路活跃时降频/撤销带宽导致的 WCN6855 恢复异常
2. `0002-ath11k-s2idle-wow-reset-guard-and-d0-param.patch` & `ath11k-marble-s2idle.patch` — 修复 `ath11k` 在 `s2idle` 休眠唤醒下的 WoW 与复位竞争
3. `wave16b-marble-media-only-tdm-clock.patch` — 修复媒体/通话场景下 TDM 时钟与外放杂音
4. `wave16d-aw88261-speaker-voice-uls.patch` — 修复免提通话外放通路
5. `wave23-0001-qcom-iris-pas-context-and-null-iova-guard.patch` — 修复 `qcom-iris` 视频解码固件 PAS 生命周期与空 IOVA 释放导致的 TZ XPU External Abort
6. `wave23-0003-dwc3-qcom-host-only-l2-check.patch` — 仅在 USB Host 模式执行 HS-PHY L2 检查，消除外设模式休眠报错
7. `wave23-0004-ipa-ssr-bounded-gsi-wait-and-channel-recovery.patch` — 为 IPA/GSI 事务等待增加超时上限并在 `QCOM_SSR_AFTER_SHUTDOWN` 重建 AP 命令通道，彻底解决基带数据面崩溃导致的 `rproc_recovery_wq` 永久 D 态死锁与 `4080000.remoteproc` 休眠锁泄漏
8. `wave23-0005-qcom-iris-fix-error-state-and-irq-deadlock.patch` — 修复 `qcom-iris` 在 SMMU `SYS_ERROR` 后并发 `iris_open()` 覆写 `IRIS_CORE_ERROR` 状态，以及持 `core->lock` 调用阻塞 `disable_irq()` 导致的 AB-BA 死锁（防止任务长期卡在 D 态阻碍 `s2idle`）
9. `wave23-0006-kgsl-log-once-benign-marble-ahb-error.patch` — 将闭源 Adreno UM/SQE 触发的已知非致命 `0x10008e07 / 0x12144` AHB 错误降为每次开机 `dev_info_once` 打印一次（其余真实 AHB 错误仍保持 `dev_crit_ratelimited`），消除日志刷屏并配合 `journald` `SystemMaxUse=200M` 保留上一轮开机日志
10. `wave23-0007-ipa-fix-filter-table-reset-index-and-wakeup.patch` — 修复上游 `drivers/net/ipa/ipa_table.c:ipa_filter_reset_table()` 在基带 SSR 复位过滤表时误用原始 `endpoint_id`（`12`/`15`）而非过滤端点紧凑索引导致越界覆写相邻 IPv4/IPv6 过滤表位图槽位的问题（根治 SSR 后无需重启即可恢复 IPv6 RA 与 VoLTE/VoNR IMS），并在 `IPA_IRQ_TX_SUSPEND` 中调用 `pm_wakeup_event(ipa->dev, 3000)`
11. `wave23-0008-glink-smem-modem-wakeup-hold.patch` — 仅为 modem GLINK 通道（`4080000.remoteproc:glink-edge`，不影响 `adsp`/`slpi`/`cdsp` 休眠与 KABI 导出符号 CRC）启用 `device_init_wakeup` 并在 RX 中断持有 4000 ms 有界唤醒窗口，消除 `s2idle` 唤醒后 10µs 瞬时复睡导致的 5G NR 基带 `nr5g_rrc_misc.c:639` 看门狗断言
12. `wave23-0009-cfg80211-deferred-wiphy-resume.patch`、`wave23-0010-ath11k-deferred-s2idle-cold-resume.patch` & `wave23-0011-qrtr-mhi-deferred-cold-resume.patch` — Wave A8 异步延迟冷恢复：在保持 WCN6855 `s2idle` 彻底冷断电（零 AER/RDDM）的前提下，把 ~1.73s 固件冷启移至 `PM_POST_SUSPEND` 后 120 ms 的后台 workqueue（独立 `wakeup_source`、不阻塞 `rtnl_lock`，并在 `nl80211_pre_doit`/`NETDEV_PRE_UP`/`dumpit` 处安全协调并发请求，且连续快速休眠直接取消冷启），将 `dpm_resume_early` 从 1,256 ms 压至 **5.64 ms**，实机 3 小时 125/125 次 `s2idle` 零故障

---

## 刷机、升级与验收

请从 **[Release `v9-hadk2-20261223`](https://github.com/ZeroX-S/sailfish-marble/releases/tag/v9-hadk2-20261223)** 下载 `boot-marble-7.2.8-hadk2-v9.img`、对应 RPM 及 `SHA256SUMS`，并按 [README-FLASH-AND-VERIFY.md](hadk2/releases/v9-hadk2-20261223/README-FLASH-AND-VERIFY.md) 操作：

```sh
# 1. 校验发布包完整性与打包卫生（禁止 macOS AppleDouble / uid=501 属主污染）
python3 hadk2/platform/tools/check-packaging-hygiene.py rpms/
shasum -a 256 -c SHA256SUMS

# 2. 刷写 Slot A 内核启动镜像（切勿同时刷写 boot_b，保留安全回退槽位）
fastboot flash boot_a boot/boot-marble-7.2.8-hadk2-v9.img
fastboot reboot

# 3. 手机侧升级/校验适配 RPM 与根文件系统卫生
rpm -Uvh --replacepkgs adaptation-marble-hadk2-dualboot-0.1-23.aarch64.rpm \
                       adaptation-marble-dsme-temperature-0.1-2.hadk2.aarch64.rpm
/usr/libexec/marble-hadk2-dual/check-rootfs-hygiene
```

> **macOS 维护打包规范**：在 macOS 上构建或打包任何 RPM / tarball 时，务必设置 `COPYFILE_DISABLE=1`，规范属主为 `root:root`（`0:0`），且在发布前通过 `hadk2/platform/tools/check-packaging-hygiene.py` 门禁检查。
