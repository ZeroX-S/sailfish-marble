# Marble 后置超广角的主线相机接入

## 已证实的板级线路

同一台 Redmi 的 v9 物理日志记录后置超广角为 Ofilm IMX355，slot 2，芯片 ID `0x0355`。下游 CCI 探测日志记录地址 `0x34`，按 Qualcomm CCI 的移位规则转换为七位 I²C 地址 `0x1a`。原厂 Vendor 也包含对应 CamX 模组配置。下表由该机 v9 捕获的合并 DTB 回读。 [原机探测](../../../../work/marble/resident-5322-native-2ec880d55f89bb73/device-camera-kernel-sensor-probe.log) · [Qualcomm CCI 地址换算](https://android.googlesource.com/kernel/msm.git/%2B/91f7f8a77d67b7fdad11392d7b379c484c7a507e/drivers/media/platform/msm/camera/cam_sensor_module/cam_sensor/cam_sensor_core.c) · [板级回读](../../../../work/marble-mainline/camera-readiness-audit/sm8450-camss-v2/imx355-board-facts.log)

| 资源 | 板级事实 |
| --- | --- |
| 控制总线 | CCI0 `0x0ac15000`，master 0，GPIO110/111 |
| MCLK | GPIO101，19.2 MHz |
| 复位和安装 | GPIO24，低电平复位；模组安装 roll 90° |
| I/O 电源 | PM8450 L4，1.8 V |
| 模拟电源 | PM8008J L3，2.8 V |
| 数字电源 | PM8008J L2，1.2 V |
| PM8008J 总线 | GENI I²C `0x00994000`，下游控制地址 `0x0c`、稳压器地址 `0x0d` |
| 像素通路 | CSIPHY0 `0x0ace4000`，寄存器窗口 `0x2000` |

原厂 CamX 模组的 Chromatix 符号表记录 `laneAssign=0x3210`。逐条解析符号所指向的寄存器值，三个原厂模式（3280×2464、3280×1848、1640×928）均为 10-bit、四条 CSI‑2 数据 lane，`0x0114=0x03`。输出 PLL 为 75 倍、预分频为 2；配合板上 19.2 MHz MCLK，占用 360 MHz 链路，符合 7.2.8 IMX355 驱动的四 lane 和频率约束。旧版 CamX 的 Camera3 路径仍依赖 Qualcomm Spectra request manager。 [原厂模式解码](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/verified-imx355-modes.log) · [复验脚本](audit-stock-imx355.py) · [Linux 的 lane 和速率逻辑](https://lkml.rescloud.iu.edu/hypermail/linux/kernel/2607.1/15688.html) · [CamX ABI 审计](../../../../work/marble-mainline/camera-readiness-audit/r5-camera-abi.log)

## 7.2.8 回移试验

R13 启动 FIT 中的 CCI0 和 CCI1 均禁用，设备树只有 `qcom,sm8475-camcc` 时钟节点，没有独立 CSI2 PHY、CAMSS、PM8008 或 IMX355 节点。7.2.8 构建已有 CCI 和 PM8008 驱动模块，`CONFIG_SM_CAMCC_8450` 与 `CONFIG_VIDEO_IMX355` 均未启用。 [R13 真机探针](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/development-ssh-probe.log) · [内核与 DT 审计](../../../../work/marble-mainline/camera-readiness-audit/kernel-dtb-audit.log)

已取回并校验 SM8450 CAMSS v2 的 7 封原始补丁。用同一份 7.2.8 源码分别对原始文件和套用本项目六个 SM8450 DTS 补丁后的文件执行无 fuzz 检查。补丁 02、04、05、06、07 的文本可应用。补丁 01 的目标绑定文件不存在。补丁 03 修改独立 PHY 接入，六处代码上下文在 7.2.8 均不匹配。7.2.8 源归档也缺少独立 CSI2 PHY 驱动。 [上游 CAMSS 系列](https://lore-kernel.gnuweeb.org/all/20261026224957.1115370-1-vz%40kernel.org/T/) · [独立 PHY 前置系列](https://lkml.iu.edu/hypermail/linux/kernel/2607.3/13167.html) · [应用结果](../../../../work/marble-mainline/camera-readiness-audit/sm8450-camss-v2/apply-audit.log)

上游补丁中的 SM8450 PHY0 寄存器地址与 Marble 的旧设备树一致。它新增的是 `qcom,sm8450-csi2-phy` 和 `qcom,sm8450-camss`，本轮没有为 SM8475 验证匹配项、时钟速率或电源域。可行的下一道编译门槛是先把独立 PHY 和 CAMSS 外部 PHY 支持收进同一可构建内核，再补板级 PM8008J、电源和传感器端点。本轮停在源码与设备树核对阶段，镜头供电、媒体图和出帧均待实机验证。 [设备树补丁](../../../../work/marble-mainline/camera-readiness-audit/sm8450-camss-v2/patches/05.patch) · [校验清单](../../../../work/marble-mainline/camera-readiness-audit/sm8450-camss-v2/SHA256SUMS)

## 独立 PHY 与 CAMSS 前置版本

1. 独立 CSI‑2 PHY v18 的顺序为绑定、驱动，PHY 维护分支对应 `3b0140f37d25`、`772ff99404a1`。两封补丁在新的 AArch64 Linux 7.2.8 目录无 fuzz 应用。使用项目内核配置启用 `PHY_QCOM_MIPI_CSI2=m` 后，核心与 3PH D‑PHY 对象均编译成功，并链接成 `phy-qcom-mipi-csi2.o`。保存的文件是 ELF 可重定位对象。 [PHY 合入记录](https://lists.openwall.net/linux-kernel/2026/09/23/1768) · [编译和链接](../../../../work/marble-mainline/camera-readiness-audit/phy-external-prereqs/media-direct-check.log) · [对象校验](../../../../work/marble-mainline/camera-readiness-audit/phy-external-prereqs/SHA256SUMS)
2. 通用 PHY v20 的前四封补丁按 `090055ee6295`、`89c5ae2b1961`、`2ee4e00dc1a3`、`fcce260fa4ba` 的次序加入释放竞态修正、按设备树节点取 PHY、资源管理包装及文档修正。这部分也在 7.2.8 无 fuzz 应用。 [PHY 核心合入记录](https://lkml.iu.edu/2609.2/20390.html) · [应用与对象重编译记录](../../../../work/marble-mainline/camera-readiness-audit/phy-external-prereqs/phy-core-and-provider.log)
3. CAMSS 使用已合入主线的 `0ee6c8a921b1` 外部 PHY 接口，再用 `ba5752445d3d` 的 lane 编号修正。取该提交的 CAMSS 文件，并使用 v7.4-rc1 的独立 PHY 绑定 `1f1e2a4993b2`，十月 SM8450 系列的 01、03、04 全部通过无 fuzz 应用。原始 v18 绑定与最终绑定内容有差异，直接补入 7.2.8 后，十月 01 与两条主线 CAMSS 补丁仍有上下文冲突。完整的 7.2.8 CAMSS 回移和编译还未完成。 [外部 PHY 提交](https://github.com/torvalds/linux/commit/0ee6c8a921b13944aad03fcc30b18c6de31b8e32) · [lane 编号提交](https://github.com/torvalds/linux/commit/ba5752445d3dd69c772560330c812ccb99ad6e18) · [十月补丁对照](../../../../work/marble-mainline/camera-readiness-audit/phy-external-prereqs/post-phy-october-apply.log)

## 可构建的 7.2.8 相机候选

在 pmaports `c8dafb0aedb685b61387c879c246fc46bc49b98c` 的 Marble 源码上完成了回移。CAMSS 端点遍历在 7.2.8 使用原有迭代器并通过 `__free(fwnode_handle)` 释放引用。候选也纳入了两条已合入的 SM8475 相关 CAMCC 电源折叠修复。构建产出完整 ARM64 Image，并为同一内核打包 CAMSS、CSI‑2 PHY、CAMCC、IMX355、CCI、PM8008 等模块。最终 Marble DTB 中相机时钟控制器、CAMSS、两个 CCI 和六个外部 PHY 均为 `disabled`。 [回移与完整构建](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/build-camera-kernel.log) · [镜像、模块和 DTB 清单](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/final-camera-bundle.log) · [CAMCC 电源状态勘误](https://lists.openwall.net/linux-kernel/2026/11/08/1343)

使用 `mainline/build-kernel.sh halium-camera-build PMAPORTS_CHECKOUT LINUX_TARBALL NEW_OUTPUT_DIR [JOBS]` 重建独立候选。相机补丁目录含 SHA‑256 清单；打包前会核对最终 DTB 中相机节点都处于禁用状态。原来的 `halium-build` 仍用于常规临时试启。ARM64 QEMU 实际从新 Image 加载了 15 个相机模块及依赖，完成驱动注册。 [构建入口](build-kernel.sh) · [配置回归](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/project-camera-config.log) · [模块装载](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/camera-qemu-smoke.log)

同一相机内核完成了 QEMU 上的完整 Sailfish 5.3.0.26 Halium 启动，Android API 32 和 BinderFS 服务查询通过，Sailfish 的模块索引含相机驱动。停止后回读三份 Android 镜像哈希并观测重启。实体 RAM 16 传输包 `7b02612010000016` 已通过 U-Boot 尺寸守卫、FIT 组件、归档及 SSH 身份校验；从最终 FIT 回读的十个相机相关设备树节点保持禁用，实体 RAM 启动待验证。 [Halium QEMU 启动与回退](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/camera-halium-qemu-validation.log) · [RAM 16 传输验收](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/ram16-transport-validation.log) · [最终 FIT 供电边界](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/ram16-fdt-power-guard.log)

完整内核以压缩包发布。Linux 解包后通过整树 SHA‑256 回读，大小写不同的 `xt_TCPMSS` 和 `xt_tcpmss` 模块也分别验证。Mac 的大小写不敏感卷在散目录解包时会折叠这两个名字，内核构建和 RAM 打包均使用 Linux 上验证过的目录。 [内核压缩包](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/halium-camera-728-aarch64.tar.zst) · [Linux 回读](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/camera-kernel-archive-verified.log)

回读新 DTB 与原机设备树时，CAMSS 的 12 个寄存器起点与原机条目直接一致，两个 VFE Lite 起点是原机合并窗口内的偏移，仍需核实原生驱动实际访问范围。10 组中断参数可与原机对应，主线使用的 `0x800/0x460` SMMU 说明符也出现在原机 IFE 上下文。IMX355 所接 PHY0 的寄存器和中断一致。 [基础资源对照](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/camss-board-resources.log) · [VFE Lite 补核](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/camss-lite-resources.log)

原厂传感器上电表先拉低复位，依次开启模拟、数字、I/O 电源和 19.2 MHz MCLK，最后拉高复位。原机 PM8008J 通过 `0x0c/0x0d` 访问，GPIO11 的原厂驱动状态为高。原机节点未声明 PMIC 中断，而当前主线 PM8008 的探测和设备树绑定要求中断；这是提供镜头电源前仍需补齐的一项。原机 L2 设为 1.2 V、最小压差 24 mV。主线通用 L2 驱动使用 225 mV，所需输入 1.425 V 超出当前共享 S12 电源的 1.4 V 上限。原版 IMX355 驱动也会先启时钟，再启稳压器，与原厂表的顺序不同。现有编译结果覆盖驱动装载，镜头供电和出帧仍待真机验证。 [上电和关断记录](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/verified-imx355-modes.log) · [Qualcomm 电源序列类型](https://android.googlesource.com/kernel/msm.git/%2B/2855119a98f7386cda66cf286ac55b2831d09757/drivers/media/platform/msm/camera/cam_sensor_module/cam_sensor_utils/cam_sensor_cmn_header.h)

## RAM 17 的 PM8008J 和 IMX355 上电验证

7.2.8 相机补丁新增 PM8008 无中断模式、每路 LDO 压差配置、Marble 的 IMX355 板级设备树及专用上电顺序。无中断的 MFD 只注册稳压器。QEMU 用实际 Linux 驱动和模拟 PMIC 对照了四种情况。旧驱动因缺少 IRQ 拒绝探测。通用压差使 LDO2 的 1.2 V 请求失败。指定原机的 24 mV 后，模拟 LDO2 写入 1.2 V 并完成启停，模拟共享 S12 保持 1.35 V。无效压差被驱动拒绝。 [补丁校验](camera-7.2.8/SHA256SUMS) · [PM8008 无中断回移来源](https://lkml.iu.edu/hypermail/linux/kernel/2609.1/01450.html) · [四组 QEMU 对照](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/pm8008-qemu-acceptance.log)

模拟镜头在电源未就绪时拒绝启动 MCLK。Marble 专用路径通过 QEMU 上的实际驱动绑定，开启稳压器和 MCLK 并释放复位，随后读回模拟芯片 ID `0x0355`。日志也记录了运行时挂起和恢复的复位、电源与时钟状态。实体 PM8008J、IMX355 芯片 ID、CSI‑2 链路和出帧仍需真机验证。 [上电顺序对照](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/imx355-qemu-acceptance.log)

RAM 17 传输镜像 `7b02612010000017` 已按 48 MiB 的 U-Boot 传输守卫打包，并核对完整 FIT、引导根和 Sailfish 归档。从实际外层镜像取出的 DTB 中，13 项相机相关节点均为 `disabled`，其中包括 PM8008J、PM8450 L4 和 IMX355。Linux 解包验证了完整内核归档和模块树。 [构建日志](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/pm8008j-packaging.log) · [传输校验](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/ram17-transport-validation.log) · [最终 DTB 校验](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/ram17-fdt-power-guard.log) · [内核归档](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/halium-camera-pm8008j-728-aarch64.tar.zst)

从原始 7.2.8 源码应用完整补丁栈，得到与已构建内核完全相同的 `.config`。同一内核冷启无磁盘 Cortex‑A72 QEMU，进入 Sailfish 5.3.0.26，读取 Android API 32、BinderFS 和相机模块索引。受控停止后，System、Vendor 和 ODM 的 SHA‑256 均通过核验，随后观察到重启。 [干净配置构建](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/pm8008j-clean-config.log) · [QEMU 完整启动与回退](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/qemu-rollback.log)

设备树绑定校验覆盖最终 DTB 和一份把相关节点设为 `okay` 的离线副本。两组预期失败分别拒绝 0 µV 压差和缺少复位 GPIO 的 Marble IMX355。离线副本没有打包进启动镜像。 [设备树验证](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/schema-check/result.log) · [预期失败](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/schema-check/schema-negative.log)

### RAM 17 真机读回和 CAMCC 重复注册

2026-12-11，真机从原厂 Fastboot 进入 RAM 17（boot ID `f0b8140d-2e62-4221-be6b-fcfc05784fb2`）。Sailfish 5.3.0.26、Linux 7.2.8、原厂 ARM32 自检、Android API 32 和两类 Binder 查询均通过。默认引导后的相机节点仍处于禁用状态。 [启动日志](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T003335-17-launch.log)

在同一次 RAM 会话中，用临时设备树覆盖启用 PM8008J、PM8450 L4、CAMCC、CCI0 和 IMX355。实体 PM8008J 在 `1-000c` 绑定。I²C 跟踪记录 `2-001a` 收到寄存器地址 `00-16`，回读 `03-55`。镜头进入运行时挂起，卸载覆盖后两个 I²C 设备均移除，S12 回到探测前的 1,352,000 µV，USB ECM 保持连接。 [I²C 实机轨迹](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T003335-17/imx355-id-trial.log) · [独立清理核对](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T003335-17/imx355-id-postflight.log)

同次会话第二次启用 CAMCC 时，驱动复用了第一次注册已消耗的静态时钟初始化数据。故障现场 `__clk_register+0x70` 尝试读取空的 `hw->init`，正常重启随后卡在 `wait_for_device_probe()`。在 Android 三份镜像和 v9 三份引导分区校验通过、所有物理块设备均无可写挂载后，使用紧急重启恢复原 v9。Mac 重新枚举并匹配原 v9 的 SSH 主机密钥。探针现要求从新加载的 CAMCC 模块开始，在设备树覆盖移除后卸载该模块。 [故障栈](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T003335-17/imx355-media-fault-kernel.log) · [停机等待栈](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T003335-17/ram17-shutdown-stack.log) · [B 槽校验](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T003335-17/v9-before-return-compare.log) · [v9 恢复](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T003335-17/v9-recovery-verification.log)

### 真机 RAW10 出帧和重开

第二次 RAM 17 冷启（boot ID `b1abb475-c312-4d10-a0f7-ee061697830e`）使用首次加载的 CAMCC，IMX355 经 CSIPHY0、CSID0、VFE0 RDI0 出现在原生媒体图。首次 `STREAMON` 失败于 CCI0 队列 0 超时，镜头的第一笔配置寄存器写入 `0x0136` 返回 `EIO`。失败清理还出现了稳压器和时钟释放警告。 [首次试验](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T005152-17-camera/imx355-capture-trial.log) · [内核错误](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T005152-17-camera/imx355-capture-kernel.log)

回移 CCI 运行时恢复重置和 CAMSS 部分启动失败清理，并让测试等到 CCI 进入运行时挂起再发起采集。同一 boot ID 内用临时模块替换复测两轮，每轮通过 `VIDIOC_STREAMON` 后从 `/dev/video0` 取到四帧 `3280×2464` 的 `pRAA`，四帧 SHA‑256 各不相同，帧间隔约 33 ms。两次覆盖和 CAMCC 均完成卸载，复测区间未出现新的内核警告，原始帧文件已从 RAM 清理。断电后立即重开、相机应用、其他镜头、JPEG 和带音频视频仍需验收。 [CCI 补丁来源](https://lkml.iu.edu/hypermail/linux/kernel/2612.0/02295.html) · [CAMSS 补丁来源](https://git.kernel.org/pub/scm/linux/kernel/git/next/linux-next.git/commit/?id=9f90b69f3f55788525ff5f586c51bfd450360f52) · [两轮帧证据](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T005152-17-camera/imx355-capture-acceptance.log) · [清理核对](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T005152-17-camera/imx355-recovery-postflight.log)

正常停机重新核对了三份 Android 镜像及 B 槽引导哈希。Mac 重新枚举 Redmi 并匹配原 v9 SSH 主机密钥，现有登录密钥未获接受。启动器、临时设备树、配套模块和采集工具全程运行于 RAM。 [真机采集探针包](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/imx355-media-probe-arm64-r3.tar.gz) · [干净补丁栈配置验证](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/stream-recovery/clean-config-build.log) · [故障路径夹具](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/stream-recovery/failure-path-fixture.log) · [B 槽校验](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T005152-17-camera/v9-before-return-compare.log) · [v9 恢复](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T005152-17-camera/v9-recovery-verification.log)

## 原版 Jolla Camera 的主线后端

主线服务从 CAMSS 的单平面 `pRAA` 采集节点映射缓冲，把带行填充的 RAW10 转为 BT.601 NV12，并经 v9 的 Camera socket 交给 `marblecamsrc` 和 `marblecamerabin`。沿用 v9 的 Sailjail Camera 授权程序。Qt 当前枚举一个后摄，原生拍照包保留五种 v9 画面尺寸。ARM64 夹具验证了封印共享内存、普通套接字和前摄不可用的应答。 [V4L2 RAW10 格式](https://docs.kernel.org/userspace-api/media/v4l/pixfmt-srggb10p.html) · [帧传输测试](../../../../work/marble-mainline/native-camera-app/frame-transport-fixture.log) · [像素转换测试](../../../../work/marble-mainline/native-camera-app/raw10-nv12-check.log)

Sailfish 5.3.0.26 QEMU 来宾里，原版 Jolla Camera 以 UID 100000 运行在 Sailjail 内。测试使用可辨识的 RAW10 图样、Mesa 软件渲染，以及供来宾 OHM 注册资源管理服务的本地 D-Bus 配置。同 UID 的非相机进程被原有授权程序拒绝，随后原版应用获得 Camera 权限并显示预览。通过 Weston 测试座席触发快门后，应用保存了 `1920×1440` JPEG，预览与照片均可读到测试图样的四个区域。 [Sailjail 应用权限](https://docs.sailfishos.org/Develop/Apps/Application_Permissions/) · [来宾启动与授权日志](../../../../work/marble-mainline/native-camera-app/qemu-stock-camera-ui-evidence.log) · [预览截图](../../../../work/marble-mainline/native-camera-app/stock-jolla-camera-preview.png) · [JPEG](../../../../work/marble-mainline/native-camera-app/stock-jolla-camera-still.jpg) · [像素核对](../../../../work/marble-mainline/native-camera-app/stock-camera-image-check.log)

ARM64 试验包含已在真机采集的 RAM 17 模块、原生相机服务和 15 项官方 `.26` RPM。RPM 从固定版本仓库校验 SHA‑256，在与原 RAM 载荷 476 个已安装包完全匹配的隔离根中通过仅新增求解、安装试验和原版 RPM 文件校验。`probe-imx355-id.sh BOOT_ID RUN_ID --native-camera SECONDS` 会装载匹配的临时设备树，配置 `pRAA`，验证 OHM 和 Sailjail 的 D-Bus 名称，随后在已确认的 RAM 根启用相机套接字。 [真机试验包](../../../../work/marble-mainline/native-camera-app/marble-camera-phone-trial-arm64.tar.gz) · [包校验](../../../../work/marble-mainline/native-camera-app/marble-camera-phone-trial.log) · [RPM 安装试验](../../../../work/marble-mainline/native-camera-app/camera-userland/target-rpm-test.log)

### 真机图形和快门验收入口

真机验收包接入 R15 已用的 PAM 座席、Lipstick 直出 DSI 和 Goodix 输入。它携带从 RAM 17 同次内核归档校验的 `evdev.ko`，并包含与 QEMU 取景验证一致的 v9 Qt 视频后端。相机通过包内 `phone-trial.sh` 有界运行，记录真实前台 PID、Wayland 帧提交、Camera 授权和触摸。快门通过后，用该发行版的 Qt JPEG 解码器检查新照片，记录尺寸和 SHA-256。截断测试已验证，缺少 JPEG 结束标记的文件会被拒绝。 [真机验收包](../../../../work/marble-mainline/native-camera-app/marble-camera-phone-acceptance-arm64.tar.gz) · [主机启动、采证与回退入口](../../../../work/marble-mainline/native-camera-app/run-phone-camera-acceptance.sh) · [JPEG 解码验证](../../../../work/marble-mainline/native-camera-app/verify-jpeg-target.log)

相机桌面项需要 Sailjail 的原版 `privileged` 组。把权限试跑放到两个原版启动器的私有只读执行挂载建立之后，QEMU 的 `nosuid` 根即可正常启动相机。复验使用 QEMU 的 ext4 测试根和 RAW10 图样，在私有 Mesa 命名空间内完成预览和 `1920×1440` JPEG 保存。应用进程保持 `NoNewPrivs=1` 和 `Seccomp=2`。真机脚本在挂载前验证物理 Marble 与 RAM tmpfs。 [私有启动与拍照日志](../../../../work/marble-mainline/native-camera-app/qemu-stock-camera-ui-scoped-evidence.log) · [预览](../../../../work/marble-mainline/native-camera-app/scoped-stock-jolla-camera-preview.png) · [JPEG](../../../../work/marble-mainline/native-camera-app/scoped-stock-jolla-camera-still.jpg)

### 真机取景与 JPEG

2026-12-11，RAM 17 的实机启动 ID 为 `8cb635d4-2d64-4db0-9299-cf8a6eeea6b7`。原版 Jolla Camera 在 Sailjail 内打开后置超广角，从实体 IMX355 经 CAMSS 收到 `3280×2464` RAW10，以封印共享内存交付预览。第一次拍到的场景几乎全黑，完整 JPEG 已解码。随后用 IMX355 内部八色条做确定性对照，1080×2400 内屏截图和解码后的 1920×1440 JPEG 都检出同序八色。场景曝光、其他镜头及带音频录像仍待实测。 [真机验收](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/camera-sensor-color-bars-r3/run.log) · [八色条检测](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/camera-sensor-color-bars-r3/pixel-verification.log) · [取景截图](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/camera-sensor-color-bars-r3/preview.png) · [JPEG](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/camera-sensor-color-bars-r3/sensor-color-bars.jpg)

快门测试通过 Goodix evdev 注入，原版应用的 Wayland 日志记录了按下和松开。首次复用上次相同的 X 值时，新打开的 Qt evdev 读取器收到 X=0。更新后的探针在同一触摸报告中提交两轴值，复启 Lipstick 后用和上一轮完全相同的坐标复测，Wayland 收到约 `(543,1977)` 并保存 JPEG。主机验收入口的 `--bars` 先设置实体传感器色条，`--run` 仍使用普通取景。 [错误坐标及状态](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/camera-attempt-6/shutter.live.log) · [复测 Wayland 日志](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/camera-sensor-color-bars-r3/application.log) · [主机验收入口](../../../../work/marble-mainline/native-camera-app/run-phone-camera-acceptance.sh)

关闭相机后，探针移除临时相机设备树与 CAMCC，并核对相机设备和套接字均已消失，oFono 及 USB ECM 仍在线。常规关闭时，解绑 IMX355 会尝试从 runtime suspend 恢复镜头，MCLK 启用产生警告。将采集中的镜头保持活动直至解绑的对照组避开了该警告，MMCX 和 MXC 的电源域警告仍出现。后者来自 CAMCC 卸载时在子域仍挂接的情况下先尝试移除 TITAN_TOP。修正顺序后，真实 Linux genpd 核心的 QEMU 夹具通过了单父域、双父域和部分注册后的清理。 [退场检查](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/camera-teardown-postflight.log) · [镜头保持活动对照](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T021208-camera-app/camera-sensor-pm-teardown/provider.log) · [电源域顺序对照](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/gdsc-removal/regression.log) · [卸载顺序补丁](camera-7.2.8/0013-camera-gdsc-child-first.patch)

### RAM 18 电源域退场对照

实机启动采用了 CAMCC 卸载顺序修正。第一轮中两条 TITAN_TOP 警告消失，IMX355 从空闲状态解绑时仍记录 MCLK 警告。随后在同一 boot ID 下用临时设备树将 IMX355 接到 `TITAN_TOP_GDSC`，让驱动在恢复 MCLK 前获得电源域。连续两轮都通过内屏八色条、触摸快门、JPEG 解码和卸载核对，两类警告均为零。清理后相机节点回到禁用，临时属性、CAMCC 和 TITAN_TOP 均已移除。 [普通退场](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18/camera-bars-normal-teardown-retry/provider.log) · [第一次电源域对照](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18/camera-bars-with-sensor-domain/domain-verdict.log) · [第二次电源域对照](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18/camera-bars-with-sensor-domain-repeat/domain-verdict.log) · [清理复核](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T030430-camera-app-r18/r18-camera-domain-postflight.log)

已把同一电源域关系加入 Marble 正式设备树和 IMX355 binding。编译回读取到 `TITAN_TOP_GDSC`，相机仍默认禁用。启用节点的 schema 对照通过，删掉该属性后准确报错。R19 启动镜像已在主机核对完整 FIT、启动归档和内嵌设备树。 [设备树补丁](camera-7.2.8/0014-marble-imx355-mclk-domain.patch) · [编译与 schema 核验](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/gdsc-removal/mclk-board-kbuild.log) · [R19 镜像验收](../../../../work/marble-mainline/camera-readiness-audit/pm8008j-power/gdsc-removal/ram19-host-validation.log)

### RAM 19 普通场景拍照

R19 真机回读了启动设备树中的 `TITAN_TOP_GDSC` 关系，并确认相机在试验覆盖前处于禁用状态。关闭 IMX355 色条后，原版 Jolla Camera 两次由 Goodix 注入快门保存可完整解码的 1920×1440 JPEG。默认曝光阶段的亮度均值为 30.55，最长曝光和适度模拟增益阶段为 33.08，峰值由 207 升至 245。画面大部分像素仍偏暗，正常曝光与成像质量还有待实测。两轮退出均无 MCLK 或 TITAN_TOP 警告，清理后设备树恢复到禁用相机并保留正式电源域关系。 [真机启动](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T032513-camera-app-r19-launch.log) · [默认曝光](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T032513-camera-app-r19/camera-ordinary-scene/jpeg-luma.log) · [较长曝光](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T032513-camera-app-r19/camera-ordinary-scene-long/jpeg-luma.log) · [退场核对](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261211T032513-camera-app-r19/ordinary-camera-postflight.log)
