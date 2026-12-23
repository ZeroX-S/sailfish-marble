# Marble 主线 Sailfish · 当前 LVM2 启动基线

运行组合为 std19 / viewfinder56.9.7 / GNSS56.10.1 / Camera.marble4 /
native-focus2 / native-camera-hal13 / battery56.2。主摄真实 AF、有限待机和原生电量图标
已在真机安装并回归；最新结果见 [当前报告](../../../../work/marble-mainline/release-official-lvm2-v5/FINAL-VERIFICATION-REPORT.md)。

内核及 boot_a 沿用 Linux7.2.8 / official LVM2 原生 12 GB 镜像，SHA-256 为
`9d3b01385e0f9af6de92551d0678f7b8ade8f8a41e64366257eced468570703b`。
A 槽 CRC/active/successful 核对通过，B 槽三个完整分区哈希仍匹配既有基线。
最新相机组合采用正常服务加载和运行验证，未新增整机冷启凭证；先前关机/USB 返回
停滞的原因仍未确定。启动及恢复记录应按报告中的实际版本使用。

下面的 R53/V3/V6/V7 候选和“尚未刷写”描述仅是历史记录，不应重新作为当前部署方案执行。

后置预览方向已按用户反馈追加 180°；当前版修正记录见最新验证入口。此前 std18 的两次整机重启证据保留为上一基线，本轮采用相机重新启动验证。

## 2026-12-13 早期 UFS 候选记录（历史）

2026-12-13 上午已通过实体重启和开发者 USB 模式恢复原生 V9，并核对 B 槽和文件系统。
v5 的跳转前准备通过，但完整内核跳转未返回 V9，手机端停在 `Starting kernel`。
v6 改为保留本次 ABL 启动的动态设备树；09:44 的跳转前诊断及原生 V9 返回验收已通过。
完整 V9 链式启动仍未取得通过证据，A/B 引导分区及 GPT 尚未刷写。

2026-12-13 的新版候选已经在真机启动：电脑仅临时启动 737,280 字节的 U-Boot，
随后由手机 UFS 读取 FIT、内核和独立 Sailfish 根，无需第二次 USB 下载。
最新完整回归的 boot ID 为 `d1f27d84-5dae-4e8c-9fa4-112b95d7959c`。
原版设置界面的 Wi-Fi 开关、保存网络重连、显示、独立存储及 MTP／ECM 已有同次启动证据。
该启动在 uptime 1810.03 秒保持同一 Lipstick 进程和零次网络后端重启，随后再次取得 IPv4 HTTPS 200。
最终 A 槽部署、真正无电脑上电及菜单回退仍待验收，启动分区尚未刷写。

旧 `cd1c0b69-b477-4b40-aef5-5ec7a062a6b6` 试验的控制通道故障已经通过实体重启恢复。
其后完成 V9、B 槽哈希、文件系统核对和多次新内核启动；旧故障的根因仍未确定。

## 候选内容

下表是已完成主线核心真机回归的 v3 基线，目录为
`work/marble-mainline/strict-halium/r53-wifi-control/boot-v3/`。
最终部署须等待修正候选的 V9 回退与自主启动验收通过。
早期离线候选及其回归记录保留在 `r53-ufs-boot/`，不再作为当前部署载荷。

| 产物 | 用途 | SHA-256 |
| --- | --- | --- |
| `loader/stage1-abl-ufs-fit.img` | Android v4 格式的 U-Boot 启动器，737,280 字节 | `e384ecb888820785897eb9e3481f25faae1f7bf02988f0346d1ee024df03a74e` |
| `capsule/fit.itb` | 内核、设备树和 bootstrap，49,105,880 字节 | `6d8a988c65217c717f188d5a3fac2720471584e05cabb4f8324c106a7cdee94e` |
| `bootstrap/rootfs.cpio.gz` | 显式持久运行模式与认证救援通道 | `6f60e2468bc712ee79f12323960dc4f1ec75b800f08eae49f4f6f83828e7b7c7` |
| `core-payload/SHA256SUMS` | 7 个核心 RPM、硬件资源与安装器的清单 | `96caf7b03dca2ec6b50ff54ad28d79f39228754f4f23b5d024e35c3e8b0ddb1f` |
| `ufs-stage.tar.gz` | 经 USB 临时传输的 UFS staging 包，48,750,253 字节 | `84a57fe10c2e20bda19dd4b52c288efb43e85211e9c4e81361eafa8488719b00` |

内核仍为已构建的 Linux 7.2.8，Image SHA-256 为
`54eafa9c8c29f095ec7c8608ba41632bec51d7635ae52b83b17ce3a7092020d0`。
用户态为 Sailfish 5.3.0.26，Halium 使用原厂 Android API 32。
候选保留了此前的 Goodix 下降沿、内屏、RTC 只读时间、KGSL、蓝牙、相机和 TIPC 配置。

配套包为 HWC2 `0.1-10`、MTP `0.1-7`、physical-radio `0.1-2`、
WLAN station `0.2-2`、WLAN uplink `0.1-3`，以及已核验的正式版 mtdev 和 Qt evdev 包。
KGSL、evdev、Type-C、WLAN 和 6 个转发模块来自同次内核构建；
WLAN station 使用与这份内核配套的 `marble_wlan_state.ko`。
当前实际联网使用 station 的 HIDL／D-Bus 后端；保留的旧 uplink 包没有创建转发接口。
[源码、构建和界面回归](wifi-control/README.md)

## 启动与更新

[prepare-ufs-fit-capsule.py](prepare-ufs-fit-capsule.py) 从已校验的 Android v4 传输包取出原始 FIT，
复用现有的 FIT 内部哈希、内核、设备树和 bootstrap 核对。
[build-abl-fastboot.sh](build-abl-fastboot.sh) 的 `--ufs-fit CAPSULE` 模式把确定的路径、字节数、
文件系统 UUID 和 SHA-256 编译进 U-Boot。

启动器按 GPT 标签找到 `userdata`，要求 UUID
`fbf59bf8-f245-4382-a6eb-0d6a21931598`，然后从现有 ext4 读取 FIT。
默认菜单等待 5 秒并选择新 Sailfish；其余选项为 V9 B 槽、USB Fastboot、重启和关机。
FIT 和 V9 加载失败时返回菜单。构建关闭 EXT4 写入和 Fastboot flash。
主机还会从编译后的 U-Boot gzip 中逐条比对完整启动环境。

[stage-ufs-fit-on-v9.py](stage-ufs-fit-on-v9.py) 仅在已核验的 V9 5.3.0.22、
5.10.245 内核、B 槽和 Marble 身份上工作。它确认独立根未被 loop 使用，
核对实际 `boot_b`、`vendor_boot_b`、`dtbo_b` 的内容，再把三份原始分区副本保存在
手机 `userdata` 的私有目录。包内只有预期哈希，实际 V9 分区副本在手机本地生成。
FIT、回退副本和元数据以校验、fsync 和发布流程落盘；已有内容不符时拒绝继续。
`--check` 仅核对已落盘内容。

[package-ufs-fit-stage.py](package-ufs-fit-stage.py) 生成临时传输包。
现有 USB archive server 可传输该文件；会话侧核对整体哈希后在 `/run` 解包。
[run-post-usb-halium.py](run-post-usb-halium.py) 新增 `--ufs-boot CAPSULE`：
仍要求传输包和 bootstrap 作为校验输入，实际启动只发送启动器，无第二次 FIT USB 下载。
原 `--post-usb` 路径保留。

核心安装继续使用 [install-sidecar-core.sh](install-sidecar-core.sh)。
安装器拒绝活动核心服务和仍在运行的 Lipstick。
更新已有硬件资源前核验旧 RPM 和旧清单，准备并核验新资源后才替换；
中途失败时保留恢复目录，成功后验证 RPM 与资源并同步文件系统。

## 持久运行条件

bootstrap 的 `--persistent CORE_PAYLOAD` 只接受物理、可写的独立 UFS 根。
它把选定 RPM 文件、服务链接与硬件资源的预期摘要放进 initramfs。
[phone-halium-persistent-core.sh](phone-halium-persistent-core.sh) 在 Android 和硬件准备服务前核对这些内容，
通过后由系统单元自行启动 Type-C 和 WLAN station，去除启动后由电脑补载 WLAN 的依赖。

[phone-halium-witness.sh](phone-halium-witness.sh) 继续要求真实 API 32 和 Binder 服务。
持久模式还要求根和 `/home` 均为可写 ext4，以及本次启动的 HWC2 服务成功退出、
Lipstick 进程、Wayland socket 和同 boot ID 的 HWC2 证明。
通过后先持久写入启动记录，再生成本次 RAM ready 标记。
原 25／30 分钟保护仅在这两个显式持久标记均存在时退出。
联网测试独立执行，离线状态本身不阻止正常手机启动。

普通开发包的限时回退行为保留。新的认证救援通道为 USB `2223`。
在当前实体启动用原授权私钥和严格固定的主机密钥完成认证，
核对原 boot ID，并确认命令进入 PID 1 的挂载命名空间。
[实体救援通道](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/rescue-ssh-readback.log)

## 当前真机证据

- [冷启动 Wi-Fi 关闭状态](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/wifi-off-readiness.log)：0.2-2 保留用户关闭选择，登录后无先行 HAL 启动。
- [原版设置完整界面套件](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/generic-wifi-ui-suite.log)：Goodix 输入触发同一 Settings PID 的 D-Bus 调用，关闭、开启和保存网络重连均通过。
- [已安装核心字节](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/current-core-bytes.log)：7 个核心包 RPM 校验及 89 个文件、11 个链接与持久 bootstrap 一致。
- [超过 30 分钟](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/cold-durability.log)：1810.03 秒，同一 Lipstick PID，网络后端与 ConnMan 重启次数为 0；B 槽仍与基线一致。
- [A 槽原始备份](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/slot-a-backups.log)：boot 192 MiB、vendor_boot 96 MiB、dtbo 24 MiB，主机副本与实体分区 SHA-256 一致。
- [独立 UFS 根](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/r53-root-check.log)及[家目录配额](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/r53-home-check.log)：跨启动原标记和摘要一致。
- [内屏 TE](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/panel-gpio86-te.log)：亮屏 2 秒 240 个边沿，熄屏 0 个；[DSI 时序](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/stock-panel-timing.log)保持 1080×2400、120 Hz。
- [实体 USB](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/stock-mtp-roundtrip.log)：MTP 上传、下载、删除和哈希相同，窗口结束后 ECM 在同一 boot ID 恢复。

后续冷启动修复了蓝牙预载所有权、同包模块符号依赖和电量模块摘要。
Bluetooth `0.1-4` 与 battery `0.1-3` 在 `d1f27d84…` 自动就绪，
普通用户扫描到 14 个设备，退出后蓝牙关闭且 Wi-Fi 继续取得 HTTPS 200。
同次启动再完成显示、存储、网络及实体 MTP／ECM 回归。
[冷启动外围设备](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v4/peripheral-cold.log) ·
[同次核心回归](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v4/core-verdict.log)

实际 boot 分区所在 LUN 为主线下的 `/dev/sde`，主备 GPT 有效且一致。
原生 `marble-bootctrl` 的相同二进制已在隔离 GPT 副本中验证：
拒绝标记非活动 A 槽，显式标记活动 A 槽时只更新其属性与 GPT CRC，B 槽保持不变。
主线当前没有 `androidboot.slot_suffix`，最终标记成功时须在确认实际 A 槽启动后显式指定 `_a`。
[只读状态](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v4/boot-control-read-only.log) ·
[原始 GPT 备份](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v4/boot-control-backup.log) ·
[隔离槽位回归](../../../../work/marble-mainline/strict-halium/r53-wifi-control/boot-control-fixture.log)

正常蜂窝注册等其余 V9 对齐仍待完成。

## V4 的 V9 设备树修正

受保护的 Vendor Boot 包含 14 个基础设备树，DTBO 包含 92 个覆盖。
按实际模型、兼容串和相同 `qcom,msm-id` 匹配后，Ukee 基础树位于索引 7，
唯一的 Marble 覆盖位于索引 32。旧的 0/0 组合仍呈现 Cape 参考板模型。
新 [prepare-v9-board-fdt.py](prepare-v9-board-fdt.py) 先核对输入与 B 槽完整 SHA-256，
再合并匹配的基础树与板级覆盖，复制 Qualcomm 板级根属性并剔除临时启动状态。

生成的 `v9-fdt.dtb` 为 683,407 字节，SHA-256 为
`8c1bebaa113808aaf4dd5f9df016fd962785bdd0ab1f491b9e3655bc8cc7cc73`。
U-Boot 对这个独立文件核验大小、摘要和 Marble 模型，再准备 V9。
原始三份 B 槽镜像继续按原哈希校验。

准备目录为 `work/marble-mainline/strict-halium/r53-wifi-control/boot-v4/`，尚未在手机执行：

| 产物 | 默认行为 | SHA-256 |
| --- | --- | --- |
| `loader/stage1-abl-ufs-fit.img` | 主线 Sailfish | `314b28fd81fc309e3622e474f611fda2acddb231184fbef1d78b4bdabbb10357` |
| `v9-loader-prep/stage1-abl-ufs-fit.img` | 准备 V9 并返回 USB Fastboot，跳转前停止 | `8b281a8de866fd600fe5ea6ae6ea27a8c7ef6c3c5690309de1edeb19cb97dd59` |
| `v9-loader-witness/stage1-abl-ufs-fit.img` | 自动选择 V9，并附带内核见证标记 | `82af9ba96a33407f15969e9dc761b156faf898106a31ec3e5f5aa5650383d8f3` |
| `ufs-stage.tar.gz` | 带独立 V9 FDT 的文件发布包 | `6a32bddef2b1548495515709921125765901d2bee38467c01707f51f13896065` |

v4 保留同一份已测试的主线 Image、bootstrap、FIT 和 7 个核心包。
新发布流程通过了实际 Linux 文件系统上的重复读回、DTB 元数据硬链接、损坏及符号链接拒绝，
并保留旧发布流程回归。外层清单完全重算的 Cape FDT 仍被板型校验拒绝。
这些结果属于离线完整性与文件流程验证。
[候选一致性](../../../../work/marble-mainline/strict-halium/r53-wifi-control/persistent-bundle-v4-validation.log) ·
[新文件发布回归](../../../../work/marble-mainline/strict-halium/r53-wifi-control/ufs-stage-fdt-filesystem.log) ·
[错误板型拒绝](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-board-negative-regression.log)

设备恢复后的第一个试验只运行 `bootm start/loados/ramdisk/fdt/prep`，
通过已启用的只读 OEM console 收集结果，再复位到原 V9。
只有该阶段实际成功、返回 V9 且 B 槽哈希不变后，才允许下一步内核跳转。
完整回退还必须读到 `marble.ufs_v9_chain=1` 内核标记。
[缺少准备证明时拒绝跳转](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-preparation-gate-regression.log)

## V5 的临时 V9 槽位策略

A 槽成为默认入口后，从菜单临时加载 B 槽内核不会改变固件的默认槽位。
原生 V9 的 `marble-boot-successful.service` 会按 B 内核参数尝试标记 B；
原生工具在隔离副本中确认会拒绝非活动 B 槽，即使该槽已带成功标记。

v5 仅在 V9 分支附加 `systemd.mask=marble-boot-successful.service`，
并保留内核见证标记。这个参数只屏蔽本次启动的指定单元；正常固件启动 V9 的服务文件保持原样。
主线分支在进入 FIT 前清空这些参数。
该机制的作用域由 [systemd 文档](https://www.freedesktop.org/software/systemd/man/latest/systemd-debug-generator.html)说明，
并已使用 Sailfish 5.3.0.22 的原版生成器和共享库验证：只生成一个运行时屏蔽链接，原单元文件摘要不变。

v5 历史候选目录为 `work/marble-mainline/strict-halium/r53-wifi-control/boot-v5/`：

| 产物 | SHA-256 |
| --- | --- |
| 主线默认启动器 | `bd377bc3fb039398589ac14a48728c99f8c47b450fe1606ff4effb7eb889d24c` |
| V9 跳转前诊断启动器 | `af6459c3a62d4c8f5b41f372d2485f12b207c49e4d9edcc777946e44fb12db48` |
| V9 见证启动器 | `001f54c9e4f8ecee01f686b5f9807eccee4e4fd1ff075404d6520b136bca13a3` |
| 文件发布包 | `f3740a2193bc7c6a7a4b06950062dfb5246c6df1448186ccc19ac32c73f8551d` |

所有启动器仍为 737,280 字节，主线 Image、FIT、bootstrap、核心包及匹配 V9 FDT 与前一候选一致。
新的验收先要求 B 槽已经成功且可启动，再检查 V9 临时会话的服务确实处于运行时屏蔽状态。
上午实际完成跳转前诊断并返回原生 V9，但完整跳转未恢复 USB；该候选不用于最终部署。
[原版生成器验证](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-successful-runtime-mask.log) ·
[槽位工具回归](../../../../work/marble-mainline/strict-halium/r53-wifi-control/boot-control-slot-policy-fixture.log) ·
[参数分支隔离](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-policy-isolation.log) ·
[v5 一致性](../../../../work/marble-mainline/strict-halium/r53-wifi-control/persistent-bundle-v5-validation.log)

## V6 保留本次固件设备树

恢复后的原生 V9 确认实际基础树索引为 7、覆盖索引为 32。
仅合并这两个静态输入仍未包含固件在每次启动注入的 Gunyah、SCM 与 DDR 信息。
当前原生树和 v5 静态树的内存保留区一致，不能据此把失败归因于空内存布局。
动态节点的差异是后续修正依据，尚未证明它是全部启动失败的唯一原因。

[uboot-marble-abl-fdt.h](uboot-marble-abl-fdt.h) 在 U-Boot 分配完主要加载缓冲区后，
将本次 ABL 传入的有效设备树复制到另一块保留内存，供 V9 分支使用。
该分支要求 Marble 模型及 Gunyah 节点有效，再复制到启动用 FDT 缓冲区。
每次使用当前固件提供的数据；采集到的旧运行时设备树不作为启动载荷。
主线 FIT、Image、bootstrap 和核心包保持原先已测试的字节。

当前候选目录为 `work/marble-mainline/strict-halium/r53-wifi-control/boot-v6/`：

| 产物 | SHA-256 |
| --- | --- |
| 主线默认启动器 | `c8a0139a418835b6057a8dfb24b3ed816e76c7d13dd073916947e5a005b960e3` |
| V9 跳转前诊断启动器，精简输出版 | `d639f299dd65f52a358e0957099c77428fa234fefd489f19216b722c1fbd6341` |
| V9 见证启动器 | `c4216954c806c7cef8120348061337403496ca2204aab008c3c81944fb91ccfe` |
| 文件发布包 | `89d34f80b418258d0e1761da6a81617702aab9e4fd36c96aacc453be9663cd20` |

三份启动器均为 737,280 字节。启动环境和编译源码的绑定校验通过，文件已在手机私有目录发布并读回。
跳转前诊断确认当前固件 FDT 已保留，Gunyah 和 SCM 节点存在，
并依次记录 `MARBLE_V9_FW_FDT_READY`、`MARBLE_V9_BOARD_READY`、
`MARBLE_V9_PREP_READY` 和 `MARBLE_V9_NO_KERNEL_JUMP`。
随后原生 V9 以新 boot ID `2d704cd6-e05a-45fb-8901-7b8a4ff92c72` 返回，
三个 B 槽哈希相同，主备 GPT 及槽位属性不变，`userdata` 为 clean 且错误计数为 0。
这只证明准备阶段和复位返回，不能替代完整内核跳转验收。
[候选一致性](../../../../work/marble-mainline/strict-halium/r53-wifi-control/persistent-bundle-v6-validation.log) ·
[准备阶段结论](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-preparation-physical-zc97grgp/verdict.log) ·
[准备阶段绑定](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-preparation-physical-zc97grgp/verdict.json) ·
[返回后的槽位状态](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-preparation-physical-zc97grgp/returned-slots.log)

## 已取得的离线证据

- [最终候选核对](../../../../work/marble-mainline/strict-halium/r53-ufs-boot/persistent-candidate-validation.log)：
  编译环境、FIT 内部内容、嵌入脚本、持久标记和核心包清单一致。
- [核心文件校验](../../../../work/marble-mainline/strict-halium/r53-ufs-boot/core-guard-qemu.log)：
  相同 Linux 7.2.8 的隔离 QEMU 夹具接受匹配内容，拒绝损坏模块和错误服务链接。
- [核心包升级](../../../../work/marble-mainline/strict-halium/r53-ufs-boot/core-installer-qemu.log)：
  真实 Sailfish 独立根副本拒绝活动进程和损坏的旧资源，完成旧资源到配套资源的更新及重复安装验证。
- [文件系统复核](../../../../work/marble-mainline/strict-halium/r53-ufs-boot/core-installer-filesystem-audit.log)：
  测试根的完整 `e2fsck -fn` 通过，原始 golden root 文件哈希未变。
- [UFS 发布流程](../../../../work/marble-mainline/strict-halium/r53-ufs-boot/ufs-stage-filesystem-verdict.log)：
  在隔离文件系统中完成发布、重复核对、元数据硬链接、损坏副本拒绝和符号链接拒绝。
- [编译环境绑定](../../../../work/marble-mainline/strict-halium/r53-ufs-boot/loader-foreign-uuid-regression.log)：
  自洽但采用另一 userdata UUID 的 capsule 被编译后的启动器核对拒绝。
- [旧启动入口回归](../../../../work/marble-mainline/strict-halium/r53-ufs-boot/legacy-launcher-check.log)：
  原 R53 TIPC 临时启动路径的预检保留。

这些离线夹具仅覆盖相应安装和校验流程。当前实体证据单列在上方；
真正无电脑上电和菜单回退仍有待实测。

## 剩余固化顺序

1. 完成 v6 的完整 V9 跳转验收，要求新 boot ID、内核见证标记、运行时单元屏蔽、B 槽哈希和文件系统检查同时通过。
2. RAM 验证 v6 的主线默认入口，复核核心服务及显示、存储、网络和 USB。
3. 复核 B 槽与文件系统，验证菜单操作。
4. 核对 A 槽容量、原始备份与 Boot Control 状态，再完成最终部署及真正无电脑上电验收。

当前主机入口依次为 `r53-wifi-control/stage-ufs-v6-on-phone.py`、
`test-v6-v9-preparation.py`、`test-ufs-v9-fallback.py`。
后者要求与 v6 产物一致的真实准备阶段证明，缺少证明时不会请求设备启动。

其后继续正常 SIM 注册、GNSS、正常曝光和其余 V9 功能对齐。
