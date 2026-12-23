# Marble 主线与 Halium 实机验收

12 月 20 日的[现用手机](../../../../../work/marble-mainline/backlight-20261220/RESULT.md)已加入背光包，真实 MCE 尚未加载。实测[原厂 Adreno](../../../../../work/marble-mainline/adreno-20261220/RESULT.md)两种型号都有中断，[无线接收状态](../../../../../work/marble-mainline/idle-20261220/RESULT.md)轮询多次为空。另已复验[组合归档和局部回退](../../../../../work/marble-mainline/halium-loops-20261219/root-session/README.md)。见[验收清单](../../../../../work/marble-mainline/integration-20261219/MATRIX.md)。

[第 10 版实机第二阶段与 Health](../../../../../work/marble-mainline/halium-loops-20261219/RESULT.md) · [完整安装与首次任务](../../../../../work/marble-mainline/halium-loops-20261219/distribution.md) · [供体属性和归档](../../../../../work/marble-mainline/halium-loops-20261219/DONOR.md)

2026 年 12 月 20 日，原厂 init 在手机独立环境完成了同步启动脚本和 Health 分派。第 10 版三次从空白内存根安装 795 个 RPM，独立 LXC 每次实际挂载 42 项。原系统仍运行 Linux 7.2.8，启动循环未消除，试验没有更改手机槽位或完成实体回退。以下记录保留各自版本和当时状态。

[795 个 RPM 的全新安装和升级](../../../../../work/marble-mainline/empty-image-20261219/RESULT.md)在真机内存中两轮启用脚本和触发器，完成 Android 目录挂载、41 个规则覆盖和两层回退。直接降级温度包被旧脚本拒绝，40 行文件差异保留。候选没有实际启动。

[发行清单临时根复验](../../../../../work/marble-mainline/paired-trial-20261219/INSTALL.md)完成两轮 797 条记录对照及 753 条回退，末轮比对 783 个文件和链接。未执行整套脚本或生产安装。

[第 9 版配对引导与临时根](../../../../../work/marble-mainline/paired-trial-20261219/RESULT.md)在手机内存中完成 4 次挂载、执行与撤销。两份离线配对文件一致，可逐字节还原上一版。UFS 加载器固定读 A 槽，另备[独立的 USB 内存载荷](../../../../../work/marble-mainline/paired-trial-20261219/RAM.md)。未进行整机启动或实体恢复。

[第 9 版启动规则](../../../../../work/marble-mainline/init-runtime-20261219/RESULT.md)在独立 LXC 中实际挂载 41 份覆盖文件。4 次按需分派、8 次独立 Health 查询及 49 包回退通过。未切换真实服务。生产 Android 仍在等待，启动验收未通过。

[温度插件与第 8 版回退](../../../../../work/marble-mainline/power-session-20261219/RESULT.md)记录了真实单包更新。手机现有 current2 尚未激活，其余 794 条包记录不变。49 包组合在两种临时根和两套回退基线上完成复验。整机验收仍未通过。

[图库索引与缩略图修正](../../../../../work/marble-mainline/gallery-20261219/RESULT.md)在手机四个独立会话中复核 32 个模型状态，两个临时根安装并撤回修正版。原版对失效路径仍会返回旧缓存。生产桌面和应用权限未验收。

[CSD 配置与依赖](../../../../../work/marble-mainline/csd-20261219/RESULT.md)分别核对 20 项显式声明、2 项默认值与 61 个入口。三包依赖仅在手机临时数据库通过，工厂、老化和屏蔽集仍待验。

[0b 面板刷新率试验](../../../../../work/marble-mainline/display-rates-20261219/RESULT.md)在手机内存中完成 256 次模拟往返。现用连接器仍只有一个模式。11 份早期主线记录支持约 120 Hz，实际 60 Hz 和切换尚未验证。

[真实 Wayland 连接和原版计算器](../../../../../work/marble-mainline/graphics-client-20261219/RESULT.md)验证了当前 Lipstick 的协议及应用侧离屏渲染。原版计算器在私有服务中完成 6 次焦点往返，未操作真实桌面。原系统的 282 条历史 AHB 错误仍在。

[早期内核日志与亮屏时序](../../../../../work/marble-mainline/early-log-20261219/RESULT.md)复核了三次历史开机的缺段和 43 条新增 GPU 告警。两份离线引导文件一致，未引导。原有的开机后采集不能代替早期连续记录。

[看门狗与 DSME 对照](../../../../../work/marble-mainline/watchdog-20261219/RESULT.md)确认历史 Android 两次初始化成功，主线当前没有注册设备。两次单核构建在内存模型中验证恢复修正。没有启用真实看门狗。

[试验根的启动确认保护](../../../../../work/marble-mainline/confirmation-20261219/RESULT.md)加入真实的服务文件和启动链接。两轮手机副本均验证新装、升级文件替换和恢复旧文件。现用 A 槽早已标记成功，实际新槽确认和掉电回退仍未验。

[第 7 版 49 包联合回退](../../../../../work/marble-mainline/init-delivery-20261219/RESULT.md)在两个手机临时根验证了配置生成、依赖、升级及撤销。现用系统未加载新包，Boot HAL 和 IPACM 仍在重试。整机启动与分区回退仍待验。

[硬件容器启动与原厂 Health 2.1](../../../../../work/marble-mainline/init-handoff-20261219/RESULT.md)核对了 12 次独立接口返回。第 3 版 41 份启动文件两次在临时根完成回退。当前系统仍未加载候选，Boot HAL、IPACM 和健康服务的实际问题仍未关闭。

[Android 初始化与启动循环](../../../../../work/marble-mainline/android-init-20261219/RESULT.md)确认供体 bootctl 等待、Boot HAL 和 IPACM 重启及 GNSS 等待健康服务。七个候选覆盖文件只通过隔离回退，未进入当前启动。

[实机光感传递核对](../../../../../work/marble-mainline/als-binder-20261219/RESULT.md)确认句柄 51 已送达有效零照度，原版 SensorFW 在比较时跳过发布。两个 Qt 接口和 MCE 的隔离验证已完成，实际服务和背光联动仍待验。

[第 6 版组合与环境光修正](../../../../../work/marble-mainline/sensor-events-20261219/POLICY.md)已在手机两个临时根核对 48 包升级和回退。隔离 MCE 能区分空快照和真实零照度。现用服务光感时间戳仍为 0，hadk2 未上机，整机回退尚未验收。

[内存通知、真实测点延迟与 ADC 设备树](../../../../../work/marble-mainline/monitor-lifecycle-20261219/RESULT.md)分别记录了手机隔离进程和未上机的启动组合。生产服务仍未激活，热控和实际回收行为未验收。

[第 4 版手机临时根与 Type-C 电源识别](../../../../../work/marble-mainline/usb-supply-20261219/RESULT.md)已核验 48 包的升级、移除与降级。新 USB 程序未在生产系统启用，数据端口仍需实际枚举和传输验证。以下旧版记录保留原范围。

[两种卷切换故障的恢复验证](../../../../../work/marble-mainline/usb-archive-20261220/RESULT.md) · [真机 USB 模式重复项及修正对照](../../../../../work/marble-mainline/mtp-20261219/RESULT.md)

[启动失败与救援复验](../../../../../work/marble-mainline/rescue-20261219/RESULT.md) · [真机 IPHB 对照](../../../../../work/marble-mainline/heartbeat-20261219/RESULT.md)

[应用侧 GPU 修正与实机对照](../../../../../work/marble-mainline/graphics-handoff-20261219/RESULT.md)

[12 月 19 日整合验证](../../../../../work/marble-mainline/integration-20261219/RESULT.md) · [最新 25 项与 80 项逐行结果](../../../../../work/marble-mainline/integration-20261219/MATRIX.md) · [内存和温度实测](../../../../../work/marble-mainline/integration-20261219/monitor/RESULT.md)

手机仍运行 7.2.8 和音频候选 11。生产根仅增量升级内存插件 0.1-2，待正常激活。hadk2 与 47 包组合通过离线脚本事务、真机临时根文件事务及 QEMU 的 LVM2 交接，未完成整机发布验收。下方原有记录保留各自历史口径。

[当前目标与顺序](plan.md) · [19 个硬件领域](areas.tsv) · [RC1 结果](../../../../../work/marble-mainline/adaptation-rc1-20261218/RESULT.md) · [逐项记录](../../../../../work/marble-mainline/adaptation-rc1-20261218/MATRIX.md)

RC1 表示本项目的第一批适配修正。其归档只含 7 个新增包和校验清单，不能单独启动。使用国行 Redmi Note 12 Turbo、Sailfish OS 5.3.0.26、主线 7.2.8、旧 r56 模块 ABI、现有 Halium 分区文件和设备服务。保留音频候选 11。增量归档没有内核、固件正文、相机和音频载荷。

[12 月 19 日复核与构建说明](integration/README.md)提供当前内核、图形库、内存监听、联合回退和启动判据的复验命令。

## RC1 复核

在仓库根目录执行以下命令会重新读取记录，不连接手机。验证脚本针对本次编号固定的历史采集。下阶段用新的输出目录，避免覆盖验收证据。

~~~sh
PH=platforms/xiaomi/marble-sailfish/mainline/release-readiness
RC=work/marble-mainline/adaptation-rc1-20261218
python3 "$PH/als/verify-fixtures.py" "$RC/als" | cmp - "$RC/als/comparison.json"
python3 "$PH/kernel/replay-iris.py" "$RC" | cmp - "$RC/kernel/replay.json"
python3 "$PH/bundle.py" "$RC" | cmp - "$RC/bundle.sha256"
python3 "$PH/verify-rc1.py" "$RC" | cmp - "$RC/verified.json"
python3 "$PH/matrix.py" "$RC"
python3 "$PH/../parity/render-plan.py"
~~~

- 绑定到受信任设备后，使用 [next-start.sh](system/next-start.sh) 检查 7 个新增包、8 个已有包、映射 inode、活动服务和接口。默认模式如实显示待激活状态。设置 `EXPECT_LOADED=1` 后，三个服务的模块映射或温度与内存查询仍不满足时返回非零。它不重启服务，也不生成光照事件。需另测明暗变化和真实设备温控。内核日志最早时间迟于失败窗口时，不能把零条错误解释为启动通过。
- [音频只读探针](../parity/probe-preserved-audio11.sh)核对模块、参数和桌面进程。[相机运行版本探针](../camera-autofocus/probe-running-camera.sh)对比实际进程映射与磁盘文件。该探针会报告仍待激活的版本。
- [打包脚本](bundle.py)读取 [固定摘要](rc1-rpms.sha256)。[组合复核](system/bundle-check.sh)只在临时根展开和移除文件，生产根执行模拟重装、模拟移除和校验。脚本依赖已验证的设备传输层传入 PROBE 归档路径。
- [原版内核模块复现](kernel/build-r56-iris.sh)沿用 7.2.8、LLVM 19、原发布路径和同版 Module.symvers。先在空工作目录用 [build-iris.sh](kernel/build-iris.sh) 生成 release.ko，准备好与设备匹配的内核源、配置和发布归档。单独构建有缺少完整 vmlinux.o 的警告，原始模块必须与发行文件完全相同。未将此处的测试模块收入 RPM。

## 构建与试验边界

- [单任务与低负载执行记录](../../../../../work/marble-mainline/serial-build-policy-20261219/README.md)列出了限速的手机编译入口、已串行化的 17 个辅助程序及其核对方法。4 个固定摘要的内核阶段只用临时副本，不直接执行原始并行脚本。

- SSU 和固件包见 [hadk-audit/packages](../hadk-audit/packages)。检查固件摘要和现用预留区尺寸，固件始终留在原厂路径。
- [MCE](mce/marble-mempsi.c) 和 [DSME](thermal/marble-thermal.c) 分别使用 [MCE 1.122.7](https://github.com/sailfishos/mce/tree/1.122.7)、[DSME 0.84.9](https://github.com/sailfishos/dsme/tree/0.84.9) 和 [libdsme 0.67.0](https://github.com/sailfishos/libdsme/tree/0.67.0) 接口。在 [SDK](system/sdk.sh) 构建，于 [隔离根](system/private-sfos.sh) 用实机相同版本的二进制和私有总线回放。MCE 按 [Linux PSI](https://docs.kernel.org/accounting/psi.html) 注册两个短时窗口，结合可用内存、持续时间及回差判级。DSME 仅读取 CPU 和电池，不配置发热关机阈值。内置模块清单取自同哈希 startup.so，顺序保持不变，新增观察器放在最后的总线连接模块之前。既有服务升级后应重新核验接口与模块清单。
- [光感通道](als/fix-channel.py)基于 SensorFW 0.15.3 源码 d4a92ec2ece63b583154adb292cb378e443baf45。[原始通道](https://github.com/sailfishos/sensorfw/blob/0.15.3/sensors/alssensor/alssensor.cpp)初值和实测零值会发生混淆。保留原事件时间与数值，锁内更新缓存，锁外通知。只在 sensorfwd 服务内覆盖插件。隔离测试使用仿真 sysfs 输入，不作为 HIDL 实测。[芯片直读](als/ssc-lux.c)使用 libssc 256552587dfb0653a7cddec6145826533d42b26e 的独立客户端，不重新初始化 Android HAL。
- [Iris 插件修正](video/enable-probe.py)按摘要固定 [gst-plugins-good 1.28.6](https://gstreamer.freedesktop.org/src/gst-plugins-good/)。[V4L2 硬件往返](video/roundtrip.sh)和 [GStreamer 回归](video/gst-private.sh)均先运行 [设备检查](video/check.sh)。播放器只使用自制的无声方格文件，测试范围包括 [playbin](https://gstreamer.freedesktop.org/documentation/playback/playbin.html)、playbin3 和 QtMultimedia。事件顺序参照 [Linux 有状态解码接口](https://docs.kernel.org/userspace-api/media/v4l/dev-decoder.html)。[图库配置](video/jolla-gallery.profile)按 [Sailjail 的应用配置机制](https://github.com/sailfishos/sailjail/blob/1.2.0/daemon/sailjailclient.c)添加独立的插件搜索路径，保留系统插件与权限。诊断脚本 [trace-iris.sh](video/trace-iris.sh)仅用于单次受控的合成流诊断，短暂打开内核 HFI 日志并恢复。普通检查无需启用。
- 完整原始采集和本机专用脚本见 [构建与运行目录](../../../../../work/marble-mainline/adaptation-rc1-20261218/)。本机专用路径和早期版本安装记录用于核对变更来源，不能直接套在另一设备上。

## 回退

生产系统已核对整组卸载依赖。若仅需恢复图库的默认插件选择，可只移除 `adaptation-marble-gallery-iris`，在下一次正常启动图库时生效。其余包不依赖这个选择。完整回退先核对 [rc1-rpms.sha256](rc1-rpms.sha256) 中版本和所有权，并模拟一次性移除这七项。固件路径包依赖原机 vendor 文件，只移除它自身的链接。服务已经加载时，删除磁盘文件不会卸载内存中的旧映射。

实机事务脚本默认检查。需要恢复第 2 版 Iris 之前的部署时，按 [视频插件升级](video/upgrade.sh)、[光感](als/channel-tx.sh)、[温度、内存和视频初版](system/transaction.sh)、[硬件与固件路径](system/apply-inventory.sh) 的逆序回退流程，分别使用各自的原归档。视频脚本的 remove 模式会回到插件第 1 版。各阶段都先核对摘要和包依赖。没有在生产系统实际执行整组移除。保留 B 槽、原启动链、SSH 和网络，重启及刷写仍按用户授权处理。
