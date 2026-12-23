# Marble v9 功能回归

## 基线和证据

原系统是国行 Redmi Note 12 Turbo 上的 Sailfish OS 5.3.0.22 v9，使用原样内核 `5.10.245-gki-g992742f9cdcc` 和 `droid-config-marble-1.0-9.marble1`。2026 年 12 月 10 日的 RAM 验收结束后，USB 回读确认手机回到 B 槽 v9，Lipstick 进程运行，引导配套哈希保持一致。[回退日志](../../../../../work/marble-halium/phone-run-5326-r4/restore-v9.log)

v9 源码提交 `80086bd6b2b9b33a2e7bda271b57d6e05ab92ffe` 的主要增量是 `/home` 绑定挂载与 UDisks2 容量识别。它继承 v8 的设备配置和前期实现。v9 发布清单将 Recovery ZIP 的实体机完整资格标为 `false`。因此，下表区分同机历史行为、发行包与来宾验收，以及仍缺少的实体行为证据。[v9 发布清单](</Users/zerox/WorkSpace/Sailfish OS/work/builds/release-v9/release-manifest.json>) · [v9 软件包](</Users/zerox/WorkSpace/Sailfish OS/work/builds/marble-rpms-v9/repo>) · [v8 验收记录](</Users/zerox/WorkSpace/Sailfish OS/work/reports/build-release-v8.md>)

5.3.0.26 Halium 的首轮实体 RAM 试启验证了独立 systemd 启动、Android 属性服务 API 32、USB 结果回传、服务退出、内核参数恢复和输入文件 SHA-256。后续 RAM 会话使用同一 v9 内核和包含官方应用的 723 包候选根。下面的实机结果按通过的测试范围记录。[首轮启动日志](../../../../../work/marble-halium/phone-run-5326-r4/device-halium.log) · [后续启动身份](../../../../../work/marble-halium/parity-v9/phone-dev-run2/usb-status.log)

## 2026-12-10 实机进展

| 范围 | 当前结果 |
| --- | --- |
| Android 图形接口 | Composer 2.4 返回 1080×2400，Allocator 4.0 的 Gralloc 缓冲区通过写入和读回，Adreno 725 的 EGL pbuffer 像素读回正确。`/dev/ashmem` 权限修复使 Sailfish 用户能够映射 HWC2 的共享消息队列。HWC2 桌面呈现仍待验收。[HWC2 与 EGL 证据](../../../../../work/marble-halium/parity-v9/phone-dev-run2/hwc-proof-with-stubs.log) · [共享内存证据](../../../../../work/marble-halium/parity-v9/phone-dev-run2/fmq-ashmem-test.log) |
| Sailfish 内屏与唤醒 | Lipstick 使用隔离的 v9 EGLFS/KMS 渲染器，完成 1080×2400 的实机 mode set、DRM page flip 和 60/120 Hz 设置。DSME 进入 USER 后，MCE 唤醒请求把面板亮度从 0 提升至 2661。Lipstick 截图确认显示原生锁屏。[KMS 日志](../../../../../work/marble-halium/parity-v9/phone-dev-run2/lipstick-native-result.log) · [DSME 和 MCE](../../../../../work/marble-halium/parity-v9/phone-dev-run2/display-power-state.log) · [内屏截图](../../../../../work/marble-halium/parity-v9/phone-dev-run2/before-input.png) |
| Goodix | 设备支持 10 个触点槽位，坐标范围为 1080×2400。测试工具已把手势写入该设备的 evdev 节点。抓图和 MCE 状态仍显示锁定，解锁、启动器和应用触控待验收。[手势和锁定状态](../../../../../work/marble-halium/parity-v9/phone-dev-run2/touch-unlock.log) |
| Wi‑Fi 与蓝牙 | WLAN 实机发现 14 个 BSS，包含 2.4 GHz 和 5 GHz，联网与 DHCP 待验收。蓝牙 HIDL/vhci 已向 BlueZ 提供可上电的 `hci0`，有界扫描发现 0 个外设，配对和音频待验收。[WLAN 扫描](../../../../../work/marble-halium/parity-v9/phone-dev-run/wlan-scan.log) · [BlueZ 结果](../../../../../work/marble-halium/parity-v9/phone-dev-run2/bluetooth-result.log) · [蓝牙扫描](../../../../../work/marble-halium/parity-v9/phone-dev-run2/bluetooth-scan.log) |
| 音频 | UKee 声卡注册成功。恢复 v9 的 AudioReach 设备权限后，普通用户通过扬声器 PAL 路径完成一秒静音 PCM 播放，退出码为 0。立体声麦克风测试崩溃，PulseAudio 枚举和可听播放待验收。[扬声器播放](../../../../../work/marble-halium/parity-v9/phone-dev-run2/audio-direct-and-pulse-debug.log) · [麦克风测试](../../../../../work/marble-halium/parity-v9/phone-dev-run2/audio-stereo-and-pulse.log) |
| 相机与传感器 | v9 相机适配已暂存到 RAM 并通过归档校验。前置检查时 SSC 服务仍为 inactive，Camera3 配置或出帧均无通过记录。构建器已移植相机守卫中对应 .26 的版本检查，其他校验仍执行。[前置日志](../../../../../work/marble-halium/parity-v9/phone-dev-run2/camera-configure-0.log) · [相机覆盖说明](../peripherals/README.md) |

该次 RAM 会话在传感器与音频后续检查期间失去 USB。重新接线后，USB SSH 确认手机已回到 B 槽 v9，使用新的 boot ID `6ac9ef0e-6be1-4a9e-aa9b-cb42789ba981`，原版 Lipstick、SSH 和厂商挂载均在线。恢复后的同口径探针记录了两个 oFono modem、传感器服务、蓝牙控制器、相机节点与指纹后端。[断连日志](../../../../../work/marble-halium/parity-v9/phone-dev-run2/connection-transition.log) · [v9 恢复核验](../../../../../work/marble-halium/parity-v9/phone-mainline-preflight/v9-restored.log) · [v9 被动基线](../../../../../work/marble-halium/parity-v9/phone-mainline-preflight/v9-parity-passive.log)

更新后的 R1 外设覆盖包把 WLAN、音频、蓝牙、传感器、电源、相机和媒体集中打包，基带、GNSS 和指纹桥作为隔离参考随包保留。ARM64 构建审计检查 122 个模块、7,383 项导入和 0 项 CRC 不匹配。另有一份适用于已启动 RAM 根的覆盖包，保留原始文件所有权，排除目录元数据和内核模块索引。[构建覆盖包](../../../../../work/marble-halium/peripherals-parity-5326-r1/overlay.tar.gz) · [模块审计](../../../../../work/marble-halium/peripherals-parity-5326-r1/module-audit.log) · [RAM 会话覆盖包](../../../../../work/marble-halium/parity-v9/peripherals-parity-5326-r1-live.tar.gz)

## 主线 7.2.8 的实机验收状态

上表来自沿用 v9 GKI 的 Halium RAM 会话。主线 RAM 实机使用新的启动 ID `146d4301-3c08-4858-ad45-0be476072d08`，已验证 ARM64 交接、USB ECM、归档 SHA-256、生产 `switch_root` 和 Sailfish 5.3.0.26 systemd PID 1。实机的 Android `/init` 已执行，但 `droid-hal-init.service` 在 API 32 和 Binder 查询前退出。通过原版 32 位自检的 QEMU 对照和旧 v9 的异构 AArch32 启动参数，为下一次开发镜像试验提供依据。[主线启动记录](../../mainline/PHONE-HALIUM-STAGE.md) · [物理启动与 Android 服务结果](../../../../../work/marble-halium/parity-v9/phone-mainline-halium-marked-r2/halium.log)

主线内核日志已记录 MSM DRM、DSI、Goodix Berlin 输入设备和触发 GPU 固件查找。已备齐用于下一次 RAM 会话的 Adreno、WLAN、音频固件及 ALSA UCM。每项功能仍使用下面的同机行为验收条件，先核对当前 boot ID 和驱动归属，再记录实际输入、输出与回退结果。[主线设备日志](../../../../../work/marble-halium/parity-v9/phone-mainline-halium-marked-r2/kernel.log) · [主线功能验收准备](../../mainline/PHONE-HALIUM-STAGE.md#真机功能验收准备)

### 2026-12-10 19:23 新版 RAM 实测

以下结果均来自同一台 Redmi 的 RAM 会话 `032350a7-48c6-45fa-a40a-ea2042a2f600`，主线 7.2.8、Sailfish 5.3.0.26、Android API 32。首轮主机采集在分区读取处遇到精简根缺少 `timeout`。在同一会话切换到 RAM 镜像自带的 BusyBox 后，三份启动分区哈希均与原 v9 匹配。[实机启动与 Binder](../../mainline/PHONE-HALIUM-STAGE.md) · [三分区哈希比对](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/v9-boot-fingerprints-compare.log)

| 范围 | 真机结果及尚缺的验收 |
| --- | --- |
| 启动、USB 与存储 | 原厂 Fastboot 两段 RAM 启动，经 ECM 传输并校验完整归档。原厂系统与厂商 ARM32 自检通过，API 32 与系统和厂商 Binder 查询成功，厂商管理器同 PID 连续 35 秒。主机用 ECM SSH 控制。USB 模式切换、锁定策略及 MTP 尚未通过。RAM 中写入 128 KiB 临时 ext4 文件，卸载并只读重挂后比对成功。持久存储留待独立验收。[Binder 稳定性](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/halium-vendor-stability.log) · [USB 与 RAM 存储](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/system-boundaries.log) |
| 内屏、桌面与触控 | 原版 Lipstick 在 1080×2400 DSI 使用 Adreno/Turnip 并完成实际 KMS 翻页。原版锁屏卡在 SIM 初始化。隔离试验单元使用临时无 SIM 处理和 MCE 解锁，原版 Settings 经 D-Bus 进入前台，合成 Goodix 触控进入 Display 页。校验后的官方 Calculator 在 RAM 中启动，合成输入得到 `1+2=3`。两段被动采样均未捕获实体手指事件。正常 Sailjail、更多原版应用和完整锁屏生命周期仍待验证。[Display 截图](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/graphics-functional-evidence/settings-display.png) · [Calculator 截图](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/graphics-functional-evidence-r2/calculator-result.png) · [物理触控记录](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/physical-goodix-window.log) |
| WLAN 与蓝牙 | WCN6855 在临时本地管理地址下实扫 17 个网络，覆盖 2.4 和 5 GHz，关联及 DHCP 待测。蓝牙 WCN6855 UART 固件初始化完成。内核报告缺公共地址，BlueZ 可配对适配器及实际配对待测。[WLAN 扫描](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-wlan-audio/wlan-regdb-mac-and-scan.log) · [蓝牙门槛](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/peripherals-native-bluetooth-diagnostic.log) |
| 基带、SIM 与 GNSS | MPSS 启动。宿主 QRTR 对 DMS、UIM、NAS、LOC 的实际事务均成功。UIM 报告两个卡槽均未检测到 SIM，NAS 未注册。RMTFS 种子从设备只读复制到 RAM，测试后关闭 MPSS 并清理副本。语音、短信、移动数据和有效定位均待实测。[实机 QMI](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-modem/physical-qrtr-qmi-tqftp.log) |
| 扬声器与麦克风 | 原生 ALSA 扬声器播放两段不同频率的测试音，底部麦克风按时序记录两个频率峰值，静音对照及混音器恢复均通过。耳机、听筒、桌面音量策略和通话音频待测。[声音闭环](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-wlan-audio/audio-loop-tone-summary.log) |
| 相机与视频 | Iris 从硬件解码节点输出 8 个正确的 H.264 帧，输出格式 NV12；编码器已枚举。相机的两个 CCI 均被禁用，缺传感器端点和厂商请求管理器节点，尚无取景、拍照或录制通过。[硬解日志](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-iris/v4l2-decode-retry.log) · [相机盘点](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/development-ssh-probe.log) |
| 传感器、指纹、NFC、手电筒、红外与振动 | SLPI、FastRPC 与 SSC 真实可达，当前传感器仍无样本。指纹、NFC 和红外未发现可用节点，闪光灯控制器在 DT 中禁用。PM8350B 通过 120 ms 力反馈命令的上传、播放与清理，实际触感未验证。[传感器](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/peripherals-native-sensors-board-registry.log) · [NFC、闪光灯及红外](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/peripherals-native-nfc-torch-ir.log) · [振动命令](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/peripherals-native-haptics.log) |
| 电池、充电及电源 | 主线电量驱动实读电池 99%、充电中、USB online=1。MCE 接受同一启动的熄屏和亮屏请求。实际电源键、双击唤醒、60/120 Hz 切换、拔插和系统挂起仍待验证。设备树当前禁用了 RTC 报警节点，深度挂起缺少该自动唤醒前置条件。[电池与 USB 电源](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-modem/module-retry.log) · [MCE 显示状态](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/graphics-functional-r2.log) |

这轮后段 USB ECM 仍响应 ICMP，SSH 和 HTTP 则大部分时间无法返回数据。用户看到屏幕反复刷 crash dump，长按电源键后确认原 v9 桌面已起来。本轮未取得受控停止的终态见证。故障前的 Android 日志确实记录 `/data` 变成只读和 `tombstoned` 退出。精简根的新候选为 `/data` 增加独立可写的 tmpfs，并持续更新有大小上限的后期诊断快照。[后段 USB 状态](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/usb-watch-after-timeout.log) · [故障前 Android 日志](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/android-kmsg.log)

### 2026-12-10 21:03 RAM 10 真机复测

同一台 Redmi 使用 `7b02612010000010` 从原厂 Fastboot 两段 RAM 启动，boot ID 为 `23c442ff-3468-4efd-aaa7-3ef3f56e6725`。Sailfish 5.3.0.26、Linux 7.2.8、Android API 32、两个 Binder 查询、原厂 ARM32 自检和可写 RAM `/data` 均通过。原厂 ODM 只读，设备与厂商 SKU 为 `marble` 和 `ukee`，实体内核确认 `ramoops` 后端与 `pmsg0` 在用。测试前后只读核对的 B 槽三份哈希均匹配。到试启后第 22 分钟，HTTP 和 SSH 仍可用，后期采样的 crash_dump 进程数为零。[启动日志](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10-launch.log) · [实体内核与挂载](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/physical-runtime-branches.log) · [回退前 B 槽复核](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/v9-before-return-compare.log)

| 范围 | 本轮实体结果 |
| --- | --- |
| 内屏和实体触控 | 修正 RAM 根目录权限后，原版 Lipstick 在 1080×2400 DSI 上通过 Adreno/Turnip 与 KMS 翻页。用户确认屏幕操作后，无注入采样记录到 Goodix IRQ 增量 544，1,473 个 evdev 事件、两个完整触点、零丢事件。实体前台应用动作仍需独立验收。[触控](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/graphics-goodix-passive-late.log) |
| 原版应用与 Android 图形接口 | 真实 PAM `seat0`、用户 D-Bus 和 Calculator 的 Sailjail 权限查询通过，Firejail 在 RAM 根的 `nosuid` 策略下未能正常启动。原厂 Android 两个 HIDL allocator 接口在真机保持同一 PID；默认设备布局下，原 v9 客户端分配仍返回状态 5，主线标准 system DMA heap 的 CPU 同步读写通过。[Sailjail](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/graphics-r10-stock-sailjail-cli.log) · [实体分配器](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/physical-gralloc-client.log) |
| WLAN 与音频 | 真机扫描到 16 个 BSS，当前未配置获授权的测试 AP，关联及 DHCP 待测。隔离的原厂 PulseAudio 通过原生 ALSA 播放两段测试音，实体麦克风按序检出两频，均超过静音及邻频对照约 12.8 倍。正常座席用户的声卡权限仍未通过。[扫描](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/native-wlan-audio-10/wlan-activation-scan.log) · [音频闭环](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/native-wlan-audio-10/pulse-loop-tone-summary.log) |
| 传感器与蓝牙 | 初次 FastRPC 链路出现 SLPI 固件异常。单独重启 SLPI 后，隔离的可写 RAM 注册目录获得加速度、陀螺仪、磁力、罗盘、光照和距离六类真实样本；旋转、遮挡与普通用户界面联动仍待验证。只读检查物理 `persist` 和实时 Android 属性未找到可信蓝牙地址，配对未开始。[SLPI 样本](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/peripherals-10-slpi-isolated-restart.log) · [蓝牙来源](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/peripherals-10-bt-persist.log) |
| 视频与相机 | Iris 将八帧 NV12 合成图样编码为 H.264，再经同机硬件解码，八帧亮度格与输入吻合。真实相机仍缺有效 CAMSS、启用的 CCI 和传感器端点，取景与拍照待测。[硬件编解码往返](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/native-iris-10/encode-decode-roundtrip-r2.log) |
| 基带与 GNSS | DMS、UIM、NAS、LOC 的真实 QMI 事务通过。两个槽均报告无卡，NAS 未注册，LOC 拒绝开始定位，未出现有效坐标。结束后 MPSS 已再次离线，RMTFS 的 RAM 种子已清理。[QMI 与 GNSS](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/native-modem/physical-gnss.log) |
| USB 和电源 | 从实体 UDC 临时解绑并重新绑定，Mac 观察到 USB 消失后恢复，同一 RAM boot ID 的 ECM、HTTP、SSH 均重新可用。电池和充电数据可读，DPMS 亮灭变化已记录；采样没有记录到实体电源键事件。MTP、实体按键动作和系统挂起仍待实测。[USB 重枚举](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/usb-cycle-physical.log) · [电源键采样](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/physical-power-key.log) |

原厂 ODM 归档在打包时把 top-level 模式变为 `0700`，实体普通用户启动出现 EACCES。本轮只在 RAM 中恢复 `0755`，并在启动解包后增加相同的权限归一化。已校验的后续 RAM 包 `7b02612010000011` 包含这项修正，本次未发送。 [后续包校验](../../../../../work/marble-mainline/phone-halium-5326-dev/rootmode-candidate/transport-validation.log)

主机在请求受控停止前再次核对 B 槽三份引导哈希。RAM 端停止 Halium 并复核 System、Vendor 和 ODM 哈希后发出回退完成标记。此标记覆盖 RAM 会话结束，已安装 v9 的桌面状态依赖重启后的独立观察。 [RAM 停止与回退](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/ram-return.log)

用户随后确认屏幕已进入原 Sailfish v9 桌面。Mac 内核在 21:26:43 记录到原 USB 链路断开，紧接着地址分配和端口复位失败。用户保持手机开机、重插数据线并选择开发者模式后，22:04:01 同一端口以 480 Mbps 枚举到 Redmi，随后匹配到原 v9 的 SSH 主机密钥。已知客户端密钥未获 v9 接受，本轮无法从原系统读取 `ramoops`。 [端口故障记录](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/mac-usb-port-return-audit.log) · [v9 桌面与重插核验](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/v9-replug-verification.log)

### 2026-12-10 22:12 RAM 13 真机复测

同一台 Redmi 经原厂 Fastboot 和 U-Boot 两段 RAM 启动 `7b02612010000013`，boot ID 为 `b35eb783-3dfa-4206-a964-09299f3050b9`。Sailfish 5.3.0.26 在 7.2.8 成为 PID 1，原厂 ARM32 BoringSSL 自检、API 32、系统和厂商 Binder 查询通过。三个 Adreno 固件通过切根后的校验，普通用户可在修正根目录权限后启动程序。Android `/data` 为可写 tmpfs，Vendor 与 ODM 为只读。完整 Android Framework 尚未置位 `sys.boot_completed`。三份 B 槽引导哈希继续匹配。 [启动、Android 和挂载](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/development-ssh-probe.log) · [固件及 B 槽哈希](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/v9-boot-fingerprints-compare.log)

| 范围 | 真机结果 |
| --- | --- |
| 桌面、应用与触控 | 原版 PAM 座席、用户 D-Bus、Adreno/Turnip 和 1080×2400 Lipstick 内屏出帧已验证。原版 Calculator 直接启动并提交 Wayland 缓冲区。修复相对配置文件查找后，受限 Sailjail 仍以状态 1 退出。实体 Goodix 事件已在 RAM 10 被动捕获，实体手指完成锁屏到应用的完整流程仍待实测。 [Calculator 截图](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/graphics-r13-cwd-fix-evidence/direct.png) · [Sailjail](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/graphics-r13-calculator-scoped-root-cwd.log) |
| 传感器 | 普通用户的原版 Qt 应用从 SensorFW 默认后端收到 8 类真实回调。加速度、陀螺仪、磁力、罗盘、原始光照、环境光、距离和方向均有样本。自动旋转与遮挡联动仍待实测。 [应用回调](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/peripherals-13-sensor-app.log) |
| WLAN 与音频 | 实扫 16 个 BSS，待测试 AP 验收关联及 DHCP。普通用户的原版 PulseAudio 注册 HiFi，并向硬件 PCM 送达两段测试音。运行中重载声卡时，两段测试音均经实体扬声器和麦克风录回。独立正常启动对照中，`tsched=yes` 和 `tsched=no` 均未通过声学回环，正常启动的音频路径仍需定位。 [WLAN](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/wlan-activation-scan.log) · [音频重载与正常启动](../../mainline/NATIVE-WLAN-AUDIO.md#ram-13-真机普通座席) |
| SIM、移动网络和 GNSS | MPSS 启动且 DMS、UIM、NAS、LOC 可执行真实 QMI 事务。两个卡槽均报告无卡，NAS 未注册。LOC 事务返回 `GeneralError`，定位样本为 0。测试后关闭 MPSS 并清理 RMTFS 的 RAM 副本。 [实机 QMI 与定位](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-modem/physical-gnss.log) |
| 摄像头、蓝牙和其他外设 | RAM 10 的 Iris H.264 编解码往返通过。相机仍缺 CAMSS 和传感器端点，蓝牙缺可信公共地址，指纹、NFC、闪光灯及红外依赖仍缺。振动器已接受短力反馈命令，实际触感和通知策略待验收。 [逐项证据](#2026-12-10-2103-ram-10-真机复测) · [相机探针](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/development-ssh-probe.log) |
| USB、充电和电源 | 原版 MTP 用户服务在 FunctionFS 建立 4 个端点。临时切换到 MTP 后，Mac 上传、下载并删除同一份 RAM 文件，SHA-256 一致。清理脚本最后的状态输出因参数错误退出。独立回读确认原 ECM 及同一 boot ID 的 SSH 恢复，临时 gadget 和测试文件均已清理。Sailfish 设置中的正常模式切换和锁定策略仍待验收。用户确认短按两次后，PMIC 电源键中断从 4 增到 8，未在同一采样窗口确认屏幕亮灭。设备树禁用 RTC，挂起成功计数为 0。 [MTP 往返](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/usb-mtp-cable-host-retry.log) · [清理及按键 IRQ](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/usb-mtp-cable-cleanup.log) · [电源盘点](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/r13-power-usb-hardware-readiness.log) |

受控停止复核了三份只读 Android 镜像哈希和三份 B 槽引导哈希。退出时，Mac 再次记录原端口的 USB 传输错误、地址分配失败和端口复位失败。用户确认手机已回到 v9 并重插 USB，随后 Mac 重新枚举 Redmi 并核对了原 v9 SSH 主机密钥。现有客户端密钥未获 v9 接受，重启后的 `ramoops` 仍未读回。 [RAM 停止](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/ram-return.log) · [B 槽哈希](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/v9-before-return-compare.log) · [Mac 端口日志](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/mac-usb-early-return.log) · [重插核验](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/v9-replug-verification.log)

### 2026-12-10 22:46 RAM 14 真机复测

原厂 Fastboot 读取 `product=marble`、`current-slot=b`，经同一 U-Boot 真机启动 `7b02612010000014`。新 boot ID 为 `8b92d104-58f4-40d3-808c-eb651c1c6e07`。Linux 7.2.8、Sailfish 5.3.0.26、原厂 ARM32 自检、API 32 和两类 Binder 查询再次通过。B 槽三份启动分区读回与 RAM 13 回退前一致。 [试启及引导哈希](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14-launch.log) · [Android 实机探针](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/development-ssh-probe.log)

| 范围 | 实机结果 |
| --- | --- |
| 音频 | 激活真实 PAM `seat0` 后，原版 PulseAudio 首次启动使用默认 `tsched=yes`。硬件播放和录音指针都推进，实体麦克风按序检出 1103 Hz 和 1571 Hz，两段分别达到对照的 12.86 倍和 12.75 倍。测试后恢复本轮音频单元和混音器设置。 [频谱及恢复](../../mainline/NATIVE-WLAN-AUDIO.md#独立复测声卡枚举顺序) |
| Sailjail | 改用原厂 `/run/display/wayland-0` 后，受限 Calculator 通过 Wayland 连接阶段。原厂 libhybris EGL 仍要求合成器提供 `android_wlegl`，受限应用退出 134。相同内屏上的直接启动通过 Mesa 客户端提交了原版 Calculator 缓冲。 [受限 EGL 日志](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/graphics-r14-calculator-qt-env.log) · [直接启动截图](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/graphics-r14-app-evidence/direct.png) |
| Android 图形缓冲 | 原厂 HIDL allocator 在默认设备布局返回状态 5。临时重启 Android 容器，把内核的非安全 system DMA heap 暴露为厂商名称后，64×64 RGBA 缓冲成功分配并从 CPU 回读 `114477ff`。试验后恢复并重启了原容器配置。Composer、KGSL 和安全缓冲仍需独立验收。 [默认布局](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/r14-gralloc-dma-alias.log) · [别名事务及配置恢复](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/r14-gralloc-restarted-heap.log) |
| 实体电源键 | 空闲 Lipstick 先由 MCE 自动熄屏。用户短按两次，各有真实按下和松开事件，PMIC 中断增加 4 次。第一次短按使 DPMS 从 Off 到 On，第二次从 On 到 Off。挂起与双击唤醒仍待独立验证。 [按键与 DPMS 时序](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/r14-physical-power-key.log) · [交叉验证和清理](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/r14-power-verified.log) · [双向探针源码](../../mainline/probe-phone-physical-power.c) |

受控退出核对了 System、Vendor、ODM 归档及 B 槽三份引导哈希。临时延长 USB 断开间隔后，Mac 的同一 Hub 端口仍报地址分配失败。用户确认 v9 已恢复并重插后，Mac 重新枚举 Redmi、匹配到原 v9 SSH 主机密钥。v9 未接受现有登录密钥，`ramoops` 未读取。 [RAM 回退](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/ram-return.log) · [B 槽收尾检查](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/v9-before-return-compare.log) · [USB 故障时序](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/r14-mac-usb-return.log) · [v9 重插核验](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/v9-replug-verification.log)

### 2026-12-10 23:15 RAM 15 真机复测

原厂 Fastboot 与同一 U-Boot 启动 `7b02612010000015`，boot ID 为 `5caba92f-b177-4cb2-bce7-7283d11dc9a5`。Sailfish 5.3.0.26、Linux 7.2.8、ARM32 自检、Android API 32 和 Binder 查询通过。三份 B 槽引导哈希与 R14 的回退基线一致。 [启动记录](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T231524-15-launch.log)

| 范围 | 实机结果 |
| --- | --- |
| Sailjail 与应用交互 | 在原版权限和 seccomp 策略下，原版 Calculator 使用私有 Mesa EGL 层提交 1080×2400 画面。相同前台 PID 收到四次合成 Goodix 触摸，内屏显示 `1 + 2 = 3`。临时图库覆盖和图形单元已清理。 [原版沙箱和输入验收](../../mainline/phone-graphics-touch.md#stock-sailjail-application-launch) · [真机结果截图](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T231524-15/r15-native-scope-touch-evidence/calculator-result.png) |
| 音频 | R14 原厂首次启动和 R15 同参数检测器重载分别在两个新启动完成，两组以默认 `tsched=yes` 取得实体扬声器到内置麦克风的双音回环。两组的 PCM 参数相同，测试都恢复原有音频状态。 [实机 A/B](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T231524-15/r14-r15-native-audio-ab.json) |

受控退出核对了三份只读 Android 镜像和 B 槽三份引导哈希。本轮调整了实际接线，Mac 枚举仍显示设备处于 `02110000` 的同一 USB2 Hub 路径。重启时该端口再次报地址分配错误。用户确认已回到 v9，重插后 Mac 重新识别 Redmi 并匹配 v9 SSH 主机密钥。v9 未接受现有登录密钥，`ramoops` 未读取。 [USB 拓扑](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T231524-15/mac-direct-usb-tree.log) · [端口日志](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T231524-15/r15-mac-usb-return.log) · [回退哈希](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T231524-15/v9-before-return-compare.log) · [v9 核验](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T231524-15/v9-replug-verification.log)

### 2026-12-11 00:33 RAM 17 真机复测

真机通过原厂 Fastboot 启动 RAM 17，确认 Linux 7.2.8、Sailfish 5.3.0.26、原厂 32 位自检、API 32 和系统及厂商 Binder 查询。临时相机设备树实测 PM8008J 和后置超广角，CCI0 从 IMX355 的 `0x0016` 寄存器读回 `0x0355`，随后镜头进入挂起。该临时覆盖已移除。 [真机启动](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T003335-17-launch.log) · [真机 I²C 轨迹](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T003335-17/imx355-id-trial.log)

后续采集图试启触发 CAMCC 重复注册故障，取景和出帧未完成。停机核验了 Android 镜像和 B 槽三份引导分区。常规重启因设备探测等待卡住，紧急重启后重新枚举 Redmi 并匹配原 v9 的 SSH 主机密钥。 [故障与处理](../../mainline/NATIVE-CAMERA.md#ram-17-真机读回和-camcc-重复注册) · [v9 恢复](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T003335-17/v9-recovery-verification.log)

### 2026-12-11 00:51 RAM 17 相机复测

新 RAM 会话在真实原生媒体图中绑定后置超广角 IMX355。首次采集遇到 CCI0 写超时。回移 CCI 恢复重置与 CAMSS 失败清理，确认控制器挂起后再启动采集，从 `/dev/video0` 两次各取四帧 `3280×2464` RAW10。两次均移除相机设备树、卸载 CAMCC 并清理原始帧。相机应用和其他镜头的 v9 对照仍待实测。正常停机后的 B 槽哈希匹配原 v9，Mac 重连匹配原 v9 SSH 主机密钥。 [真机出帧与重开](../../mainline/NATIVE-CAMERA.md#真机-raw10-出帧和重开) · [B 槽校验](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T005152-17-camera/v9-before-return-compare.log) · [v9 恢复](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T005152-17-camera/v9-recovery-verification.log)

### 2026-12-11 02:12 RAM 17 相机应用

真机从 RAM 启动 Linux 7.2.8 和 Sailfish 5.3.0.26，原厂 ARM32 自检、Android API 32、系统和厂商 Binder 查询再次通过。实体 IMX355 后置超广角经 CAMSS 向 Sailjail 内的原版 Jolla Camera 交付帧。内屏预览和 Goodix 注入快门保存的 `1920×1440` JPEG 均检出传感器生成的同序八色条。普通场景曝光、其余镜头及带音频录像仍待验收。 [RAM 启动](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app-launch.log) · [真机相机验收](../../mainline/NATIVE-CAMERA.md#真机取景与-jpeg)

退场检查确认相机设备树、CAMCC 模块和临时套接字均已清理，内核仍记录了电源域警告。主机发出停机指令前后 USB SSH 已断开，时间与归档内配置的 1500 秒开发看门狗相符。v9 无可读 ramoops，触发来源未直接观测。重连后通过原 v9 的 SSH 身份确认 B 槽 Sailfish 5.3.0.22 及 Lipstick 运行，三份启动分区的 SHA‑256 与基线一致。 [相机退场](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/camera-teardown-postflight.log) · [看门狗配置](../../mainline/phone-halium-development-init.sh) · [原 v9 启动与哈希回读](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/v9-post-camera-verified.log) · [哈希比较](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/v9-post-camera-compare.log)

### 2026-12-11 03:04 RAM 18 真机复测

原厂 Fastboot 核对 `marble` 和 B 槽后，两段式 RAM 启动进入 Linux 7.2.8 与 Sailfish 5.3.0.26。原厂 32 位自检、Android API 32、系统和厂商 Binder 查询通过，B 槽引导哈希与原 v9 一致。R18 使用相同内核配置增量重编，主机核对了 FIT、模块包和同一份 Sailfish 归档。QEMU 实际启动了此内核和归档，模拟看门狗触发后核对了三份 Android 镜像并观测重启。 [真机启动及 B 槽哈希](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18-launch.log) · [主机镜像核验](../../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/gdsc-removal/ram18-host-validation.log) · [QEMU 启动与受控回退](../../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/gdsc-removal/qemu-r18-validation.log)

原版 Jolla Camera 先遇到仍绑定旧运行编号的座席脚本。改用已校验的当前运行编号后，全屏取景与 Goodix 注入快门再次完成八色条和 1920×1440 JPEG 验收。卸载后，TITAN_TOP、CAMCC、相机设备树和套接字均已移除，MMCX 和 MXC 的 TITAN_TOP 警告均为零。普通退场仍触发了一次 IMX355 MCLK 警告。 [八色条复验](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18/camera-bars-normal-teardown-retry/pixel-verification.log) · [相机卸载实机日志](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18/camera-bars-normal-teardown-retry/provider.log) · [退场状态](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18/r18-camera-teardown-state.log)

同一 R18 启动用临时设备树把 IMX355 接到 TITAN_TOP 电源域。两轮八色条取景、快门、JPEG 和退场均通过，MCLK 与 TITAN_TOP 警告均为零。正式设备树已编译，镜头维持默认禁用，仅在负对照移除电源域属性时触发 binding 拒绝。普通照明下的场景成像、其他镜头及带音频录像继续单列。 [两轮无警告验收](../../mainline/NATIVE-CAMERA.md#ram-18-电源域退场对照)

R18 受控退出时校验了三份 Android 镜像和原 v9 的 B 槽引导哈希。Mac 的 Hub 在重启时再次无法分配 USB 地址，重插后确认原版 Sailfish 5.3.0.22、v9 包、B 槽及 Lipstick 正常运行。三个引导分区在已安装的 v9 中再次读回并匹配。 [R18 停机日志](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18/ram-return.log) · [Mac USB 日志](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18/r18-mac-usb-return.log) · [v9 运行与哈希](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18/v9-post-camera-verified.log)

### 2026-12-11 03:25 RAM 19 真机复测

两段式 RAM 启动再次验证了 Linux 7.2.8、Sailfish 5.3.0.26、原厂 ARM32 自检、Android API 32 及两类 Binder 查询。采用正式设备树的 IMX355 在关闭色条后，两次由原版 Camera 保存 1920×1440 JPEG，且两轮退场均无 MCLK 和 TITAN_TOP 警告。实际场景仍偏暗，曝光质量仍待验收。受控退出后重新登录原 v9，确认 Sailfish 5.3.0.22、Lipstick 和 B 槽，三份引导分区哈希与基线一致。 [R19 摄像头实测](../../mainline/NATIVE-CAMERA.md#ram-19-普通场景拍照) · [受控退出](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T032513-camera-app-r19/ram-return.log) · [v9 回读](../../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T032513-camera-app-r19/v9-post-camera-verified.log)

## 功能验收

在同一台手机上，用新 `boot_id` 标记待测会话。行为验收同时记录触发动作、实际处理结果以及可观察的变化。布局截图、节点出现、服务运行、模块加载、成功读回 API 和虚拟机模拟各自只覆盖对应阶段。历史记录中的用户确认归属于当时运行的版本。[历史问题和验收索引](</Users/zerox/WorkSpace/Sailfish OS/work/reports/audit-v7-historical-gaps.md:308>)

2026-12-11 的 R38 与 R39 已在 Redmi Note 12 Turbo 上用同一 UFS 独立根启动原厂 Android API 32。根与 `/home` 跨重启回读、原厂 Wi‑Fi HAL 联网和 ConnMan 自动对时、USB MTP 线缆传输与 ECM 回连都有实机记录。原厂 HWC2 的实体 DSI 出帧和 R39 的亮度命令已经验证，实体画面和手指触控待现场验收。[主线核心验证](../../mainline/HALIUM-VALIDATION.md#r38-冷启动联网mtp-持久化与关闭顺序) · [R39 内屏记录](../../mainline/HALIUM-VALIDATION.md#r39-内屏亮度命令与启动包)

| 范围 | v9 及前序同机证据 | 5.3.0.26 Halium 功能验收 |
| --- | --- | --- |
| 启动、USB 调试和回退 | 最新 v9 回读证明 B 槽和 Lipstick 进程在线。v9 Recovery 镜像有 HVF 安装和冷启验证。 | RAM 启动、USB 回传、API 32 和回到原 v9 已通过。后续每个实体运行都重复核对新旧 boot ID、结束状态和引导哈希。 |
| GPU、内屏和桌面 | 先前同机记录验证 Adreno 725 和 Lipstick 直接 KMS 输出，历史操作覆盖锁屏、启动器及 Settings。「显示」页。本轮 v9 回读只确认进程在线。 | 内屏显示真实 Lipstick，记录 HWC/EGL 的实际硬件驱动和帧输出。从触屏解锁进入启动器，打开 Settings 及多个真实应用，验证前后台、应用卡片、返回与关闭。 |
| 屏幕与按键电源 | 历史物理短按唤醒有 LP/CRTC 提交及 retire fence 记录。60/120 Hz 及 DT2W 恢复有前序设备记录。 | 分别执行短按熄屏、短按恢复及双击唤醒，记录首帧可见和实际输入效果。独立验证切换 60/120 Hz 时无黑屏，以及自动熄屏与充电场景的屏幕 UX。 |
| 用户界面和常用应用 | v8/v9 来宾验证官方应用、Settings 页、中文输入和缩放配置；历史同机确认部分原生应用、键盘与封面修复。 | 正常启动钟表、电话、短信、联系人、浏览器、媒体和图库，确认键盘中文/英文切换、输入提交、应用切换及封面。用真实应用走原版 Sailjail 路径。 |
| Wi‑Fi | 同机历史修复验证连接、默认路由与租约，早期故障涉及 QCA6490 CFI、regulatory 和 DHCP。v8 还验证 ConnMan 配置与 D-Bus。 | 对可用测试 AP 完成扫描、关联、DHCP、DNS 和基于 Wi‑Fi 的数据往返。复验重连、休眠恢复和向移动数据切换，隔离 USB ECM 路由。 |
| SIM、语音、移动数据和短信 | 历史实机有 LTE 注册、数据和通话结果。v9 继承双槽、IMS/QTI 和短信扩展。精确 v9 的双向 SMS、换卡、5G 和无缝切换缺少完整记录。 | 测试两槽识别和数据卡选择，分别验证实际注册、IPv4/IPv6、接打电话、双向音频、VoLTE 和 SMS 收发。记录结果类别，不采集号码、身份标识或消息正文。 |
| 扬声器、听筒、麦克风和有线音频 | 历史测试有实机媒体和通话行为，AudioReach、PAL、UCM 和音量规则有软件证据。有线插拔和通话切换的完整验收主要来自 HVF。 | 实测本地播放、录音回放、铃声、扬声器/听筒和有线 TRS/TRRS。记录路由切换、实际声音与音量键效果。 |
| 蓝牙 | 早期同机试验通过 QTI HIDL 和 BlueZ 扫描，发现真实附近设备。打包证据覆盖私有 Binder、HCI 和服务；配对与音频需要实体结果。 | 扫描、配对、重连并与已知外设交换测试数据。实测音频输出、麦克风和回切。 |
| 传感器与旋转 | 前序同机记录读取加速度、方向、ALS、距离、陀螺仪、磁场和罗盘。v9 打包包含相应 SSC、Input 和 SensorFW 接入。 | 每项记录至少两次随真实动作变化的普通用户样本。另验收自动旋转、距离感应及环境光触发的实际 UI 行为。 |
| 相机、视频和灯控 | 12 月 6 日同机日志有真实前后摄 Camera3 帧，前序用户确认过部分相机操作。v3 的完整 JPEG、EXIF、MP4、闪光和授权矩阵主要在 HVF 测试中；额外镜头映射和 VPU 硬解仍需独立实测。 | 在原生 Camera 验证前后切换、双方向 JPEG 及元数据、取景恢复、录制含音频的 MP4、变焦和闪光时序。测试授权撤回、清理后熄灯及休眠后重开。记录实际编解码路径。 |
| 指纹和 PIN | 历史同机有 Goodix/Gatekeeper 修正与后来注册恢复的确认，发行包验证 RPMB 隔离、服务与权限。 | 用同意使用的测试指纹验收注册、匹配、拒绝及 PIN 回退。避免搬移原版设备锁凭据，避免记录生物识别原始数据。 |
| NFC、手电筒、振动、红外 | 历史设备记录覆盖部分控制器和灯控行为，早期有实际振动恢复。v9 的 NFC 标签、真实灯光、振动强度和红外接收闭环没有统一实机验收。 | 用已知标签验证实际读取/状态变化；验证手电筒可见开关及回退；验证真实电机动作；以外置接收端确认红外输出。 |
| GNSS | v8 以 mock Binder 测试 GeoClue 按需启动、授权与空闲退出。历史 GNSS 驱动与服务接入不足以证明新版实体定位。 | 正常位置应用取得两次时间递增的有效定位，关闭客户端后确认按需服务回收。只记录定位结果类别。 |
| 电池、充电、挂起和唤醒 | 历史用户确认电池 UI 恢复。打包默认 `s2idle`，HVF 验证 RTC 醒与挂起计数；实体深度挂起和充电切换的完整矩阵仍空缺。 | 实测充电、断电和 OLED 唤醒。记录实体 `s2idle` 前后成功计数、相同 boot ID、同一桌面进程、RTC/按键恢复及网络恢复。深度挂起单列。 |
| USB 模式、MTP 和设备锁 | v8/v9 来宾验证模拟 UDC 的 MTP、Device Lock 解锁、离线开发者模式和 ECM 回退；真实 ECM/SSH 对本项目可用。 | R38 已通过普通用户策略下的实体 MTP 往返、哈希清理及 ECM/SSH 恢复。锁屏访问策略和实体接拔仍待分别验收。 |
| 存储与图库 | v9 包和 HVF 验证 About/Storage 容量显示、`/home` 绑定挂载及 UDisks2 单次计量。 | UFS 独立根和 `/home` 已跨重启读回测试标记，原版用户配额生效。容量界面及图库对实际媒体的索引仍待验收。 |

实体证据索引：[历史 WLAN、通话、传感器、指纹和交互](</Users/zerox/WorkSpace/Sailfish OS/work/reports/audit-v7-historical-gaps.md:55>) · [同机 Camera3 帧](</Users/zerox/WorkSpace/Sailfish OS/work/logs/live-regression-diag-20261206.txt:213>) · [实体传感器七通道历史](../../../../../work/marble/resident-5322-native-85c59b3e93d33e90/device-app-sensor-autostart.log) · [有线音频 HVF](</Users/zerox/WorkSpace/Sailfish OS/work/reports/build-p10-audio-wired-v1-final.txt>) · [挂起 HVF](</Users/zerox/WorkSpace/Sailfish OS/work/reports/build-p10-suspend-fix-v1-final.txt>) · [v9 容量测试脚本](</Users/zerox/WorkSpace/Sailfish OS/device/packaging/verify-storage-dm0.sh>)

## 官方应用软件包

按包名比较 v9 发行根的 763 项和 5.3.0.26 RAM 候选根的 476 项，得到 301 项仅 v9 有、14 项仅当前候选根有。v9 构建明确列出的 220 个官方 UX 包在精简候选根中均缺失。[软件包差异清单](../../../../../work/marble-halium/parity-5.3.0.26/official-userland/v9-only.tsv)

官方 .26 基础与应用源的求解结果包含 244 个待新增 RPM，覆盖拨号、短信、相机、浏览器、键盘布局、主要设置页、联系人、图库、媒体和其他原版应用。现有 RPM 不发生替换或删除，设备适配包和图形提供者未出现在事务。手电筒设置页等待实际设备提供者，v9 的应用元包由明确的根包列表替代。[依赖事务](../../../../../work/marble-halium/parity-5.3.0.26/official-userland/userland-transaction.tsv)

全部 244 个 RPM 已按照官方 .26 元数据验证 SHA-256，隔离候选副本中的 `rpm -i --test` 已通过。这一步未安装 RPM 或启动服务。[RPM 哈希锁](../../../../../work/marble-halium/parity-5.3.0.26/official-userland/SHA256SUMS.userland-rpms) · [事务测试](../../../../../work/marble-halium/parity-5.3.0.26/official-userland/rpm-install-test.log)

主线 R20 候选以 R19 实测的 stock ODM RAM 根为基础。构建器在 ARM64 Linux 的隔离根中安装同一批 244 个已锁定 RPM，逐项核对安装前后的版本和架构。最终有 720 个 RPM，三份 Android 镜像在安装前后均通过原清单校验。R20 沿用 R19 的 Linux 7.2.8 和正式相机设备树，主机已核验 48 MiB FIT 传输镜像。启动器按归档大小要求至少 6024 MiB 可用内存。 [构建器](build-mainline-userland.sh) · [归档和软件包清单](../../../../../work/marble-halium/parity-5.3.0.26/mainline-official-userland/SHA256SUMS) · [R20 镜像验收](../../../../../work/marble-halium/parity-5.3.0.26/mainline-official-userland/ram20-host-validation.log)

## RAM 候选归档

`build-parity-rootfs.sh` 在 ARM64 Linux 上复制精简 .26 根，在副本中安装上述 244 个 RPM 加 `kmod`、`alsa-utils` 和 `strace`。已安装且版本相同的 `kmod-libs` 保留。副本还包含经过校验的 v9 内核模块与固件、v9 的七条 `softdep` 和只读探针。显式加载顺序所依赖的旧黑名单、图形实验单元和外设实验单元留给后续测试阶段。

```bash
sudo ./build-parity-rootfs.sh \
  "$BASE_5326_ROOT" "$OFFICIAL_USERLAND_RPM_DIR" "$V9_ASSET_DIR" \
  "$V9_SOFTDEP_SOURCE" "$VERIFIED_GSI_IMG" "$VERIFIED_VENDOR_IMG" "$NEW_OUTPUT_DIR"
```

构建器从同一文件系统上两份校验过的 Android 镜像建立临时硬链接，压缩为单一 newc 归档后移除链接。R1 的隔离根包含 723 个已安装包。流式验收核对了归档内两份 Android 镜像的完整 SHA-256、235 个模块、405 个固件文件和手机加载器的大小上限。[R1 归档](../../../../../work/marble-halium/parity-v9/parity-rootfs-r1/rootfs.cpio.gz) · [归档验收日志](../../../../../work/marble-halium/parity-v9/parity-rootfs-r1/archive-verify.log) · [RPM 安装记录](../../../../../work/marble-halium/parity-v9/parity-rootfs-r1/build.log)

## 只读探针

在 RAM 会话期间、现有验收脚本停止 Halium 前调用：

```sh
sh /path/probe-runtime.sh 5.3.0.26 "$boot_id"
```

同一个脚本也接受 `5.3.0.22`，可为当前 v9 收集同口径基线。它核对 Sailfish 版本、PID 1 和可选 boot ID，只读取节点、内核属性、已有 D-Bus 名称及 systemd 状态。探针不启动服务、不注入事件、不发送网络流量，也不会输出网络名称、设备地址、电话或 SIM 标识。末行 `marble_parity_snapshot=ready|scope=passive|functional_acceptance=not-run` 表示已采集当前状态。节点和控制面状态用来定位下一项实体行为测试。
