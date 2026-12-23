# Redmi Note 12 Turbo 完整适配与发布验收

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

[空根与启动配置](../../../../../work/marble-mainline/standalone-20261219/RESULT.md) · [48 包整合](../../../../../work/marble-mainline/combined-20261219/RESULT.md) · [发布包核验](../../../../../work/marble-mainline/signatures-20261219/RESULT.md) · [内核复现与中断范围](../../../../../work/marble-mainline/clean-kernel-20261219/RESULT.md)

最新实机只读核验仍为原内核，MCE 接管 Goodix 唤醒，尚无真实深睡证据。两套空根安装记录一致，文件校验和完整启动仍有缺口。Mac 构建实例保持关闭。[轻量复核](integration/replay-layout.sh)不恢复编译。以下早期 47 包记录保留其当时范围。

[两种卷切换故障的恢复验证](../../../../../work/marble-mainline/usb-archive-20261220/RESULT.md) · [真机 USB 模式重复项及修正对照](../../../../../work/marble-mainline/mtp-20261219/RESULT.md)

[12 月 19 日整合验证](../../../../../work/marble-mainline/integration-20261219/RESULT.md) · [最新 25 项与 80 项逐行结果](../../../../../work/marble-mainline/integration-20261219/MATRIX.md) · [内存和温度实测](../../../../../work/marble-mainline/integration-20261219/monitor/RESULT.md)

手机仍运行 7.2.8 和音频候选 11。生产根仅增量升级内存插件 0.1-2，待正常激活。hadk2 与 47 包组合通过离线脚本事务、真机临时根文件事务及 QEMU 的 LVM2 交接，未完成整机发布验收。下方原有记录保留各自历史口径。

目标为在 marble 上交付可重复构建、安装、使用并回退的主线内核与 Halium Sailfish OS。以当前真机 5.3.0.26、Linux 7.2.8 的[首轮核查](../../../../../work/marble-mainline/hadk-after11-20261218/RESULT.md)为对照。每次变更注明版本、启动编号、证据、撤销路径和未测项。

[官方 HADK 的 25 条检查](https://hadk.sailfishos.org/ha-checklist/)和[硬件指南](https://docs.sailfishos.org/Develop/HW_Adaptation/)分别记录。后者有 19 条，内核单列后其余 18 个硬件领域保留振动器和触觉反馈各自的验收条件。[项目计划](../../../../../docs/marble-v9-parity-plan.md)按 18 类组织 80 项，另含输入法、设备锁、应用、升级等要求。[领域映射](areas.tsv)补入热点、独立指示灯、FM 等差异。条目有交叉，分别验收，不合计百分比。

| 阶段 | 落地顺序 | 通过条件 |
|---|---|---|
| 1 当前系统 | 核对基线与恢复手段，补齐 SSU 和 Iris，验证 MCE、DSME、环境光 | 原厂固件可定位且由驱动实装，温度与内核一致，内存等级可变可恢复，亮暗和距离结果与系统策略一致 |
| 2 内核与电源 | 恢复完整补丁和模块来源，处理 ADC、看门狗、内核配置、编解码、图形启动和深睡 | 干净构建匹配镜像及全部模块，逐项解释警告。通过受控启动、挂起、RTC、恢复、温控和异常日志复核。保留原启动路径和 B 槽 |
| 3 交互与多媒体 | 相机对焦和录像、按键、屏幕、传感器、触感、输入法、指纹与应用 | 按项目表分别取得物理操作、系统响应和可见结果。音频沿用候选 11，未获同意不播放或录制 |
| 4 通信和外设 | WLAN、热点、蜂窝、蓝牙、定位、NFC、USB、FM、指示灯与隔离项 | 数据双向可用，恢复及权限边界有效。通话、短信、指纹等需相应条件和授权。缺硬件须列型号和证据 |
| 5 分发与复验 | 核对包归属和差异、libhybris 调用链、硬件配置、软件源、干净安装、升级和回退 | 同一发行构建具备完整安装清单和可复演证据，所有适用条目通过；保留未测和风险即不宣称整机通过 |

## 验收规则

- 单独记录离线编译、模拟事务、隔离运行、安装、激活和实机行为。旧启动中的结果只作对照。进程存在、RPM 校验和库加载各自只能证明对应步骤。
- 每次安装先验机、验包和验证撤销路径，安装后复核文件、运行状态、系统服务、文件系统与音频指纹。未经用户同意不重启、不刷写、不主动试音或录音。保持现用相机会话和已隔离的红外路径。
- 记录可重复的正反例及恢复。不得用固定数值替代真实测量，不将未能读取传感器处理为正常。不修改官方检查器。必须保留不适用或替代实现的证据。
- 只有全部适用项具备本次发行的实机结果，且没有未解释的严重故障，才可标记完成。发布自检不代表 Jolla 认证。

## 12 月 20 日后续实测与离线检查

[板级 FDT 和配套传输文件](../../../../../work/marble-mainline/hadk2-fit-refresh-20261220/RESULT.md)已保留 4,570 个原有属性，拒绝了错误基础树。两次封装及反向还原匹配。实机当前运行主线 7.2.8。尚未启动 7.2.8-marble-hadk2，未刷写或改槽位。

[七文件旧样本的中断处理](../../../../../work/marble-mainline/android-init-20261219/recovery/RESULT.md)已清除之前一次失败试装的残留，并改用独立挂载空间。[原始内核记录](../../../../../work/marble-mainline/kernel-power-20261219/hadk2-offline-gate.json)和[第 10 版整合记录](../../../../../work/marble-mainline/halium-loops-20261219/hadk2-halium-staging-gate.json)属于历史证据复核。生产 Android 启动阻塞仍未解决。

[完整 ConnMan](../../../../../work/marble-mainline/connmand-20261220/RESULT.md)和[HTTP/1 会话](../../../../../work/marble-mainline/http-session-20261220/RESULT.md)已在实机私有网络验证。生产网络服务未切换，外部 VPN、TLS 协商及真实桌面应用恢复尚未验证。
