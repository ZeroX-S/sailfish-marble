# Marble 板级包整合复验

12 月 20 日的[现用手机](../../../../../../work/marble-mainline/backlight-20261220/RESULT.md)已加入背光包，真实 MCE 尚未加载。实测[原厂 Adreno](../../../../../../work/marble-mainline/adreno-20261220/RESULT.md)两种型号都有中断，[无线接收状态](../../../../../../work/marble-mainline/idle-20261220/RESULT.md)轮询多次为空。另已复验[组合归档和局部回退](../../../../../../work/marble-mainline/halium-loops-20261219/root-session/README.md)。见[验收清单](../../../../../../work/marble-mainline/integration-20261219/MATRIX.md)。

[第 10 版实机第二阶段与 Health](../../../../../../work/marble-mainline/halium-loops-20261219/RESULT.md) · [完整安装与首次任务](../../../../../../work/marble-mainline/halium-loops-20261219/distribution.md) · [供体属性和归档](../../../../../../work/marble-mainline/halium-loops-20261219/DONOR.md)

2026 年 12 月 20 日，原厂 init 在手机独立环境完成了同步启动脚本和 Health 分派。第 10 版三次从空白内存根安装 795 个 RPM，独立 LXC 每次实际挂载 42 项。原系统仍运行 Linux 7.2.8，启动循环未消除，试验没有更改手机槽位或完成实体回退。以下记录保留各自版本和当时状态。

[795 个 RPM 的全新安装和升级](../../../../../../work/marble-mainline/empty-image-20261219/RESULT.md)在真机内存中两轮启用脚本和触发器，完成 Android 目录挂载、41 个规则覆盖和两层回退。直接降级温度包被旧脚本拒绝，40 行文件差异保留。候选没有实际启动。

[发行清单临时根复验](../../../../../../work/marble-mainline/paired-trial-20261219/INSTALL.md)完成两轮 797 条记录对照及 753 条回退，末轮比对 783 个文件和链接。未执行整套脚本或生产安装。

[第 9 版配对引导与临时根](../../../../../../work/marble-mainline/paired-trial-20261219/RESULT.md)在手机内存中完成 4 次挂载、执行与撤销。两份离线配对文件一致，可逐字节还原上一版。UFS 加载器固定读 A 槽，另备[独立的 USB 内存载荷](../../../../../../work/marble-mainline/paired-trial-20261219/RAM.md)。未进行整机启动或实体恢复。

[第 9 版启动规则](../../../../../../work/marble-mainline/init-runtime-20261219/RESULT.md)在独立 LXC 中实际挂载 41 份覆盖文件。4 次按需分派、8 次独立 Health 查询及 49 包回退通过。未切换真实服务。生产 Android 仍在等待，启动验收未通过。

[温度插件与第 8 版回退](../../../../../../work/marble-mainline/power-session-20261219/RESULT.md)记录了真实单包更新。手机现有 current2 尚未激活，其余 794 条包记录不变。49 包组合在两种临时根和两套回退基线上完成复验。整机验收仍未通过。

[图库索引与缩略图修正](../../../../../../work/marble-mainline/gallery-20261219/RESULT.md)在手机四个独立会话中复核 32 个模型状态，两个临时根安装并撤回修正版。原版对失效路径仍会返回旧缓存。生产桌面和应用权限未验收。

[CSD 配置与依赖](../../../../../../work/marble-mainline/csd-20261219/RESULT.md)分别核对 20 项显式声明、2 项默认值与 61 个入口。三包依赖仅在手机临时数据库通过，工厂、老化和屏蔽集仍待验。

[0b 面板刷新率试验](../../../../../../work/marble-mainline/display-rates-20261219/RESULT.md)在手机内存中完成 256 次模拟往返。现用连接器仍只有一个模式。11 份早期主线记录支持约 120 Hz，实际 60 Hz 和切换尚未验证。

[真实 Wayland 连接和原版计算器](../../../../../../work/marble-mainline/graphics-client-20261219/RESULT.md)验证了当前 Lipstick 的协议及应用侧离屏渲染。原版计算器在私有服务中完成 6 次焦点往返，未操作真实桌面。原系统的 282 条历史 AHB 错误仍在。

[早期内核日志与亮屏时序](../../../../../../work/marble-mainline/early-log-20261219/RESULT.md)复核了三次历史开机的缺段和 43 条新增 GPU 告警。两份离线引导文件一致，未引导。原有的开机后采集不能代替早期连续记录。

[看门狗与 DSME 对照](../../../../../../work/marble-mainline/watchdog-20261219/RESULT.md)确认历史 Android 两次初始化成功，主线当前没有注册设备。两次单核构建在内存模型中验证恢复修正。没有启用真实看门狗。

[试验根的启动确认保护](../../../../../../work/marble-mainline/confirmation-20261219/RESULT.md)加入真实的服务文件和启动链接。两轮手机副本均验证新装、升级文件替换和恢复旧文件。现用 A 槽早已标记成功，实际新槽确认和掉电回退仍未验。

[第 7 版 49 包联合回退](../../../../../../work/marble-mainline/init-delivery-20261219/RESULT.md)在两个手机临时根验证了配置生成、依赖、升级及撤销。现用系统未加载新包，Boot HAL 和 IPACM 仍在重试。整机启动与分区回退仍待验。

[第 6 版组合与环境光修正](../../../../../../work/marble-mainline/sensor-events-20261219/POLICY.md)已在手机两个临时根核对 48 包升级和回退。隔离 MCE 能区分空快照和真实零照度。现用服务光感时间戳仍为 0，hadk2 未上机，整机回退尚未验收。

[第三版 48 包整合](combined/README.md) · [发布源与签名](signatures/README.md) · [从空目录安装](standalone/README.md) · [内核重建差异](../../../../../../work/marble-mainline/clean-kernel-20261219/RESULT.md)

[单任务与资源限制](../../../../../../work/marble-mainline/serial-build-policy-20261219/README.md) · [光感策略及 48 包回退流程](../als/events/README.md)

最新的小型本地复核入口为 [replay-layout.sh](replay-layout.sh)。它只读取软件包头、少量目标文件、事务记录和测试配置。完整 replay.sh 还会重新读取较大的内核归档、RPM 和测试盘。当前不重启构建实例。下文的 47 包指第二版。

[卷切换与虚拟 USB 救援](../kernel/rescue/README.md)和[真机 USB 模式列表](../mtp/README.md)的本地复核已并入 replay.sh。生产系统未启用新的 USB 程序。

[启动失败与救援复验](../../../../../../work/marble-mainline/rescue-20261219/RESULT.md) · [真机 IPHB 对照](../../../../../../work/marble-mainline/heartbeat-20261219/RESULT.md)

[应用侧 GPU 修正与实机对照](../../../../../../work/marble-mainline/graphics-handoff-20261219/RESULT.md)

[验收结果](../../../../../../work/marble-mainline/integration-20261219/RESULT.md) · [HADK 和项目逐行表](../../../../../../work/marble-mainline/integration-20261219/MATRIX.md) · [内存与温度对照](../../../../../../work/marble-mainline/integration-20261219/monitor/RESULT.md) · [实验启动路径](../../../../../../work/marble-mainline/boot-candidate-20261219/RESULT.md)

## 只读复核

在项目根目录运行以下命令。要求 Python 3.11 或更高版本、完整本机证据树与本机已核对的原厂 DTBO。不会联系手机、联网、启动虚拟机、改变根文件系统或写入槽位。work 下的归档没有加入 Git。

~~~sh
R=platforms/xiaomi/marble-sailfish/mainline/release-readiness
W=work/marble-mainline
E=$W/integration-20261219
bash "$R/integration/replay.sh"
~~~

需要重新渲染本轮表格时，在验证后执行以下命令。矩阵继承已经归档的第一轮逐项记录并在有新证据的行上更新。旧清单与新结果分开保存。

~~~sh
python3 -B "$R/integration/matrix.py" "$E"
python3 -B "$R/../parity/render-plan.py"
python3 -B "$R/integration/check-matrix.py" "$E"
~~~

- [第一轮复核](verify.py)核对模块归档、RTC 以外的电源接口、原包及候选、受控图形试验、部署与回退的文件差异、FIT 读取范围和虚拟系统启动。
- [补充复核](latest.py)使用 [内存证据检查器](monitor/verify.py)，验证 PSI 旧版与新版的直接返回值、进程能力、模块映射、两个监听器、13 个温区的有效性及手机安装前后差异。它也会验证第二轮完整事务、可选 EGL 路径包及最新两次虚拟启动。结果明确保留了生产激活、桌面及真实启动尚未验收的状态。
- 跨平台传输始终保留 Linux 归档。完整内核树中的 xt_TCPMSS 与 xt_tcpmss 在非大小写敏感卷上会冲突。[读取脚本](../kernel/rebuild/read-transfer.py)只提取必要的测试文件并核对其他归档项。

## 构建与试验顺序

| 阶段 | 输入、实现与验收 |
|---|---|
| 1. 内核 | 经 [hadk1](../kernel/rebuild/assemble.sh) 核验的工作树及模块源码快照。用[独立输出](../kernel/power-abi/rebuild.sh)重编 hadk2，限制配置差异，验证 depmod 与 CRC。运行[唤醒锁对照](../kernel/power-abi/mce-guest.sh)及[打包](../kernel/power-abi/package.sh)。[收集器](../kernel/power-abi/collect.sh)需要本机的 K、Z、W、R、P、FIT 变量和现有已验证构建根 |
| 2. 图形 | [发行输入](../hybris/full/stock.lock)、[临时工具](../hybris/full/tools.sh)、[完整编译](../hybris/full/build.sh)、[对比](../hybris/full/abi.py)与[打包](../hybris/full/package.py)。重复编译和打包后使用 [bundle.py](../hybris/full/bundle.py)。分离的 EGL 子驱动链接包另做[私有测试](../hybris/full/egl-private.sh) |
| 3. 板级 | [原包匹配](../board-packages/register.py)按当前基线的不可变头和整体 SHA-256 定位输入。[输入校验](../board-packages/inputs.sh)及[载荷修复](../board-packages/prepare.py)依赖 Linux 上的完整 release-tree、root-candidate、静态差异与 40 个原包。MARBLE_BOARD_ABI=hadk2、MARBLE_BOARD_REV=2 对应[显示修正版](../board-packages/display.sha256)。[双构建](../board-packages/twice.sh)逐一比较 RPM 和 spec |
| 4. 修正插件 | [SDK 环境](../system/sdk.sh)编译 MCE 和 DSME，[重打包](monitor/repack.sh)分别绑定现用 0.1-19 和 0.1-19.hadk2.2。只向整合包中替换[新版和回退包](monitor/refresh.py)，不重复使用过期的手机清单 |
| 5. 系统根 | [仓库补充包校验](collect-extra.py)、[原厂固件](firmware.sh)、[基础根](stage-root.sh)及[旧版模块](stage-old.sh)。在构建机的专用工作目录执行[隔离运行器](run-guest.sh)。模式顺序为 prepare、install、undo、legacy、upgrade、downgrade。脚本只接受受控环境，在预先准备的临时根中[执行事务](guest.sh)，按[声明范围](manifest.py)对比并[回退缓存](reconcile.py)。不能用于运行中的手机 |
| 6. 启动 | [候选生成](../kernel/transport/capsule.py)只读取本地文件，没有设备写入路径。使用[虚拟机专用根](../kernel/transport/export-guest.sh)和[QEMU 执行器](../kernel/transport/virt.py)，验证错误分区名被拒绝、正常根卷两次启动、MCE 监听器就绪。没有传入主机块设备 |

可对现成的虚拟机专用根重新执行测试。目录名必须是新的，本机约需额外 3 GiB 临时空间。QEMU 使用 HVF 和临时磁盘，完成后清理测试盘。原卷仅作为制备实例的只读数据源。

~~~sh
Y=$W/boot-candidate-20261219
python3 -B "$R/kernel/transport/virt.py" "$Y/revision2" "rerun-$(date +%Y%m%d-%H%M%S)"
~~~

## 真机操作边界

真机命令经已绑定设备的 SSH 包装器执行，每次校验机型、系统和启动编号。[整组临时根](../board-packages/phone-trial.sh)、[图形私有试验](../hybris/full/phone.sh)、[观测插件](monitor/phone.sh)都要求传输层传入固定摘要的 PROBE。观测脚本只向测试进程暴露必要只读温度节点和按描述符释放的 PSI 监听器。没有产生内存压力，不连接在用电源服务，不接触传感器、媒体和录音设备。

[内存包事务](monitor/update.sh)只操作一个未加载模块，默认 check。已装版本按 [next-start.sh](../system/next-start.sh) 查询，待激活会记录状态。需要在授权启动后以 EXPECT_LOADED=1 再做严格验收。旧 RC1 的归档和撤销脚本仍对应当时的内存包 0.1-1，不能直接对 0.1-2 执行原整组撤销。整个项目没有为新内核发出真机启动或安装指令。

[全部受控试验和真实系统的差异](../../../../../../work/marble-mainline/integration-20261219/RESULT.md)包括历史签名密钥缺失、开发者模式包头不同、指纹服务身份映射、未实测的重启与真实槽位恢复。不得把离线根、启动实验文件或配套厂商文件作为公开发行包。

## 新引导候选的早期日志

[日志读取器](early-log/README.md)的静态程序只放在新的离线初始内存盘中，配套收集和核对脚本单独要求 hadk2、更新的启动编号、服务状态和无缺口的日志序号。现用 7.2.8 的普通启动判据保持独立。两者均不能证明完成实体回退。

## 普通启动的判据

[两轮进程对照](../../../../../../work/marble-mainline/init-delivery-20261219/verified-progress.json)与[当前组合判定](../../../../../../work/marble-mainline/integration-20261219/boot-readiness-progress.json)显示容器仍在等待。进程树与固件阶段的证据必需。旧版[合并启动检查](../../../../../../work/marble-mainline/integration-20261219/boot-readiness-android.json)和[原六项检查](../../../../../../work/marble-mainline/integration-20261219/boot-readiness.json)都是未通过记录。程序只接受新启动编号，不能将重复读同一个设备当作正常重启。输入为同一启动的 7 个输出。[容器状态](android-init/boot-health.sh)的第七份记录保存为 post-android-progress.log，需在其他诊断结束后单独采集。脚本读取属性和日志汇总，要求时间窗口完整、启动编号和宿主进程一致。其余六份记录沿用原流程。使用与当前设备身份匹配的 SSH 包装器分别运行 [现用状态](../system/current.sh)、[设备启动](read-boundary.sh)、[音频只读探针](../../parity/probe-preserved-audio11.sh)、[相机运行库](../../camera-autofocus/probe-running-camera.sh)、[服务状态](../system/next-start.sh)和 [KGSL 记录](gpu-events.sh)。保留在新目录，以 post- 开头及原文件去除 .sh 后的名称加 .log 保存，read-boundary.sh 对应 post-boot-boundary.log。验证命令如下。

~~~sh
python3 -B "$R/integration/check-boot.py" "$RUN" --previous "$OLD_BOOT_ID"
~~~

退出 0 仅说明这一组启动条件成立。1 表示证据不满足，2 表示输入缺失或混用了多次启动。必须在装入当前正式内核的普通启动中使用。真实触控、录制、音频播放、休眠、指纹、关机闹钟和其他功能需要单独的条件及授权。
