# Marble 日常可用性与 V9 功能对照

> **2026-12-20 · Wave 13A v6 更新**  
> 生产组合为 Sailfish OS 5.3.0.26 LVM2、Linux 7.2.8、Halium 12.1。805 条 RPM 记录，系统和用户失败单元均为 0，音频候选 11 保留，USB 默认 ask。Pinyin v4、图库缩略图修正与 QMF 空账户处理已部署。v6 收录 800 个匹配安装包。DSME 表面温度仍为 -9999。[Wave 13A 验收](../work/marble-mainline/wave13a-polish-report.md) · [v6 发布与验收](../work/marble-mainline/release-official-lvm2-v6-20261220/README-FLASH-AND-VERIFY.md)

2026-12-20 更新，共 80 项验收，覆盖 18 类功能。每项由真实使用结果决定是否通过。

## 当前状态

- [B20] 新启动编号 361a4524-f25c-4ebe-bd66-08807873c80c，实机仍为 Linux 7.2.8。启动检查通过 14/17，内核最早日志缺失、31 次 GPU AHB 错误和 Android 数据阶段阻塞仍在 [B20-GATE]、[B20-INIT]。hadk2 未在手机启动。
- 桌面已加载新版 libhybris 和 Qt 光感插件 [B20-MAPS]，五个监控进程、IMS 事件脚本与相机 HAL 15 生效 [B20-WATCH]、[B20-IMS]、[B20-CAM]。电池和核心温度有效，表面估温仍为 -9999 [B20-TEMP]。音频固定 11 [B20-AUDIO]。
- [K20] 笔画和编辑器切换修正已在实机临时根通过两次第 2 版到第 4 版再回退的试验 [K20-A]、[K20-B]。Wave 13A 将生产键盘升级到第 4 版。实机通过已装 QML 复验，桌面实体触控仍待验证。
- [B20-USB] 工作区归档后两个虚拟盘的回退摘要仍可核对，原始串口日志已缺失。

## 此前各轮记录

- [FIT20] 现用主线为 7.2.8，hadk2 仅离线验证。两次生成和撤销保持 4,570 个原属性及全部 19 个早期模块 [FIT20-READ]。错误基础树已隔离。
- [INIT-UNDO] 之前一次失败试装留下的挂载已清理。新测试的中断和正常撤包均无残留 [INIT-UNDO-LOG]、[INIT-UNDO-AFTER]。
- [CM20] 完整修正版在隔离网络通过 10 轮，已复核 /73 [CM20-73]。应用另有 4 次 8 MiB 读取 [CM20-HTTP]。生产服务未替换 [CM20-POST]。
- [BT20] 现用手机通过 BT-01。两次显式停止和一次客户端退出均恢复原开关与配对标志 [BT20-CHECK]、[BT20-END]。未进行配对、传文件或蓝牙音频测试。
- [WG20] 原版双栈导致隔离 ConnMan 退出 [WG20-FAIL]。修正包两次双栈连接、应用解析、传输及临时根回退通过 [WG20-A]、[WG20-B]。早期 DNS 清理补丁当时只通过手机回调测试 [WG20-DNS]。现用网络未切换 [WG20-POST]。
- [D20] 手机已装背光修正，包头从 799 增至 800 [D20-PKG]。四次隔离唤醒通过 [D20-TEMP]、[D20-READ]。真实 MCE 仍用旧模块，亮度偏好 95，系统失败服务 0，音频 11 保持原样 [D20-LIVE]、[D20-END]。
- [G20] 新构建写入原厂 GPU 型号 Adreno725v1。同机临时切回正确型号后 AHB 中断依然出现，两个尺寸均能复现 [G20-CHECK]。未改变手机内核、原厂驱动或桌面。
- [I20] 熄屏时 1,479 次无线接收状态轮询有 1,459 次无描述符 [I20-RING]。内核候选已在手机用户态回放 [I20-ARM]，未加载。深睡及功耗仍待实测。
- [R20] 私有系统根归档已逐项读回 37,236 条 [R20-READ]。184 个启动相关路径在本机 ext4 撤销后测试盘摘要一致 [R20-FS]，未执行手机安装或分区恢复。
- [S210] 手机正在运行原版 7.2.8。Android 的 post-data 仍阻塞，背光包安装前后都见 bootctl 等待 [S210-LIVE]、[D20-HAL]。私有第二阶段 init 已实际处理 Health 请求 [S210-RUN]，原声明的失败可复现 [S210-STOCK]。
- [S210-DIST] 第 10 版有三次完整内存根安装，两个首次启动任务对照和两轮启动策略版本切换 [S210-TX]、[S210-LOG]。USB 候选已反向重建 [S210-USB]，没有实体引导。原系统和音频候选 11 未变 [S210-END]。
- [S210-DONOR] 手机 Android 目录中 6,700 个文件内容与参考一致，链接所属组和扩展属性有差异。新私有安装归档保留原始信息 [S210-META]，未部署。
- [SUP19] 五个服务监控脚本的优化包已安装。22 秒同机对照中，旧脚本及子进程约用 880 毫秒 CPU 时间，新程序约 25 毫秒 [SUP19-CPU]。实际仍运行旧脚本 [SUP19-END]，尚无续航结论。
- [QALS] 背光包安装前，默认 Qt 插件已在手机安装。两个新进程均收到同一事件的照度和暗光等级 [QALS-ON]、[QALS-REP]。亮屏时背光预写失败已定位 [QALS-PANEL]，修正已安装，效果仅在独立环境通过 [QALS-SIM]、[QALS-TX]。手机仍使用旧 MCE 和桌面插件 [QALS-END]。
- [NOW19] 记录此前的增量更新。[NOW19-STATE] 当时记录 798 条 RPM，音频保留候选 11。新进程 libhybris 独立加载 21/21，桌面仍为原映射。原厂驱动 AHB 错误仍在。系统未安装 Mesa。
- 已启用修正后的 SensorFW 和环境光能力声明。三轮锁屏亮灭收到了带新时间戳的 0 lux，非零光照和距离遮挡待验。已修好 UDisks2 链接。IMS 仍运行旧轮询器。见 [NOW19-LCK]、[NOW19-ALS]、[NOW19-MTP] 和 [NOW19-IMS]。
- [NOW19-REV] 复核本轮十个包在实机内存根内的撤销。下列各次发行候选、隔离测试和旧系统清单按当时状态记录。

## 分阶段记录

- [完整适配目标与五阶段验收](../platforms/xiaomi/marble-sailfish/mainline/release-readiness/plan.md)按官方指南单列内核并覆盖另 18 个硬件领域、HADK 清单 25 项以及项目 18 类 80 项。见[最新验收明细](../work/marble-mainline/integration-20261219/MATRIX.md)。
- [FULL9] 真机两轮从空根安装 795 个 RPM，开启脚本和触发器。升级与撤销见 [FULL9-FIRST]、[FULL9-REPEAT]。40 行差异见 [FULL9-DELTA]。USB 第二阶段已修正临时根检查 [FULL9-USB]，未实际引导。生产系统保持原样 [FULL9-END]。
- [RPM9] 先前两次私有 RPM 事务均得到 797 条记录，见 [RPM9-RUN]、[RPM9-CHECK]。末次核对 783 个文件和链接的恢复见 [RPM9-UNDO]。手机现有包未改动 [RPM9-END]。该试验关闭了安装脚本，后续完整安装单列。
- [PAIR9] 第 9 版 UFS 引导只面向 A 槽布局。[RAM9] 单独封装到内存，离线复核见 [RAM9-CHECK]。实际仍加载旧图形库 [RAM9-GL]，Android 仍等待 [RAM9-JOBS]。两套离线文件相同，反向还原见 [PAIR9-FIT]、[PAIR9-REV]。真机临时根执行与撤销见 [PAIR9-EXEC]、[PAIR9-CHECK]。795 个 RPM 和独立配置见 [PAIR9-ROOT]、[PAIR9-PROFILE]。未安装整套系统或验证实体回退。
- [LAUNCH9] 真机 LXC 的 41 个挂载和原厂 Health 分派见 [LAUNCH9-VIEW]、[LAUNCH9-API] 和 [LAUNCH9-CHECK]。第 9 版选择与回退见 [LAUNCH9-UNIT] 和 [LAUNCH9-PKG]。原有 Android 启动仍在等待 [LAUNCH9-AFTER]。
- [TEMP8] 对比了原版超时 [TEMP8-BEFORE] 和包内修正版 [TEMP8-AFTER]。手机已更新至 current2 [TEMP8-DISK]，另 794 条记录未变。两次回退分别见 [TEMP8-PAIR] 和 [TEMP8-CHECK]。生产服务仍待激活 [TEMP8-END]。
- [CSD19] 配置对照见 [CSD19-HW] 和 [CSD19-TEST]。手机临时库中三包依赖通过 [CSD19-TRIAL]，82 个证据反例均被拒绝 [CSD19-CHECK]。未安装或执行 CSD [CSD19-END]。
- [GAL19] 中原版与两个独立 RPM 的对照见 [GAL19-ORIG]、[GAL19-FIX]、[GAL19-AGAIN] 和 [GAL19-ROLL]。四轮查询及缩略图像素复核见 [GAL19-CHECK] 和 [GAL19-PIX]。现用系统保持原版 [GAL19-END]。
- [HZ19] 的 0b 双模式开关默认关闭。早期 11 次启动的同步信号见 [HZ19-TE]，现用单模式见 [HZ19-LIVE]。临时树与模拟故障恢复通过 [HZ19-DT]、[HZ19-RUN]。当前未换内核 [HZ19-END]。
- [WL19] 当前 Lipstick 连接见 [WL19-CTRL] 和 [WL19-GL]。原版计算器的私有应用卡片与 6 次焦点恢复见 [WL19-CALC]、[WL19-COVER]。原厂桌面仍在运行，历史错误未增加 [WL19-END]。未验真实任务切换与正常 Sailjail 启动。
- [KMSG19] 最近三次保留的内核日志都从约 8 秒起，见 [KMSG19-LOG]。手机副本已验证普通和充电配置 [KMSG19-POWER]，两份新镜像一致 [KMSG19-ARCH]，逆向重建与上一版完全一致 [KMSG19-UNDO]。尚未开机。后续 9 个亮屏区间中的 5 个有新增 AHB 日志，见 [KMSG19-GPU] 和 [KMSG19-RAW]。
- [WDT19] 历史 Android 记录显示 Gunyah 看门狗曾成功初始化，见 [WDT19-BOARD]。主线没有已注册设备，见 [WDT19-LIVE] 和 [WDT19-OWNER]。两次单核构建共 768 个模拟恢复周期无漏喂，见 [WDT19-MODEL]。未实测看门狗。
- [HOLD19] 实机约 50.6 秒已报告 A 槽原本成功，见 [HOLD19-STATE]。两轮隔离验证见 [HOLD19-NATIVE]。计入已有的真实启用链接后，临时根的 34 步异常恢复见 [HOLD19-LAYOUT]。未触发真实槽位切换。
- [INIT19-JOBS] 修正 Android ps 把等待脚本显示为 sh 造成的漏报。两轮都看到启动标记未清除，普通启动仍未通过，见 [INIT19-READY]。
- [PKG19] 已按实机启动器归属 [PKG19-HOST] 校验 41 份候选规则 [PKG19-TRIAL]。第 7 版 49 包在两个临时根完成安装和回退，见 [PKG19-RPM]、[PKG19-49]。现用系统仍在重试，见 [PKG19-END]。
- [HWAPI19] 原厂 Health 2.1 在独立 Binder 中通过 12 次电池数据对照，见 [HWAPI19-HAL]。两个版本的启动规则和 41 个候选文件的临时回退见 [HWAPI19-CLASS]、[HWAPI19-RADIO]。真实系统仍未加载候选，见 [HWAPI19-END]。
- [INIT19] 现有 Android 供体在启动时等待 BootControl，GNSS 进程等待 IHealth，见 [INIT19-POST]。候选的 7 个文件在手机独立副本中分别验证回退，见 [INIT19-ROLL]。仍有后续服务风险，见 [INIT19-CLASS]。普通启动判据已扩大到七份输入，实机未通过，见 [INIT19-WATCH]。
- [BINDER19-IN] 临时订阅时，10 个带有效时间戳的光感零值抵达现用 SensorFW，原通道跳过发布。转发到隔离环境后，两个 Qt 接口和 MCE 同时收到有效样本，见 [BINDER19]、[BINDER19-OUT] 和 [BINDER19-AUDIT]。当时尚未切换 [BINDER19-POST]，后续已启用 [NOW19-CHAN]。
- [ALS19] 与 [ALS19-CHECK] 在真机私有环境验证了真实零照度和空快照的区别。[ALS19-ACT] 记录切换前无有效光感时间戳。第 6 版 48 包临时根回退见 [ALS19-48] 和 [ALS19-POST]。生产服务与候选 11 未变，见 [ALS19-AUDIO]。整机仍待验收。
- [THERM19] 真机私有 MCE 的受控输入产生 22 条与查询匹配的通知，DSME 在真实测点延迟出现后恢复温度，见 [THERM19-SIG]。生产仍未激活。另有 [THERM19-ADC] 的 8 路热敏输入，离线配对两次一致，见 [THERM19-FIT]。尚未实机启动或确认测点位置。
- [TYPEC19-IN] 实机供电在线，UCSI 报 C，高通接口报 SDP。原程序在手机隔离环境中把 C 误判成断开。第 2 版 USB 包两次原生构建一致，设备隔离试验两轮各 23 例通过，见 [TYPEC19] 和 [TYPEC19-RPM]。第 4 版 48 包完成手机临时根升级与回退，见 [TYPEC19-48]。生产服务仍为原版，候选 11 未变，见 [TYPEC19-POST]。
- [CHARGE19] 实机处于普通会话，MCE 和内核一致报告满电。两次读取 USB 为 default，当前和目标模式均为 undefined。数据角色变化的原因待查。关机充电启动分支通过 16 例本地测试，未在手机切换。
- [V3PACK19] 在已有基础根上验证 48 包的安装、旧版升级、卸载、降级及两次虚拟系统交接。[REPOS19] 核对四个仓库的签名与 742 个 RPM。正式发行仍缺历史密钥、工程签名、商店和 OTA 验证。
- [ROOT19] 两次空根安装的 796 条记录一致。新根尚未启动，文件校验的 40 行差异涉及 39 条路径，见 [DEFAULTS19]。较早的 [LAYOUT19] 记录 35 步，包含当时夹具额外创建的目录。尚无实机断电回退证据。
- [CLEAN19] 内核有 1,393 个模块，58,501 个内核导入 CRC 全部匹配。镜像和 1,382 个模块的构建标识不同。Mac 在重建期间两次崩溃，保留现场并关闭了构建实例。三阶段重建未完成。
- [DT2W19] 与 [DT2W19-CHECK] 确认 MCE 接管双击唤醒，手势 4 动作为亮屏，配置比例为 10。遮挡、手指和深睡仍待实测。[IR19] 确认红外继续隔离。
- [SLEEP19] 验证虚拟机中 MCE 自动挂起、RTC 唤醒、DSME 交付和释放。真机实际定时器没有唤醒保护，见 [WAKETIMER19]。额外的整秒修正减小样本迟延，仍有清醒时间与功耗风险，见 [WAKEFIX19]。
- [QUOTA19] 真机两次核对 1 MiB 匿名文件的分配和回收。上限拒写、跨启动、七种本地文件系统与 NFS、SMB 往返仅在虚拟机验证，见 [FS19]。Android 当前看不到 USB 控制路径，见 [USBNS19]。
- [USBLVM19] 在两张独立 QEMU 磁盘上各完成系统根切换，每盘从卷名切换中断、模块索引损坏两种状态恢复。用户卷各 8 次摘要一致，见 [USBLVM19-REP]。未实际断电或更换手机内核。
- [MTP19] 真机生产服务仍列出两次开发者模式。新包在手机隔离进程复验两轮，开发者项由 2 减至 1，切回原版恢复 2，MTP 和仅充电均保留。见 [MTP19-RAW]。未切换实体模式。
- [RESCUE19] 在 QEMU 验证 12 种启动失败可进入 USB 救援，正确根两次进入 systemd。手机只读核对 A 槽已用前缀和 B 槽三个分区，见 [SLOTS19]。真机 IPHB 已验证清醒状态下的定时通知与取消，未实际挂起，见 [IPHB19]。
- [12 月 19 日整合](../work/marble-mainline/integration-20261219/RESULT.md)已完成 47 个包的私有系统安装与回退，手机临时根也通过升级和降级。hadk2 在 QEMU 两次通过 LVM、systemd 和 795 条清单核对。未改变手机启动路径。见 [MERGE-BOOT]、[MERGE-ROLL] 和 [MERGE-PM]。
- [RC1 实机结果](../work/marble-mainline/adaptation-rc1-20261218/RESULT.md)记录 7 个增量包。内存插件已单独升级至 0.1-2，真机隔离 MCE 注册的监听器从 0 个恢复到 2 个，生产进程仍待激活。见 [MERGE-PSI]。SSU 当时识别 22 项，新增环境光后为 23 项。Iris 已通过 H.264 往返和 1080p 合成视频跳转测试。图库可见界面、早期启动、温度、内存和光感的完整验收仍待完成。
- [HADK 与 libhybris 实机核查](../work/marble-mainline/hadk-after11-20261218/RESULT.md)和[逐项结果](../work/marble-mainline/hadk-after11-20261218/ACCEPTANCE.md)记录发布门槛。现用内核检查仍有 21 个错误。新 ABI 候选已在 QEMU 启动，尚未上机。见 [RC1-BUILD] 和 [RC1-LOAD]。
- 当前系统为 Sailfish OS 5.3.0.26、Linux 7.2.8、Halium 12.1，使用官方 LVM2。安装清单共 800 条。历史 V9 为 Sailfish OS 5.3.0.22 和 GKI 5.10.245，包含 23 个板级 RPM。
- 原厂 Adreno 路径已安装六个 libhybris 包和 EGL 入口修正，见 [NOW19-LIB]、[NOW19-EGL]。原始隔离对照见 [MERGE-GPU]。实际 AHB 中断仍能复现 [NOW19-GPU]。
- [KGSL19] 的独立 Mesa 修正通过真机 EGL、Wayland 和 Qt Quick 测试。第 2 版两次清洁编译一致。两轮私有 RPM 事务共 154 批命令、48 帧、109,220,352 个像素，无 AHB 错误或错色。原厂图形路径仍有错误，未改变生产桌面。见 [KGSL19-RAW] 和 [KGSL19-FINAL]。
- **按用户要求保留音频候选 11。** 六个音频模块和加载参数保持不变，没有新增试音或录音。此前十轮分声道对照未见 0x0184。见 [TOP11-MANUAL]、[DAILY11-AUDIO] 和 [RC1-AUDIO]。
- **相机 HAL 15 已安装，当前运行 HAL 14。** 实机六次通过算法确认的扫描中位耗时 1.097 秒。已修正首帧对比度异常和锁焦重复扫描，实拍结果待新服务加载后验证。基础包 56.5.1 已消除三处历史差异。见 [DAILY11-AF]、[DAILY11-CAM] 和 [DAILY11-BASE]。
- 拼音兼容包 2 已安装，两个布局通过隐藏文本切换、延迟选词、直接字母和提交测试。实际屏幕输入待验。见 [DAILY11-PY]。
- 启动记录已保存本次亮屏、桌面接管和图形错误摘要，最多保留八次。系统级失败服务为零，用户邮件账户检查失败和 GPU AHB 告警仍有记录。见 [DAILY11-BOOT]、[DAILY11-VERIFY] 和 [DAILY11]。
- 主卡已注册 NR，第二卡槽为空。Wi-Fi 的 HTTP 与 HTTPS 往返通过。指纹服务具备普通用户访问条件，实际匹配尚未验收。选择 deep 后仍没有成功休眠记录，红外继续隔离。
- [上次实施记录](marble-v9-parity-implementation-wave1.md)保留早期候选 4 和兼容包的历史结果。下方证据索引按时间区分各次检验。

## 完善顺序

| 阶段 | 工作 | 验收依据 |
| --- | --- | --- |
| P0 | 引导提示、启动记录、显示初始化、温控、内存压力、根卷和回退 | 正常启动到桌面，显示准备无失败，温度与内存状态有效，文件系统和槽位健康 |
| P1 | 对焦速度、中文输入、实体按键和指纹准备，保持音频候选 11 | 按键有界面反馈，焦点有读回及清晰度确认，文本可提交 |
| P2 | 指纹、PIN、手势、传感器、三镜头和媒体 | 硬件、界面和生命周期逐项通过 |
| P3 | Wi-Fi、蜂窝、电话、短信、蓝牙、USB 与软件源 | 有真实对端或数据证据，测试后能恢复原状态 |
| P4 | 深睡、定位、标签、配件和红外 | 实际环境下测试，红外先解决复位风险 |
| P5 | 合并发布 | 载荷可追溯，可升级回退，完成组合重启和各项回归 |

## 当前覆盖

- 部分证据／仍有缺口 55 项
- 已有当前路线证据／本轮待复验 5 项
- 已知问题未解决 4 项
- 需用户实体操作 6 项
- 缺功能验收 3 项
- 需测试配件 4 项
- 本轮实机通过 1 项
- 隔离／禁止直接重试 1 项
- 需定位环境 1 项

## 功能对照与逐项验收

历史同机记录、当前服务状态和本轮功能测试分开记录。只凭安装包、节点或服务可用，不能证明日常操作已经通过。

### 启动与恢复

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| BOOT-01 · P0 | 原生启动、桌面与早期状态画面 | 历史同机启动；新状态画面为本轮扩展 [V9-RELEASE]、[V9-AUDIT] | 部分证据／仍有缺口 [LIVE]、[BOOT-RESULT]、[RECOVERY]、[BOOT-REGRESSION]、[BOOT-R3]、[DAILY18-BOOT]、[DAILY18]、[DAILY18-GPU]、[DAILY18-STATE]、[REBOOT18]、[PCM9-BOOT]、[PCM9-DAILY]、[TDM10-BOOT]、[TDM10-GPU]、[TOP11]、[TOP11-BOOT]、[RC1-ABI2]、[RC1-QEMU]、[MERGE-BOOT]、[RESCUE19]、[SLOTS19]、[USBLVM19]、[USBLVM19-REP]、[V3PACK19]、[ROOT19]、[IR19]、[INIT19]、[INIT19-CLASS]、[INIT19-WATCH]、[HWAPI19]、[HWAPI19-CLASS]、[HWAPI19-RADIO]、[HWAPI19-END]、[PKG19]、[PKG19-HOST]、[PKG19-TRIAL]、[PKG19-END]、[INIT19-JOBS]、[INIT19-READY]、[HOLD19-STATE]、[KMSG19]、[KMSG19-ARCH]、[LAUNCH9]、[LAUNCH9-BEFORE]、[LAUNCH9-VIEW]、[LAUNCH9-API]、[LAUNCH9-CHECK]、[LAUNCH9-UNIT]、[LAUNCH9-PKG]、[LAUNCH9-AFTER]、[LAUNCH9-END]、[PAIR9]、[PAIR9-FIT]、[PAIR9-EXEC]、[PAIR9-CHECK]、[RAM9]、[RAM9-BOOT]、[RAM9-JOBS]、[RAM9-STATE]、[FULL9]、[FULL9-CHECK]、[FULL9-HW]、[FULL9-FS]、[FULL9-PROBE]、[S210]、[S210-RUN]、[S210-LIVE]、[D20-HAL]、[HADK2-OFFLINE]、[HADK2-HALIUM]、[INIT-POLICY]、[INIT-POLICY-RPM]、[B20]、[B20-GATE]、[B20-BOOT]、[B20-SCREEN]、[B20-INIT] | 新启动中 81 次扫描均亮，50.083 秒完成显示交接。MCE 报告锁定，尚无独立可见锁屏证据。Android 仍阻塞在 post-data。**验收：**新 boot ID、真实锁屏、启动画面实际扫描及桌面接管共同通过。 |
| BOOT-02 · P0 | 普通重启、关机及 USB 自行恢复 | 历史同机与 Recovery 来宾，非完整冷启矩阵 [V9-RELEASE]、[V9-AUDIT] | 部分证据／仍有缺口 [BOOT-RESULT]、[W11D]、[W11E]、[REBOOT18]、[PCM9-BOOT]、[PCM9-DAILY]、[TDM10-BOOT]、[TDM10-GPU]、[TOP11]、[TOP11-BOOT]、[RESCUE19]、[SLOTS19]、[USBLVM19]、[USBLVM19-REP]、[B20]、[B20-SLOT] | 一次新启动后 Wi-Fi SSH 已恢复，桌面进程及 800 条包记录正常。仍需冷启、关机和实体 USB 拔插。**验收：**不依赖补启服务或主机端口重置；每轮新身份、桌面和服务均通过。 |
| BOOT-03 · P0 | A/B 状态、B 槽保留与恢复通道 | 历史回退/哈希；Recovery ZIP 为来宾验收 [V9-RELEASE]、[V9-AUDIT] | 部分证据／仍有缺口 [RECOVERY]、[DAILY18]、[REBOOT18]、[DAILY11]、[DAILY11-B]、[DAILY11-VERIFY]、[RC1-SYSTEM]、[MERGE-BOOT]、[MERGE-HW]、[RESCUE19]、[SLOTS19]、[USBLVM19]、[USBLVM19-REP]、[THERM19-FIT]、[INIT19]、[INIT19-ROLL]、[PKG19]、[PKG19-49]、[HOLD19]、[HOLD19-STATE]、[HOLD19-NATIVE]、[HOLD19-LAYOUT]、[PAIR9]、[PAIR9-SPACE]、[PAIR9-DEV]、[PAIR9-CHECK]、[PAIR9-FIT]、[PAIR9-REV]、[PAIR9-END]、[RAM9]、[RAM9-CHECK]、[RAM9-STATE]、[FULL9]、[FULL9-USB]、[FULL9-RESTORE]、[FULL9-END]、[S210-DIST]、[S210-USB]、[R20]、[R20-FS]、[HADK2-OFFLINE]、[HADK2-HALIUM]、[INIT-POLICY]、[INIT-POLICY-RPM]、[FIT20]、[FIT20-READ]、[FIT20-PAIR]、[B20-SLOT]、[B20-USB] | A 槽成功且 GPT 主备校验通过，未动 B 槽。两份历史虚拟回退摘要仍可比对，原始串口日志已缺失。第 10 版离线可逆，实体恢复待验。**验收：**两份 GPT CRC、分区身份和 B 槽哈希通过；恢复操作有独立回读证据。 |
| BOOT-04 · P0 | 日志、失败提示与崩溃取证 | 历史日志；失败画面为本轮扩展 [V9-AUDIT] | 部分证据／仍有缺口 [BOOT-RESULT]、[RECOVERY]、[BOOT-R3]、[DAILY18-BOOT]、[DAILY18]、[DAILY18-GPU]、[DAILY18-STATE]、[REBOOT18]、[PCM9-BOOT]、[PCM9-DAILY]、[TDM10-BOOT]、[TDM10-GPU]、[TOP11]、[TOP11-BOOT]、[DAILY11]、[DAILY11-BOOT]、[KGSL19]、[KGSL19-RAW]、[KGSL19-FINAL]、[THERM19-ADC]、[THERM19-FIT]、[INIT19-WATCH]、[INIT19-POST]、[INIT19-JOBS]、[INIT19-READY]、[WDT19]、[WDT19-BOARD]、[WDT19-LIVE]、[KMSG19]、[KMSG19-LOG]、[KMSG19-RUN]、[KMSG19-ARCH]、[B20-BOOT]、[B20-GPU] | 本次新启动再次缺失最早约 8 秒内核日志。保留 31 次 AHB 错误，启动记录跨重启可读，仍需验证候选早期日志完整性。**验收：**失败单元与显示原因对应，早期日志不丢失；不把无 pstore 当无故障。 |

### 显示与桌面

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| DISPLAY-01 · P0 | Adreno/HWC2、1080×2400 实体输出 | 同机 GPU/内屏历史 [V9-AUDIT] | 部分证据／仍有缺口 [LIVE]、[BOOT-RESULT]、[DAILY18-BOOT]、[DAILY18]、[DAILY18-GPU]、[DAILY18-STATE]、[PCM9-BOOT]、[PCM9-DAILY]、[TDM10-BOOT]、[TDM10-GPU]、[TOP11]、[TOP11-BOOT]、[RC1-HYBRIS]、[MERGE-GPU]、[KGSL19]、[KGSL19-RAW]、[KGSL19-FINAL]、[KMSG19]、[KMSG19-GPU]、[KMSG19-RAW]、[WL19]、[WL19-CTRL]、[WL19-GL]、[WL19-END]、[RAM9-GL]、[RAM9-STATE]、[NOW19]、[NOW19-EGL]、[NOW19-LIB]、[NOW19-GPU]、[NOW19-LCK]、[G20]、[G20-DT]、[G20-CARD]、[G20-FULL]、[G20-CHECK]、[FIT20]、[FIT20-READ]、[B20-MAPS]、[B20-SCREEN]、[B20-GPU] | 桌面现已映射新版 libhybris、Qt 插件与 HWC。DSI 1080×2400，活动 CRTC 交接成功，仍有 31 次 AHB 错误。**验收：**实体图像、活动 CRTC/plane、硬件渲染路径及无新致命图形错误。 |
| DISPLAY-02 · P2 | 60/120 Hz、亮度和亮灭屏 | 同机亮灭及刷新率历史 [V9-AUDIT] | 部分证据／仍有缺口 [W10A]、[W11D]、[LIVE]、[ALS19-ACT]、[ALS19-POST]、[KMSG19-GPU]、[KMSG19-RAW]、[WL19-CTRL]、[WL19-END]、[HZ19]、[HZ19-LIVE]、[HZ19-TE]、[HZ19-DT]、[HZ19-RUN]、[HZ19-END]、[NOW19]、[NOW19-LCK]、[NOW19-ALS]、[NOW19-UI]、[QALS]、[QALS-PANEL]、[QALS-SIM]、[QALS-TX]、[QALS-END]、[D20]、[D20-TEMP]、[D20-PKG]、[D20-READ]、[D20-LIVE]、[D20-MCE]、[B20-DISPLAY]、[B20-TEMP]、[B20-SCREEN] | MCE 已使用新背光模块，检查时 31 条 MCE 日志未见背光错误。未做真实多轮亮灭、刷新率切换与明暗对照。**验收：**时序或 TE 对应目标刷新率，实体屏可见且同一桌面进程保持。 |
| DISPLAY-03 · P2 | 高 DPI、圆角/挖孔与主题 | v9 打包/来宾；部分同机历史 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [W10A]、[LIVE]、[MERGE-SCREEN]、[MERGE] | 缩放、图标、圆角、挖孔及镜头标记在新装、升级与实机读取中一致。验收真实可见布局。**验收：**文字/触点/安全区域一致，无裁切、错位和尺寸回退。 |
| DISPLAY-04 · P2 | 应用卡片透明度、后台及前台恢复 | 同机 Cover 修复历史，完整矩阵不足 [V9-AUDIT] | 部分证据／仍有缺口 [W11G]、[W11H]、[LIVE]、[DAILY11]、[DAILY11-HOME]、[MERGE]、[KGSL19]、[KGSL19-RAW]、[WL19-CALC]、[WL19-COVER] | 私有计算器已验证 6 次焦点往返和卡片内容。待真实桌面切换、卡片透明度与重新激活。**验收：**同 PID/start time、真实前台变化、正确卡片透明度和内容恢复。 |

### 输入与唤醒

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| INPUT-01 · P2 | Goodix 多点触控、锁屏和边缘手势 | 同机触控和桌面历史 [V9-AUDIT] | 已有当前路线证据／本轮待复验 [W11G]、[BOOT-RESULT]、[LIVE]、[DT2W19] | 复验实体手指解锁、应用启动、捏合和边缘返回；保留合成事件回归。**验收：**动作、处理分支和真实界面结果至少两层证据一致。 |
| INPUT-02 · P2 | 实体电源键与自动熄屏 | 同机按键/显示历史 [V9-AUDIT] | 部分证据／仍有缺口 [W10A]、[LIVE] | 分别验证实体短按、自动超时和恢复首帧；记录按键 IRQ/事件。**验收：**不是仅 DBus 亮灭；实际按键事件与可见结果一致，网络仍可用。 |
| INPUT-03 · P2 | 熄屏双击唤醒与坐标尺度 | 下游 DT2W 实现及同机历史 [V9-AUDIT] | 部分证据／仍有缺口 [W11B]、[W11D]、[DT2W19]、[DT2W19-CHECK]、[ALS19-CHECK] | 12 个缩放算法用例通过，保留 10 倍坐标变换。待实体偏移、遮挡、单击和深睡唤醒验证。**验收：**单击不唤醒；合理偏移双击唤醒；真实 Goodix IRQ 与 MCE 首帧对应。 |
| INPUT-04 · P4 | s2idle/deep、RTC 与实体唤醒 | s2idle 来宾；实体深睡未完整验收 [V9-AUDIT] | 已知问题未解决 [W11E]、[LIVE]、[DAILY18]、[REBOOT18]、[RC1-POWER]、[MERGE-PM]、[IPHB19]、[SLEEP19]、[WAKETIMER19]、[WAKEFIX19]、[WDT19]、[WDT19-MODEL]、[TEMP8-AFTER]、[TEMP8-END] | QEMU 验证 MCE 自动挂起和定时恢复，真机原内核仍缺接口。需审批后的新内核引导、真实深睡、RTC 和实体唤醒。**验收：**成功计数增加、真实睡眠间隔、同 boot ID/桌面 PID，醒后网络恢复；两种模式分别结论。 |

### 电池与充电

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| POWER-01 · P2 | 电量百分比、插电图标与后端一致性 | 电量图标同机修复；完整电量曲线不足 [V9-AUDIT]、[V9-V8] | 部分证据／仍有缺口 [W11H]、[LIVE]、[DAILY18]、[REBOOT18]、[CHARGE19]、[HWAPI19-HAL]、[HWAPI19-END]、[LAUNCH9]、[LAUNCH9-API]、[LAUNCH9-CHECK]、[S210]、[S210-RUN]、[S210-STOCK]、[HADK2-HALIUM]、[INIT-POLICY] | 通过实机私有 init 交付四组 Health 读数。待生产调度、充放电和图标核对。**验收：**实际电量、充电状态和 UI 对应，不把固定 100% 单点视为完整验证。 |
| POWER-02 · P3 | 充电/断电、USB 电源与电量推进 | 历史充电属性；最终插拔矩阵不足 [V9-AUDIT] | 需用户实体操作 [W11H]、[LIVE]、[REBOOT18]、[CHARGE19]、[TYPEC19]、[TYPEC19-IN] | 实机受电且数据角色为 host。USB 供电识别候选通过隔离对照，待插拔、充电类型和电量趋势。**验收：**充电状态真实变化、UI 正确，访问和网络不被异常切断；不做过充/极限温度试验。 |
| POWER-03 · P4 | 关机充电与 actdead 访问策略 | actdead/SSH 目标策略来宾验收 [V9-V8]、[V9-AUDIT] | 需用户实体操作 [LIVE]、[REBOOT18]、[CHARGE19]、[KMSG19-ARCH]、[KMSG19-POWER] | 已在离线引导文件中合入充电分支，手机临时根保留 5 个屏蔽项。待核对关机插线、实际界面和恢复。**验收：**进入充电界面并可正常开机，不在仅充电状态无条件开放开发访问。 |
| POWER-04 · P0 | 调频、调度与温控策略承接 | 旧 WALT/调度配置已交付；主线路线不同 [V9-AUDIT] | 部分证据／仍有缺口 [LIVE]、[V9-POWER-AUDIT]、[AUDIO6-V9-LIFECYCLE]、[DAILY18]、[REBOOT18]、[HADK11]、[RC1-HW]、[RC1-MEM]、[RC1-SIM]、[MERGE-ACT]、[MERGE-PSI]、[THERM19]、[THERM19-ADC]、[TEMP8]、[TEMP8-BEFORE]、[TEMP8-AFTER]、[TEMP8-V]、[TEMP8-UNDO]、[TEMP8-DISK]、[TEMP8-PAIR]、[TEMP8-REBASE]、[TEMP8-CHECK]、[TEMP8-END]、[B20-TEMP]、[B20-PROCS] | 生产 DSME 已加载 current2，电池和 CPU 温度恢复。表面估温仍为 -9999，调频和温控闭环尚未验收。**验收：**频率/温度随合理负载响应，策略受实际驱动支持，无固定频率或热控制回退。 |
| POWER-05 · P3 | 空闲耗电、唤醒源及设备电源回收 | s2idle 配置与部分历史，无完整实体功耗矩阵 [V9-AUDIT] | 部分证据／仍有缺口 [W11H]、[W11E]、[LIVE]、[V9-POWER-AUDIT]、[AUDIO6-V9-LIFECYCLE]、[DAILY18]、[REBOOT18]、[RC1-POWER]、[MERGE-HW]、[MERGE-PM]、[IPHB19]、[SLEEP19]、[WAKETIMER19]、[WAKEFIX19]、[INIT19]、[INIT19-POST]、[HWAPI19]、[HWAPI19-END]、[INIT19-JOBS]、[INIT19-READY]、[WDT19-OWNER]、[WDT19-LIVE]、[NOW19]、[NOW19-IDLE]、[NOW19-IMS]、[NOW19-STATE]、[SUP19]、[SUP19-CPU]、[SUP19-RPM]、[SUP19-TEST]、[SUP19-END]、[I20]、[I20-TIMER]、[I20-RING]、[I20-ARM]、[D20-END]、[B20-WATCH]、[B20-IMS] | 五项服务监控和 IMS 事件脚本都已启用。真实挂起计数 0，续航和功耗仍待测量。**验收：**给出对应时段与场景的耗电和唤醒数据；不以 OLED 关闭等同整机休眠。 |

### 存储与内存

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| STORAGE-01 · P0 | LVM2 根/home、持久化和用户配额 | v9 绑定挂载；当前 LVM2 是路线变化 [V9-RELEASE]、[V9-V8] | 部分证据／仍有缺口 [W11D]、[LIVE]、[RECOVERY]、[BOOT-REGRESSION]、[BOOT-R3]、[DAILY18]、[REBOOT18]、[PCM9-BOOT]、[PCM9-DAILY]、[DAILY11]、[DAILY11-HOME]、[DAILY11-QUOTA]、[MERGE-BOOT]、[RESCUE19]、[SLOTS19]、[USBLVM19]、[USBLVM19-REP]、[QUOTA19]、[FS19]、[PAIR9]、[PAIR9-SPACE]、[PAIR9-DEV]、[PAIR9-EXEC]、[FULL9]、[FULL9-FS]、[FULL9-REPEAT]、[B20-SLOT]、[B20-TEMP] | 新启动保留根卷与 home，六个 ext4 错误计数均为 0。未实测真实用户配额上限、卷切换与恢复。**验收：**root/home 挂载来源正确，配额真实生效，文件哈希跨启动保持。 |
| STORAGE-02 · P2 | 原生 12 GB 与 About/Storage 容量 | 容量来宾/同机历史；v9 原生 12 GB 读数缺证据 [V9-RELEASE]、[V9-AUDIT] | 部分证据／仍有缺口 [W11D]、[LIVE]、[DAILY18]、[REBOOT18]、[RC1-MEM]、[RC1-HW]、[MERGE-ACT]、[MERGE-PSI]、[THERM19-SIG]、[THERM19]、[B20-SCREEN]、[B20-DISPLAY] | MemTotal 11,241,232 KiB，MCE 识别两个 PSI 监听器并报告 normal。待核对真实容量页面、内存回收及临界通知。**验收：**MemTotal、原版插件与真实前台页面一致；容量不重复计量指纹 SSD。 |
| STORAGE-03 · P0 | 文件系统检查、剩余空间与清理 | 打包和部分同机恢复历史 [V9-AUDIT] | 部分证据／仍有缺口 [RECOVERY]、[LIVE]、[BOOT-REGRESSION]、[BOOT-R3]、[DAILY18]、[REBOOT18]、[PCM9-BOOT]、[PCM9-DAILY]、[DAILY11]、[DAILY11-VERIFY] | 六个 ext4 错误计数为零。挂载前检查和根卷日志仍需离线评估。**验收：**无新的 ext4/I/O 错误、无忽略的 fsck 失败；只清理任务自有文件。 |

### 系统应用与输入法

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| UX-01 · P2 | 官方应用及正常 Sailjail 启动 | 220 官方 UX 包/来宾；部分同机应用 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [UX-PACKAGES]、[W10A]、[W11H]、[DAILY18-RESULT]、[DEFAULTS19]、[WL19]、[WL19-CALC]、[WL19-COVER]、[B20-MAIL] | 邮件预检查按未启用账户分支退出 1，保留失败单元记录。其余官方应用仍需逐项正常启动、前后台、动作和退出复验。**验收：**真实启动、前台表面、一个核心动作、前后台和退出；不能仅以安装包/进程通过。 |
| UX-02 · P1 | 中文拼音、英文及输入提交 | 真实字典来宾输入契约及同机键盘历史 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [UX-PROVIDERS]、[UX-PACKAGES]、[PINYIN-CANDIDATE]、[IMPLEMENTED-W1]、[DAILY11]、[DAILY11-PY]、[K20]、[K20-CHECK]、[K20-A]、[K20-B]、[K20-END] | 新包在手机临时根通过两套原版拼音键帽、横竖候选、英文与焦点切换。Wave 13A 已升级到 0.1-4，并以当前实机文件通过相同 QML 复验。桌面触控及语言切换待验。**验收：**真实候选、nihao→你好、回删、提交和重置；中英文切换通过且不改键盘原包。 |
| UX-03 · P2 | 设置页、中文本地化及主题资源 | 打包/来宾与部分同机设置历史 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [UX-PACKAGES]、[LIVE]、[NOW19]、[NOW19-UI]、[QALS]、[QALS-REP]、[QALS-END]、[B20-MAPS] | 新桌面实际加载匹配的 Qt SensorFW 插件。设置页完整性、中文和开关行为仍需实测。**验收：**页面不报 QML 错误；中文显示完整；硬件开关对应真实后端。 |
| UX-04 · P3 | 首次启动、PIN、设备锁和教程 | 向导/设备锁主要为来宾验收 [V9-V8]、[V9-AUDIT] | 缺功能验收 [LIVE]、[UX-PROVIDERS]、[S210-DIST]、[S210-LOG] | 新建临时账号的 9 个首次任务完成。待验首次向导、PIN、设备锁及教程，保留用户现有凭据。**验收：**向导可完成、PIN 锁/解锁和失败回退真实可用；不搬移旧凭据。 |
| UX-05 · P2 | FingerTerm 与开发者终端 | 官方终端/开发模式打包及历史 [V9-AUDIT] | 已有当前路线证据／本轮待复验 [W10A]、[UX-PACKAGES] | 复验正常桌面启动、欢迎弹窗和 PTY 命令执行。**验收：**同一终端子进程输出唯一 sentinel，退出后无残留。 |
| UX-06 · P2 | HTTP/1 环境、应用网络与会话一致性 | v8 真实用户/Sailjail/booster 环境验收 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [UX-PROVIDERS]、[IMPLEMENTED-W1]、[DAILY11]、[DAILY11-HOME]、[CM20-APP]、[CM20-HTTP] | 实机两个普通用户测试进程各自跨两轮连接共读完 32 MiB，四次摘要一致，断开后解析均撤回。待真实桌面应用前后台和 TLS 协商。**验收：**真实应用在 HTTP/1 环境下完成跨 6 MiB 传输、重连和后台恢复。 |
| UX-07 · P2 | 闹钟、定时器与静音/振动通知 | 官方 Clock/NGFD 交付，完整实体通知矩阵不足 [V9-V8]、[V9-AUDIT] | 缺功能验收 [UX-PACKAGES]、[LIVE]、[IPHB19]、[SLEEP19]、[WAKETIMER19]、[WAKEFIX19]、[CHARGE19]、[S210-LOG] | 已核对 IPHB 短事件和首次启动的 timed 文件能力。闹钟与各类提醒仍需真实测试及相应授权。**验收：**用户能收到正常提示、静音/振动遵循策略，结束后删除测试闹钟，不改变个人闹钟。 |
| UX-08 · P2 | 笔画、数字/符号与安全输入 | 中文/笔画/TT9 交付及来宾验证 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [UX-PACKAGES]、[UX-PROVIDERS]、[DAILY11]、[DAILY11-PY]、[K20]、[K20-CONTROL]、[K20-A]、[K20-B] | 临时根中原版笔画可提交中国和你好，数字、两页符号和通配符通过。生产 0.1-4 的 QML 复验通过跨框候选清理，正常键盘触控待验。**验收：**候选/回删/提交和布局恢复正确；隐藏输入不暴露拼音或历史候选。 |

### 网络与蜂窝

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| WIFI-01 · P2 | Wi-Fi 扫描、关联、DHCP、DNS、TLS | 同机真实连接历史 [V9-AUDIT] | 部分证据／仍有缺口 [W11D]、[W11E]、[LIVE]、[IMPLEMENTED-W1]、[WIFI-DATA]、[DAILY18-WIFI]、[I20]、[I20-RING]、[I20-ARM] | 现用 wlan0 保持在线。已验证接口网络往返并定位空轮询，未换无线驱动。原驱动两轮均有丢弃计数增加，须复验关联、负载和重连。**验收：**实际关联/地址/路由与接口绑定 HTTP/HTTPS 往返共同通过。 |
| WIFI-02 · P3 | 保存网络重连、开关和休眠恢复 | 同机连接及配置；完整恢复矩阵缺失 [V9-AUDIT] | 部分证据／仍有缺口 [W11E]、[LIVE] | 重复关闭/开启和已保存网络自动重连；待深睡门槛通过再测唤醒重连。**验收：**无额外 supplicant/HAL 修复，路由和连通性自动恢复。 |
| WIFI-03 · P3 | Wi-Fi/蜂窝切换、飞行模式及优先路由 | 优先级实现/来宾；无完整无缝切换验收 [V9-V8]、[V9-AUDIT] | 缺功能验收 [W6C]、[LIVE] | 使用已授权网络对照默认路由和真实流量；飞行模式后恢复。**验收：**不是 USB ECM 代联网；切换后实际数据通路正确，原状态可恢复。 |
| WIFI-04 · P3 | WireGuard/VPN 和网络权限 | VPN provider 打包，非真实隧道通过 [V9-V8] | 部分证据／仍有缺口 [UX-PACKAGES]、[WG20]、[WG20-BASE]、[WG20-FAIL]、[WG20-A]、[WG20-B]、[WG20-DNS]、[WG20-POST]、[CM20]、[CM20-BUILD]、[CM20-RPM]、[CM20-POST]、[CM20-73] | 完整修正版在实机私有网络通过 10 轮连接、解析、传输与断开，分流不再引入 IPv6 默认路由，断开无 GLib 断言。两次试装已撤回。待外部对端、生产网络与其他协议。**验收：**真实连接、权限、DNS/路由、断开恢复及生产网络回退均通过。 |

### 电话与短信

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| CELL-01 · P3 | 双槽 SIM、默认数据卡与换卡 | 双槽/换卡同机历史；精确 v9 矩阵不足 [V9-AUDIT] | 部分证据／仍有缺口 [W6C]、[LIVE]、[DAILY18]、[REBOOT18] | 先只读确认两槽控制面；使用获准的第二 SIM 验证选择与恢复。**验收：**两槽识别与默认数据卡行为正确；不保存 SIM/号码标识。 |
| CELL-02 · P2 | LTE/NR 注册、信号及网络状态 | LTE 同机历史；5G 实体数据缺证据 [V9-AUDIT] | 部分证据／仍有缺口 [W6C]、[W11D]、[LIVE]、[DAILY18]、[REBOOT18] | 主卡已注册 NR，第二卡槽无卡。继续验证制式和网络切换，信号变化及实体数据。。**验收：**注册、信号、实际数据技术与服务稳定性一致。 |
| CELL-03 · P3 | APN、移动数据与 IPv4/IPv6 | LTE 数据同机历史 [V9-AUDIT] | 部分证据／仍有缺口 [W6C]、[LIVE]、[DAILY18]、[REBOOT18]、[INIT19]、[INIT19-ROLL]、[HWAPI19-RADIO]、[NOW19]、[NOW19-IMS]、[NOW19-IDLE]、[B20-IMS]、[B20-WATCH] | 已从轮询切换到事件脚本，路由与规则各一条。未据此判定 IMS 注册、通话、移动数据或漫游。**验收：**接口绑定往返通过，IPv4/IPv6 各自结论明确，不采集用户流量内容。 |
| CELL-04 · P2 | IMS/VoLTE 与接打电话 | 通话/IMS 同机历史，非完整 carrier 矩阵 [V9-AUDIT] | 部分证据／仍有缺口 [W8F]、[W11D]、[LIVE]、[REBOOT18] | 保持已通过的 IMS/voicecall 载荷；按获准号码做一次有界呼叫/挂断。**验收：**IMS 注册、通话 active、对端和双向声音、结束清理共同通过。 |
| CELL-05 · P1 | 听筒/扬声器切换及通话后媒体 | 媒体/通话历史；有线路由主要为来宾 [V9-AUDIT] | 部分证据／仍有缺口 [W8F]、[W11D]、[AUDIO-REVIEW]、[REBOOT18] | 音频修改后优先复验两路与恢复；避免热卸载声卡。**验收：**真实路由和听感正确，挂断后无残留通话，正常媒体与增益恢复。 |
| CELL-06 · P3 | 双向 SMS 与终态回执 | QTI SMS 扩展已交付；精确 v9 双向终态不足 [V9-AUDIT] | 部分证据／仍有缺口 [W6C]、[LIVE]、[REBOOT18] | 用明确授权的测试短信完成发送终态及接收；不读取历史正文。**验收：**发送端终态、网络确认和对端接收一致；接收在真实 UI 出现。 |

### 音频

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| AUDIO-01 · P1 | 界面短提示音的间歇性持续噪声 | PAL 同步设备启动实现和历史媒体行为 [V9-AUDIT]、[AUDIO-REVIEW] | 已知问题未解决 [AUDIO-REVIEW]、[LIVE]、[IMPLEMENTED-W1]、[AUDIO5-RESULT]、[V9-POWER-AUDIT]、[AUDIO6-V9-LIFECYCLE]、[DAILY18-TDM]、[DAILY18-INCIDENT]、[REBOOT18]、[PCM9-LIVE]、[PCM8-APP]、[PCM9-REPORT]、[PCM9-MANUAL]、[PCM9-MARKS]、[TDM10]、[TDM10-LIVE]、[TDM10-ACDB]、[TDM10-HEARING]、[REOPEN-10]、[REOPEN-REG]、[TOP11]、[TOP11-LIVE]、[TOP11-MANUAL]、[DAILY11]、[DAILY11-AUDIO] | 按用户要求保留候选 11。本轮未改动音频。此前十轮分声道未见 0x0184，保留间歇性问题的历史记录。**验收：**用户听感及播放状态对应；跨多次流建立/空闲/连续操作稳定；不能用静默初始化或改音源代替。 |
| AUDIO-02 · P1 | 长媒体、自然 drain 和短音效结束 | 历史媒体行为及 PAL 实现 [V9-AUDIT] | 部分证据／仍有缺口 [W1]、[W6C]、[AUDIO-REVIEW]、[V9-POWER-AUDIT]、[AUDIO6-V9-LIFECYCLE]、[DAILY18-TDM]、[PCM9-LIVE]、[PCM8-APP]、[PCM9-REPORT]、[PCM9-MANUAL]、[TDM10]、[TDM10-LIVE]、[TDM10-ACDB] | 新驱动激活后复验短音和超过 42 秒的自然播放，不用超时杀进程充当结束。**验收：**hw_ptr 持续推进，数据耗尽正确结束，无挂起/残音/异常二次启动。 |
| AUDIO-03 · P1 | 媒体扬声器与听筒 | 同机媒体/通话历史 [V9-AUDIT] | 部分证据／仍有缺口 [W1]、[W11D]、[AUDIO-REVIEW]、[DAILY18-TDM]、[REBOOT18]、[PCM9-LIVE]、[PCM8-APP]、[PCM9-REPORT]、[PCM9-MANUAL]、[PCM9-MARKS]、[TDM10]、[TDM10-LIVE]、[TDM10-ACDB]、[TDM10-HEARING]、[REOPEN-10]、[REOPEN-REG]、[TOP11]、[TOP11-LIVE]、[TOP11-MANUAL] | 验证两颗功放的普通媒体准备顺序和两种实际输出。**验收：**预期设备出声、路由匹配、开始/结束无噪声，数字状态与听感一致。 |
| AUDIO-04 · P2 | 内置麦克风与录音回放 | 麦克风接入；精确 v9 声学矩阵不足 [V9-AUDIT] | 部分证据／仍有缺口 [W8F]、[W11H]、[LIVE]、[PCM9-LIVE] | 单独申请一组最小录音；明确真实非 monitor 端点及采样参数。**验收：**真实 Mic PCM、非零有效录音与回放，结束后源关闭并清理私有数据。 |
| AUDIO-05 · P3 | 有线 TRS/TRRS、耳机麦克风与插拔 | TRS/TRRS 主要为 HVF，实体闭环不足 [V9-AUDIT]、[V9-V8] | 需测试配件 [W6C]、[LIVE]、[PCM9-LIVE] | 有明确测试配件后验证物理插拔、声道、耳机麦克风和拔出回切。**验收：**实体耳机/麦克风真实工作；不能用 DSP START 成功代替。 |
| AUDIO-06 · P1 | 音量键、OHM 角色与主音量策略 | 同机音量键/OHM 修复历史 [V9-AUDIT] | 部分证据／仍有缺口 [UX-PACKAGES]、[AUDIO-REVIEW]、[DAILY18-KEY]、[DAILY18-QT]、[DAILY18-PA]、[DAILY18-LIVE]、[PCM9-LIVE]、[PCM9-KEYS]、[REOPEN-10]、[REOPEN-GAIN] | 强制重载音乐配置会覆盖 ALSA 音量，独立修正已离线验证。实机还需核对路由切换、音量档位和按键效果。**验收：**真实按键改变正确输出与 UI，媒体/通话策略不会交叉污染。 |
| AUDIO-07 · P1 | 提示音、快门、通话/录音后的恢复 | NGFD/快门反馈与历史行为 [V9-AUDIT] | 已知问题未解决 [W11D]、[AUDIO-REVIEW]、[DAILY18-INCIDENT]、[DAILY18-RESULT]、[PCM9-LIVE]、[PCM8-APP]、[PCM9-REPORT]、[PCM9-MANUAL]、[PCM9-MARKS]、[REOPEN-10]、[REOPEN-REG]、[TOP11]、[TOP11-LIVE] | 保留独立系统声音分组，追踪快门前后的短声音频流和功放启动代次。。**验收：**原音效内容不变的前提下无噪声；各场景结束无残留流。 |
| AUDIO-08 · P1 | 音量加减实体按键、长按及边界 | 同机音量键历史，边界矩阵不足 [V9-AUDIT] | 部分证据／仍有缺口 [LIVE]、[FP-VOLUME]、[IMPLEMENTED-W1]、[DAILY18-KEY]、[DAILY18-QT]、[DAILY18-PA]、[DAILY18-LIVE]、[PCM9-LIVE]、[PCM9-KEYS] | 桌面已读取两颗实体按键，两键映射和 12 档媒体策略通过隔离测试。实体按键、音量条、长按、松开和最大最小边界仍待验证。。**验收：**每次真实按键与音量阶梯/界面/听感对应；无连发丢失、卡键或错误设备变化。 |
| AUDIO-09 · P2 | 通话/媒体/耳机/蓝牙各自音量与恢复 | 角色/路由实现及部分同机历史 [V9-AUDIT] | 部分证据／仍有缺口 [W8F]、[AUDIO-REVIEW]、[FP-VOLUME]、[DAILY18-PA]、[DAILY18-LIVE]、[PCM9-LIVE]、[PCM9-KEYS] | 虚拟输出的媒体、电话与系统声音分组通过。实际有线和蓝牙切换、通话后恢复仍待测试。。**验收：**调节作用于当前目标角色；输出切换及挂断后恢复正确，不以某一个全局值通过。 |

### 蓝牙

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| BT-01 · P3 | 上电、扫描与客户端生命周期 | 同机扫描历史 [V9-AUDIT] | 本轮实机通过 [W1]、[LIVE]、[BT20]、[BT20-FIRST]、[BT20-EXIT]、[BT20-AGAIN]、[BT20-CHECK]、[BT20-END] | 同一普通用户客户端保持发现并显式停止，扫描中退出可自动释放。三次 Qt 与 BlueZ 峰值分别为 8、11、10，均已恢复电源、配对标志和软硬开关。配对与音频单列。**验收：**扫描期间 Discovering 保持，发现真实 Device1，结束正常停止。 |
| BT-02 · P3 | 配对、重连与 OBEX 数据 | 配对/OBEX 未统一实机验收 [V9-AUDIT]、[V9-V8] | 需测试配件 [UX-PACKAGES]、[LIVE] | 使用已知配件/接收端，验证配对、重连和测试文件往返。**验收：**可信对端交换成功、哈希一致，清理测试配对由用户选择。 |
| BT-03 · P3 | A2DP/HFP、蓝牙麦克风及回切 | 配对音频缺实体结果 [V9-AUDIT] | 需测试配件 [UX-PACKAGES]、[LIVE] | 在媒体基础噪声收敛后，单组验证蓝牙播放/麦克风/通话角色和断开回切。**验收：**实体听感和流路由一致，回切内置扬声器/麦克风不挂起。 |

### 传感器

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| SENSOR-01 · P2 | 加速度、陀螺仪、磁力及罗盘新鲜样本 | 历史同机七/八通道 [V9-AUDIT] | 部分证据／仍有缺口 [W1]、[W6C]、[LIVE]、[REBOOT18]、[HADK11] | 亮屏两轮获得四路递增样本。继续核对运动方向和标定。**验收：**每类时间戳递增且值随动作变化，不能只以 SensorFW active 通过。 |
| SENSOR-02 · P2 | 方向与自动旋转 | 方向样本，完整 UI 联动不足 [V9-AUDIT] | 部分证据／仍有缺口 [W6C]、[LIVE]、[REBOOT18]、[HADK11] | 方向回调分别为 4 和 3 次，待前台应用旋转验收。**验收：**新鲜方向值和实际页面旋转一致，原锁定偏好恢复。 |
| SENSOR-03 · P2 | 环境光、自动亮度和距离感应 | ALS/距离样本，完整策略联动不足 [V9-AUDIT] | 部分证据／仍有缺口 [W1]、[W6C]、[LIVE]、[REBOOT18]、[HADK11]、[RC1-SSC]、[RC1-ALS]、[RC1-HW]、[MERGE-ACT]、[ALS19]、[ALS19-MCE]、[ALS19-CHECK]、[ALS19-ACT]、[ALS19-POST]、[BINDER19]、[BINDER19-IN]、[BINDER19-OUT]、[BINDER19-AUDIT]、[BINDER19-POST]、[NOW19]、[NOW19-ALS]、[NOW19-UI]、[NOW19-CHAN]、[NOW19-LCK]、[QALS]、[QALS-ABI]、[QALS-CTRL]、[QALS-ON]、[QALS-REP]、[QALS-CHIP]、[QALS-SIM]、[QALS-END]、[D20]、[D20-READ]、[I20-LUX]、[B20-PROCS]、[B20-DISPLAY] | 光感、Qt 和 MCE 各层已加载，熄屏返回时间戳 0 的零值。非零光照、遮挡及真实背光变化仍待验证。**验收：**不接受固定旧值；真实动作到普通用户样本及实际 UI/屏幕策略闭环。 |
| SENSOR-04 · P2 | SSC/SLPI 启动、按需请求与退出 | SSC/SLPI 接入与同机历史 [V9-AUDIT] | 部分证据／仍有缺口 [LIVE]、[RECOVERY]、[DAILY18]、[REBOOT18]、[HADK11]、[RC1-SSC]、[RC1-HW]、[ALS19]、[ALS19-MCE]、[ALS19-ACT]、[BINDER19-IN]、[BINDER19-POST]、[NOW19]、[NOW19-CHAN]、[NOW19-ALS]、[QALS]、[QALS-CHIP]、[QALS-REP]、[QALS-GUARD] | 确认 SSC 光感打开及关闭，8 个 Qt 接口注册和释放正常。待真实动作、非零照度和深睡后恢复。**验收：**不用重启 SLPI 补救；请求结束无泄漏，其他 remoteproc 保持运行。 |

### 相机

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| CAMERA-01 · P2 | 主摄、前摄、超广角取景与 JPEG | 前后 Camera3 帧历史；v9 完整三镜矩阵不足 [V9-AUDIT] | 已有当前路线证据／本轮待复验 [W11H]、[LIVE]、[DAILY18-HAL]、[PCM9-CAM] | 按三颗实际传感器逐一复验新鲜取景、快门和解码。**验收：**每镜头实际文件/帧均非测试假图，分辨率与当前 sensor 对应。 |
| CAMERA-02 · P2 | 方向、前摄镜像、JPEG/EXIF 一致性 | 方向/EXIF 实现及部分历史，完整矩阵不足 [V9-AUDIT] | 部分证据／仍有缺口 [W11D]、[W11F]、[W11H]、[DAILY18-HAL]、[PCM9-CAM] | 用可辨方向的目标分别检查预览与保存结果；不能只验证追加角度。**验收：**前后摄横竖屏画面正确，预览镜像及保存/元数据符合实际行为。 |
| CAMERA-03 · P2 | H.264/AAC 录像、录音与文件结束 | Camera3/MP4 实现，完整矩阵主要为 HVF [V9-AUDIT]、[V9-V8] | 已有当前路线证据／本轮待复验 [W11G]、[W11H]、[DAILY18-HAL]、[PCM9-CAM] | 正常 UI 有界录制并确认最终 moov/FD 关闭及全部解码。**验收：**真实 Mic PCM、AVC/AAC 两轨、帧序列和最终文件完整，停止无残留。 |
| CAMERA-04 · P2 | 0.6×–4× 统一缩放和裁切 | Camera3 crop/zoom 协议已交付 [V9-AUDIT] | 已有当前路线证据／本轮待复验 [W11G]、[W11H]、[DAILY18-HAL]、[PCM9-CAM] | 跨 1× 自动切镜与录像中固定 sensor 分开验证；核对预览与实拍裁切。**验收：**同一手势目标在 UI/HAL/输出一致；不把数字裁切宣称光学融合。 |
| CAMERA-05 · P1 | 主摄连续/选点 AF、马达与对焦结果 | vendor focus 控制已实现，实体 AF 证据不足 [V9-AUDIT] | 部分证据／仍有缺口 [W11H]、[LIVE]、[DAILY18-AF]、[DAILY18-CAM]、[DAILY18-HAL]、[DAILY18-RESULT]、[PCM9-CAM]、[DAILY11]、[DAILY11-AF]、[DAILY11-CAM]、[B20-CAM] | HAL 15 的运行库与磁盘摘要一致，1 个提供进程和 3 个 ISP 均匹配。未取景，选点、近远切换和成像清晰度待验。**验收：**同一 scan 的算法结果、硬件读回和实际清晰度一致，禁止伪完成。 |
| CAMERA-06 · P2 | 切镜、Cover 恢复、有限待机与耗电 | 预热/恢复实现和部分历史 [V9-AUDIT] | 部分证据／仍有缺口 [W11E]、[W11G]、[W11H]、[DAILY18]、[REBOOT18]、[DAILY18-HAL]、[PCM9-CAM]、[DAILY11]、[DAILY11-AF]、[DAILY11-CAM] | 八轮开流均有关闭记录，后台三颗传感器和马达均休眠。需验证新版服务和前后台恢复。**验收：**同 PID、generation 正确、无旧帧；资源超时后真正 suspended。 |
| CAMERA-07 · P3 | 相机权限、MDM、闪光和灯光清理 | 授权/MDM/闪光实现与来宾验收 [V9-AUDIT]、[V9-V8] | 部分证据／仍有缺口 [W10A]、[W11H]、[LIVE]、[DAILY18-HAL]、[PCM9-CAM] | 验证正常授权及撤回、真实闪光时序和异常退出清理；避免已知崩溃 dumpsys 路径。**验收：**无授权不能采集；退出后灯灭、Mic 关闭且系统桌面保持。 |

### 设备锁与指纹

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| FP-01 · P1 | Goodix/Gatekeeper/KeyMint/RPMB 准备 | Goodix/Gatekeeper/KeyMint 与 RPMB 打包/历史 [V9-AUDIT] | 部分证据／仍有缺口 [LIVE]、[UX-PROVIDERS]、[FP-VOLUME]、[IMPLEMENTED-W1]、[FP-READY]、[DAILY18-FP]、[REBOOT18]、[DAILY11]、[DAILY11-FP]、[ROOT19] | 空根安装临时映射已消除账号缺失告警，待验证首次启动后的目录权限、设备锁和实体匹配。**验收：**后端和设备锁接口真实兼容；active 状态只算准备通过。 |
| FP-02 · P2 | 指纹注册、取消与删除模板 | 早期同机注册恢复确认；精确 v9 ZIP 仍不完整 [V9-AUDIT]、[V9-V8] | 需用户实体操作 [LIVE]、[UX-PROVIDERS]、[FP-VOLUME] | 使用获准的测试指纹，验证注册进度、取消和删除，再由用户决定保留模板。**验收：**真实注册/取消/删除改变模板计数与 UI，不记录生物特征。 |
| FP-03 · P2 | 指纹匹配、错误手指拒绝和锁屏解锁 | 历史指纹支持，完整匹配正反例不足 [V9-AUDIT] | 需用户实体操作 [LIVE]、[UX-PROVIDERS]、[FP-VOLUME] | 分别用已注册/未注册手指，验证传感器事件、匹配结果和真实锁屏。**验收：**正确指纹解锁、错误指纹保持锁定；不得由模拟 DBus 成功代替。 |
| FP-04 · P2 | PIN 回退、失败限制及重启后首次解锁 | PIN/首次解锁来宾；完整实体矩阵不足 [V9-V8]、[V9-AUDIT] | 需用户实体操作 [LIVE]、[UX-PROVIDERS]、[FP-VOLUME] | 用用户同意的测试 PIN 验证指纹不可用回退和重启后的凭据策略。**验收：**真实 PIN 路径可用，失败限制正确，重启后不绕过首次解锁策略。 |

### 其他硬件

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| EXTRA-01 · P4 | NFC 开关、标签读取与按需退出 | 控制器接入，标签事务缺统一实机结果 [V9-AUDIT] | 需测试配件 [W6C]、[LIVE] | 用已知测试标签取得真实事务，再验证设置开关和退出。**验收：**标签内容/类型测试结果与状态变化一致；开关成功不等于标签通过。 |
| EXTRA-02 · P2 | 手电筒、设置入口和清理 | 灯控实现/历史，光学验收不完整 [V9-AUDIT]、[V9-V8] | 部分证据／仍有缺口 [UX-PROVIDERS]、[W6C]、[LIVE]、[MERGE-LED] | 确认现有 Marble 设置 provider 替代旧 flashlight 包；验证实际光输出和关闭。**验收：**原版设置入口有效、实体灯亮灭、超时/退出回到关闭。 |
| EXTRA-03 · P2 | NGFD 振动、触感和强度 | 同机振动恢复与 NGFD 插件 [V9-AUDIT] | 部分证据／仍有缺口 [W11D]、[W11E]、[LIVE] | 对应正常 ngfd 事件、驱动波形与用户触感，保持原有短效配置。**验收：**真实电机动作与指定时长/幅度相符；非仅 ioctl 返回成功。 |
| EXTRA-04 · P4 | 红外 NEC 发送与实体接收 | IR 模块/配置，外置接收闭环不足 [V9-AUDIT] | 隔离／禁止直接重试 [W1]、[W6C]、[LIVE]、[IR19]、[ROOT19] | 维持模块和服务双重隔离。解释红外发射导致复位的原因，并具备恢复条件后再评估实测。**验收：**无复位、正确 NEC 波形和接收结果；节点不存在不能记红外功能通过。 |

### 定位

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| GNSS-01 · P2 | HIDL/GeoClue 授权、开关和按需生命周期 | v8 mock Binder 生命周期通过 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [W11E]、[LIVE]、[INIT19]、[INIT19-POST]、[HWAPI19-HAL]、[HWAPI19-END]、[LAUNCH9]、[LAUNCH9-API]、[LAUNCH9-AFTER]、[S210]、[S210-LIVE] | 原厂 init 已在独立环境启动 IHealth。生产客户端仍在等待，定位请求、权限及退出待验。**验收：**实际请求激活、关闭/空闲退出，无重启循环；本轮被动探针已修正。 |
| GNSS-02 · P4 | 真实卫星定位与恢复 | 没有新版实体定位通过证据 [V9-AUDIT] | 需定位环境 [W11E]、[LIVE] | 在窗边或室外获准测试，取两次新鲜有效定位并关闭服务。**验收：**新鲜时间戳、可用卫星与有效解；只保留结果类别，不保存个人坐标。 |

### 媒体与图库

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| MEDIA-01 · P3 | 硬件 H.264 编解码与软件回退 | Droidmedia/软件回退实现，VPU 实体矩阵不足 [V9-AUDIT]、[V9-V8] | 部分证据／仍有缺口 [W11G]、[W11H]、[HADK11]、[RC1-IRIS]、[RC1-MP4]、[RC1-SW]、[RC1-APP]、[RC1-ABI] | H.264 硬编解码、1080p MP4 跳转、屏蔽节点后软件回退和 Qt 后端通过。复验真实图库、长视频及固件告警。**验收：**完整帧解码/编码与实际播放正常；不把枚举出的 codec 当硬件通过。 |
| MEDIA-02 · P2 | FLAC/网络媒体、暂停/恢复与长流 | 媒体实现；QQ Music 停滞曾修环境 [V9-AUDIT] | 部分证据／仍有缺口 [W1]、[W6C]、[AUDIO-REVIEW]、[RC1-MP4]、[RC1-APP] | 本地无声 MP4 暂停、恢复与连续跳转通过。继续核对长流、网络恢复和 FLAC，遵守音频限制。**验收：**超过历史卡死窗口后继续推进，暂停/恢复/前后台正确，听感无噪声。 |
| MEDIA-03 · P2 | Gallery、Tracker 索引和新媒体可见性 | Tracker 历史修复及 Gallery 扩展来宾 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [UX-PACKAGES]、[LIVE]、[RC1-APP]、[GAL19]、[GAL19-BASE]、[GAL19-ORIG]、[GAL19-FIX]、[GAL19-AGAIN]、[GAL19-ROLL]、[GAL19-CHECK]、[GAL19-PIX]、[GAL19-END] | 隔离原版图库模型已跟随导入、归类、重命名与移除。生产 thumbnaild 已加载修正版，JPEG 请求、删除源图后的旧缓存拒绝及测试清理均通过。生产回退事务通过试运行。待正常启动、可见贴图与媒体权限。**验收：**真实新媒体进入 Gallery、缩略图/权限正确，删除同步，无扩展导入错误。 |

### USB 与访问

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| USB-01 · P3 | 原版 MTP 往返和锁屏访问策略 | MTP/设备锁模拟 UDC 来宾，真实 ECM 可用 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [W6C]、[LIVE]、[MTP19]、[MTP19-RAW]、[USBNS19]、[CHARGE19]、[TYPEC19]、[TYPEC19-POST]、[NOW19]、[NOW19-MTP]、[NOW19-STATE]、[S210-LOG]、[S210-DIST] | 新账号 MTP 组及媒体链接在两轮临时安装通过。待实体传输、锁屏限制和断连恢复。**验收：**实体线缆往返及策略正确，退出后同 boot ID 的 ECM/SSH 恢复。 |
| USB-02 · P2 | 离线开发者模式、ECM、SSH 与回退 | 开发者模式/SSH 来宾及 ECM 同机历史 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [BOOT-RESULT]、[LIVE]、[RESCUE19]、[SLOTS19]、[USBLVM19]、[USBLVM19-REP]、[MTP19]、[MTP19-RAW]、[USBNS19]、[TYPEC19-RPM]、[TYPEC19-POST] | 隔离新包保留单个开发者项，实际服务未激活。待真实授权、网卡选择、重连与回退。**验收：**模式、实际 UDC 与访问策略对应；断链可按已审阅方法恢复。 |
| USB-03 · P3 | 实体拔插、充电模式和重连 | 实体 USB 历史；最终矩阵不足 [V9-AUDIT] | 需用户实体操作 [LIVE]、[RESCUE19]、[SLOTS19]、[MTP19]、[MTP19-RAW]、[USBNS19]、[CHARGE19]、[TYPEC19]、[TYPEC19-IN]、[TYPEC19-RPM] | 真机数据控制器为 default。已修正未识别 C 供电的候选，待验证真实 Type-C 角色变更、线缆插拔和重新枚举。**验收：**充电/访问状态与选择一致，重连不改变 boot ID、不丢用户设置。 |

### 打包与回归

| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |
| --- | --- | --- | --- | --- |
| RELEASE-01 · P1 | V9 provider 对齐、文件归属和包完整性 | 23 适配包/763 RPM 的发布清单 [V9-RELEASE]、[V9-V8]、[V9-AUDIT] | 已知问题未解决 [UX-PACKAGES]、[UX-PROVIDERS]、[LIVE]、[IMPLEMENTED-W1]、[DAILY18]、[DAILY18-CAM]、[DAILY18-KEY]、[REBOOT18]、[DAILY18-RESULT]、[PCM9-BOOT]、[PCM9-DAILY]、[DAILY11]、[DAILY11-VERIFY]、[DAILY11-BASE]、[HADK11]、[RC1-TX]、[RC1-HW]、[RC1-BUILD]、[RC1-LOAD]、[MERGE]、[MERGE-ROLL]、[MERGE-PSI]、[V3PACK19]、[ROOT19]、[CLEAN19]、[DEFAULTS19]、[TYPEC19-48]、[TYPEC19-POST]、[PKG19]、[PKG19-TRIAL]、[PKG19-49]、[FULL9]、[FULL9-PKGS]、[FULL9-DELTA]、[S210-DONOR]、[S210-META]、[S210-DIST]、[R20]、[R20-RAM]、[R20-READ]、[D20-PKG]、[HADK2-OFFLINE]、[HADK2-HALIUM]、[INIT-POLICY]、[INIT-POLICY-RPM] | 候选合并根的 37,236 个路径及 7,861 个属性读回一致。运行系统有 800 条包头。候选的 40 行 RPM 差异、增量组合和旧内核模块来源仍需核对。**验收：**各保留/替代/缺失项有理由和 provider；全量 RPM 差异可解释且可重建。 |
| RELEASE-02 · P3 | 官方应用源、Store、SSU 和离线工具 | 正式源/离线开发工具交付及来宾 [V9-V8]、[V9-AUDIT] | 部分证据／仍有缺口 [UX-PACKAGES]、[LIVE]、[RC1-HW]、[RC1-TX]、[MERGE]、[REPOS19]、[ROOT19]、[CSD19]、[CSD19-HW]、[CSD19-TEST]、[CSD19-TRIAL]、[CSD19-CHECK]、[CSD19-END] | 四个仓库签名和 742 个 RPM 已核验。补齐 OBS 和工程包信任链、历史单包公钥、设备配置原件，验证商店与 OTA。**验收：**无需覆盖稳定包，签名/哈希/依赖正确；不收集账户凭据。 |
| RELEASE-03 · P5 | 可复现构建、升级/回退和最终矩阵 | 可复现/Recovery 来宾通过；完整实机资格 false [V9-RELEASE]、[V9-V8] | 部分证据／仍有缺口 [W11H]、[RECOVERY]、[BOOT-RESULT]、[DAILY18-RESULT]、[PCM9-BOOT]、[PCM9-DAILY]、[HADK11]、[RC1-TX]、[RC1-ABI]、[RC1]、[RC1-BUILD]、[RC1-LOAD]、[RC1-HYBRIS]、[RC1-QEMU]、[RC1-ABI2]、[MERGE]、[MERGE-BOOT]、[MERGE-ROLL]、[MERGE-PSI]、[KGSL19]、[KGSL19-RAW]、[KGSL19-FINAL]、[RESCUE19]、[SLOTS19]、[USBLVM19]、[USBLVM19-REP]、[MTP19]、[MTP19-RAW]、[QUOTA19]、[FS19]、[SLEEP19]、[WAKETIMER19]、[WAKEFIX19]、[V3PACK19]、[ROOT19]、[LAYOUT19]、[CLEAN19]、[TYPEC19]、[TYPEC19-48]、[TYPEC19-POST]、[THERM19-FIT]、[ALS19-MCE]、[ALS19-CHECK]、[ALS19-48]、[ALS19-POST]、[ALS19-AUDIO]、[PKG19]、[PKG19-RPM]、[PKG19-49]、[PKG19-END]、[HOLD19]、[HOLD19-LAYOUT]、[KMSG19-ARCH]、[KMSG19-UNDO]、[TEMP8-UNDO]、[TEMP8-DISK]、[TEMP8-PAIR]、[TEMP8-REBASE]、[TEMP8-CHECK]、[TEMP8-END]、[LAUNCH9]、[LAUNCH9-CHECK]、[LAUNCH9-UNIT]、[LAUNCH9-PKG]、[LAUNCH9-END]、[PAIR9]、[PAIR9-ROOT]、[PAIR9-PROFILE]、[PAIR9-FIT]、[PAIR9-REV]、[RAM9]、[RAM9-CHECK]、[RPM9]、[RPM9-RUN]、[RPM9-UNDO]、[RPM9-CHECK]、[RPM9-END]、[FULL9]、[FULL9-FIRST]、[FULL9-REPEAT]、[FULL9-CHECK]、[FULL9-END]、[NOW19]、[NOW19-REV]、[S210-TX]、[S210-DIST]、[S210-END]、[R20]、[R20-RAM]、[R20-FS]、[D20-TEMP]、[D20-END]、[HADK2-OFFLINE]、[HADK2-HALIUM]、[INIT-POLICY]、[INIT-POLICY-RPM]、[INIT-UNDO]、[INIT-UNDO-LOG]、[INIT-UNDO-AFTER]、[FIT20-READ] | 已清除失败试装的临时挂载。独立挂载空间的中断和正常撤包均无残留。184 项启动子集回退后本机测试盘逐字节一致。待完整解包、签名、实体启动和掉电恢复。**验收：**原包/模块/配置可重建，关键功能逐行具证据；未完成项明确列出，不宣称完整等价。 |

## 23 个旧适配包的当前承接

这张表解释实现归属变化；包存在不表示行为通过。旧 GKI 模块和 .22 RPM 不直接移植到 7.2.8/.26。

| V9 包 | 当前承接 / 差异 | 对应验收 |
| --- | --- | --- |
| adaptation-marble-audio-1.0-3.marble1.aarch64.rpm | halium-audio 56.6、voicecall 56.7、候选 11 和音量键 4 已加载。按用户要求保持当前组合。 | AUDIO-01、AUDIO-02、AUDIO-03、AUDIO-04、AUDIO-05、AUDIO-06、AUDIO-07、AUDIO-08、AUDIO-09、CELL-05 |
| adaptation-marble-bluetooth-1.0-1.marble1.aarch64.rpm | halium-bluetooth56 / 当前 BlueZ 和硬件 HCI；配对音频仍待实测 | BT-01、BT-02、BT-03 |
| adaptation-marble-bootctrl-1.0-1.marble1.aarch64.rpm | std19 中的原生 A/B checker + 当前恢复材料；旧属性生成器禁用 | BOOT-01、BOOT-02、BOOT-03 |
| adaptation-marble-camera-1.0-6.marble1.aarch64.rpm | 相机基础包 56.5.1 已消除三项历史差异，取景器 56.9.7、镜头驱动 2、HAL 15 已安装，当前进程运行 HAL 14 | CAMERA-01、CAMERA-02、CAMERA-03、CAMERA-04、CAMERA-05、CAMERA-06、CAMERA-07、RELEASE-01 |
| adaptation-marble-fingerprint-1.0-5.marble1.aarch64.rpm | halium-fingerprint56.8、Sailfish fpd/binder、当前 encsfa/nemodevicelock；hardware-capabilities1 已恢复指纹能力声明；实体注册/匹配仍待验 | FP-01、FP-02、FP-03、FP-04 |
| adaptation-marble-gnss-1.0-3.marble1.aarch64.rpm | halium-gnss56.10.1 / marble-official-gnss.service；GeoClue 按需，实际卫星 fix 未通过 | GNSS-01、GNSS-02 |
| adaptation-marble-graphics-1.0-7.marble1.aarch64.rpm | halium-hwc2-session + cover-alpha56.10 + std19/startup2；旧 KMS/direct Qt 负载不是当前直接复制目标 | DISPLAY-01、DISPLAY-02、DISPLAY-03、DISPLAY-04 |
| adaptation-marble-hal-runtime-1.0-2.marble1.aarch64.rpm | droid-config-halium-marble + std19 的 Android12.1 runtime/mount 生命周期；当前不是旧 standalone EROFS 启动路线 | BOOT-01、SENSOR-04、FP-01、RELEASE-03 |
| adaptation-marble-haptics-1.0-3.marble1.aarch64.rpm | halium-vibrator56.1、原版 NGFD 与 Marble 驱动路径 | EXTRA-03、AUDIO-07 |
| adaptation-marble-ir-1.0-2.marble1.noarch.rpm | halium-ir56.1 已安装但发送隔离；lirc0 不存在是护栏，不是功能等价 | EXTRA-04 |
| adaptation-marble-modem-1.0-5.marble1.aarch64.rpm | halium-modem + official IMS + physical-radio + native voicecall；双向 SMS/多卡矩阵仍缺完整证据 | CELL-01、CELL-02、CELL-03、CELL-04、CELL-05、CELL-06 |
| adaptation-marble-nfc-1.0-1.marble1.aarch64.rpm | halium-nfc56 / nfcd；开关接入已有，真实标签待验 | EXTRA-01 |
| adaptation-marble-power-1.0-2.marble1.aarch64.rpm | battery56.2 + dt2w56.1 + std19 的 MCE 配置；真实 deep 与 v9 s2idle 分开验证 | INPUT-02、INPUT-03、INPUT-04、DISPLAY-02、POWER-01、POWER-02、POWER-03、POWER-04、POWER-05 |
| adaptation-marble-sensors-1.0-1.marble1.aarch64.rpm | halium-sensors56 / SensorFW / SSC-SLPI；当前新鲜样本及 UI 联动仍需复验 | SENSOR-01、SENSOR-02、SENSOR-03、SENSOR-04 |
| adaptation-marble-usb-moded-1.0-5.marble1.aarch64.rpm | 原版 usb-moded + droid-config-halium-marble/std19 的原生 configfs/ECM/MTP；不装旧 UDC 配置 | USB-01、USB-02、USB-03 |
| droid-config-marble-1.0-9.marble1.aarch64.rpm | droid-config-halium-marble + std19；pinyin-compat2 保留五路径并修正编辑器切换，http1-compat1 纳管环境配置，hardware-capabilities1 恢复指纹/按键声明 | UX-02、UX-03、UX-04、UX-06、RELEASE-01 |
| droid-hal-marble-kernel-modules-1.0-3.marble1.aarch64.rpm | 匹配 Linux7.2.8 的模块树及私有相机/音频模块；旧5.10模块不可混装 | BOOT-01、RELEASE-01、RELEASE-03 |
| gstreamer1.0-droid-0.20260928.0-2.marble1.aarch64.rpm | 当前 gst-droid/native-camera-hal14 与独立 VF 路线；原版 .22 包名缺失不能直接判媒体缺失。RC1 单独验证了 Iris V4L2 和图库专用 GStreamer H.264 路径，Android 录像与 Codec2 仍需独立验证 | CAMERA-03、CAMERA-06、MEDIA-01、MEDIA-02 |
| marble-droidmedia-0.20260902.0-3.marble1.aarch64.rpm | 当前 Android cameraserver/DroidMedia 与 native-camera-hal14 的配套实现；真实 codec/应用行为继续验收。RC1 单独验证了 Iris V4L2 和图库专用 GStreamer H.264 路径，Android 录像与 Codec2 仍需独立验证 | CAMERA-03、MEDIA-01、MEDIA-02 |
| marble-flashlight-1.0-1.aarch64.rpm | halium-torch56 已提供 marble-r54-flashlight 设置入口和 DBus provider，承接旧官方 flashlight 设置包 | EXTRA-02、CAMERA-07 |
| marble-mesa-egl-compat-1.0-1.marble1.noarch.rpm | 当前 HWC2/libhybris 和正式 Qt 图形路径；旧兼容 metapackage 不直接迁移 | DISPLAY-01、DISPLAY-04、UX-01 |
| patterns-sailfish-device-adaptation-marble-1.0-2.marble1.noarch.rpm | 当前显式 .26/7.2.8 依赖与 payload 清单；用功能映射验收而非强装旧 pattern | RELEASE-01、RELEASE-03 |
| patterns-sailfish-device-configuration-marble-1.0-1.marble1.noarch.rpm | 当前 droid-config-halium-marble/std19 与正式 UX 清单；源/升级策略另验 | UX-01、RELEASE-01、RELEASE-02 |

## 需要实体条件的项目

- 已知蓝牙配件/对端、TRS/TRRS 耳机、NFC 标签和红外接收端；第二 SIM 与 VPN 配置仅在用户愿意提供测试条件时使用。
- 指纹/PIN 由用户操作，不采集模板/密码；定位需要窗边或室外，深睡需要允许 USB 断开及备用恢复。先前暂缓的深睡与定位安排继续保留。
- 电话、短信、录音、每组出声、可能断开访问的操作，沿用用户此前逐轮确认要求；其它只读检查、源码修正、离线构建和可审阅候选持续推进。

## 证据索引

- [V9-RELEASE]：[V9 发布清单（完整实机资格为 false）](</Users/zerox/WorkSpace/Sailfish OS/work/builds/release-v9/release-manifest.json>)（historical-manifest）。
- [V9-V8]：[V9 继承的 v8 来宾/打包验收](</Users/zerox/WorkSpace/Sailfish OS/work/reports/build-release-v8.md>)（historical-guest）。
- [V9-AUDIT]：[V7–V9 同机历史与文件归属审计](</Users/zerox/WorkSpace/Sailfish OS/work/reports/audit-v7-historical-gaps.md>)（historical-mixed）。
- [LIVE]：[本轮实机只读 inventory](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/v9-parity-current-inventory-complete.log)（current-readiness）。
- [UX-PACKAGES]：[V9 官方 UX 包名对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/official-ux-comparison.json)（package-inventory）。
- [UX-PROVIDERS]：[当前中文输入/HTTP/设备锁 provider 只读对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/v9-parity-ux-providers.log)（current-readiness）。
- [BOOT-RESULT]：[启动画面第二版实机通过](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-feedback-20261216/ACTUAL-R2-RESULT.md)（current-physical）。
- [RECOVERY]：[安全基线实际恢复与重启结果](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-staging-20261220/retained/wave11i-ui-audio-ozwpswhz/readonly-rescue/live-recovery-20261216-194851/RECOVERY-RESULT.md)（current-physical）。
- [W1]：[媒体/蓝牙/传感器早期实机边界](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE1-FIX-REPORT.md)（historical-current-route）。
- [W6C]：[较早整机十二域回归与未完成项](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE6C-VERIFICATION-REPORT.md)（historical-current-route）。
- [W8F]：[通话与 Mic/功放恢复证据](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE8F-MIC-PROOF-AND-AMP-FIX-REPORT.md)（historical-current-route）。
- [W10A]：[正常应用/亮灭/终端与相机证据](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE10A-POLISH-FIXES-REPORT.md)（historical-current-route）。
- [W11B]：[MCE 坐标与真实 evdev 验证边界](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11B-FIXES-AND-VERIFY-REPORT.md)（historical-current-route）。
- [W11D]：[原生容量与音频/相机/重启回归](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11D-FINAL-VERIFICATION.md)（historical-current-route）。
- [W11E]：[GNSS 生命周期与切镜、深睡边界](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11E-FINAL-VERIFICATION.md)（historical-current-route）。
- [W11F]：[用户要求的后摄 180° 修正及视觉边界](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11F-FINAL-VERIFICATION.md)（historical-current-route）。
- [W11G]：[统一缩放和 Cover 相机回归](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11G-UNIFIED-ZOOM-VERIFICATION.md)（historical-current-route）。
- [W11H]：[主摄 AF、电量、有限待机最新实机证据](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11H-CAMERA-POWER-VERIFICATION.md)（historical-current-route）。
- [AUDIO-REVIEW]：[当前噪声待解决与候选 4 恢复验证方案](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-resume-20261216/REVIEW.md)（pending-candidate）。
- [FP-VOLUME]：[指纹与音量按键本轮只读准备状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/v9-parity-fingerprint-volume-readiness.log)（current-readiness）。
- [PINYIN-CANDIDATE]：[五路径拼音恢复包与手机 dry run](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/pinyin-compat-20261216/rpm-review.json)（prepared-not-installed）。
- [IMPLEMENTED-W1]：[首批实际安装、激活与验证记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/docs/marble-v9-parity-implementation-wave1.md)（current-implementation-with-limits）。
- [FP-READY]：[修正后指纹普通用户/页面/能力准备检查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/implementation-wave1/parity-fingerprint-ready-final.log)（current-readiness-not-enrollment）。
- [WIFI-DATA]：[当前 Wi-Fi 绑定 HTTP/TLS 数据检查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/implementation-wave1/parity-current-wifi-data.log)（current-data-not-association）。
- [BOOT-REGRESSION]：[本轮启动全黑、MCE 重试修正版及根卷错误](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-feedback-regression-20261217/REVIEW.md)（current-regression-candidate-not-installed）。
- [BOOT-R3]：[跳过新备份后离线修复及 R3 启动画面实机通过](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-feedback-regression-20261217/ACTUAL-R3-RESULT.md)（current-physical-accepted）。
- [AUDIO5-RESULT]：[候选5实际顺序修正通过但用户确认噪声复发](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-resume-20261216/ACTUAL-CANDIDATE5-RESULT.md)（historical-current-route;acoustic-recurrence-confirmed）。
- [V9-POWER-AUDIT]：[V9供电/时钟/复位全链路静默对照与真实六profile回放](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-resume-20261216/v9-power-audit-20261216T182400Z/REPORT.md)（current-readonly-and-offline-source-test; electrical-cause-unproven）。
- [AUDIO6-V9-LIFECYCLE]：[V9复位/IRQ/启停候选6已部署；手动恢复音频后就绪，自动启动未通过、未试听](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-v9-lifecycle-20261217/ACTUAL-RESULT.md)（deployed-runtime-qualified-with-auto-boot-gap;acoustics-unverified）。
- [DAILY18]：[12 月 18 日实机状态和安装包完整性](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/parity/current.log)（phone-readiness）。
- [DAILY18-FP]：[普通用户可访问指纹服务，未读取指纹](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/parity/fp.log)（phone-readiness）。
- [DAILY18-WIFI]：[指定 wlan0 的 HTTP 和 HTTPS 往返](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/parity/wifi.log)（phone-data）。
- [DAILY18-KEY]：[音量插件与硬件路径安装结果](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/keys/installed4.log)（installed-pending-activation）。
- [DAILY18-QT]：[真实 Qt 输入插件，私有按键事件](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/keys/qt-test.log)（isolated-phone-test）。
- [DAILY18-PA]：[媒体与系统音量策略的隔离验证](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/keys/pulse-role.log)（isolated-phone-test）。
- [DAILY18-AF]：[对焦搜索离线验证](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/focus/search.json)（host-replay）。
- [DAILY18-INCIDENT]：[快门沙沙声复发及时间线](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/audio/RESULT.md)（user-and-device）。
- [DAILY18-TDM]：[候选 8 两端时钟和双功放验证](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-v9-tdm-20261218/RESULT.md)（deployed）。
- [DAILY18-BOOT]：[图形准备时序和下次启动修正](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hwc2-recovery-20261218/RESULT.md)（installed-pending-boot）。
- [DAILY18-CAM]：[相机 14 和音量首版安装记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/tx-apply.log)（installed-pending-activation）。
- [REBOOT18]：[本轮重启后后台清单](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/parity/new-boot.log)（real-phone-background）。
- [DAILY18-RESULT]：[日常使用修正和验收边界](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/RESULT.md)（real-phone-background）。
- [DAILY18-LIVE]：[桌面读键与音量状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/keys/after-reboot.log)（real-phone-background）。
- [DAILY18-HAL]：[HAL 14 相机服务实载摘要](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/live-runtime.log)（real-phone-background）。
- [DAILY18-GPU]：[显示准备与桌面接管](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/background-after.log)（real-phone-background）。
- [DAILY18-STATE]：[系统与用户服务复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/background-verify.log)（real-phone-background）。
- [PCM9-REPORT]：[音频候选 9 和分声道对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/RESULT.md)（verified-activation）。
- [PCM8-APP]：[候选 8 的三轮诊断 App 噪声时间线](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/timeline.json)（user-feedback-and-log）。
- [PCM9-LIVE]：[新启动的音频模块、时钟与功放](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/live.log)（actual-loaded-build）。
- [PCM9-DAILY]：[候选 9 的整机后台状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/daily.log)（readiness-only）。
- [PCM9-KEYS]：[音量键和主音量接口](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/keys.log)（input-and-api-only）。
- [PCM9-BOOT]：[本次开机服务、内核告警和图形状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/boot-state.log)（system-health）。
- [PCM9-CAM]：[候选 9 启动后相机进程的实载文件校验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/runtime.log)（loaded-runtime）。
- [PCM9-MANUAL]：[分声道对照播放与听感标记](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/compare-latest.json)（manual-test-log）。
- [PCM9-MARKS]：[真实听感标记、声道和时序偏差对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/MANUAL.md)（user-and-log）。
- [TDM10]：[候选 10 实机报告](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/RESULT.md)（device-report）。
- [TDM10-LIVE]：[候选 10 实际驱动与外放配置](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/check-live.log)（loaded-runtime）。
- [TDM10-ACDB]：[V9 媒体路由、时隙与数据线](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/media-map.json)（offline-comparison）。
- [TDM10-BOOT]：[候选 10 启动与后台状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/probe-daily-readiness.log)（system-health）。
- [TDM10-GPU]：[本次首次图形准备失败与备用流程恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/graphics/RESULT.md)（diagnostic-report）。
- [TDM10-KEYS]：[桌面的音量输入与档位](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/keys.log)（loaded-runtime）。
- [TDM10-CAM]：[相机进程实际加载的库](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/runtime.log)（loaded-runtime）。
- [TDM10-HEARING]：[候选 10 首轮噪声与后续正常外放的对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/manual-1950/RESULT.md)（manual-test-log）。
- [REOPEN-10]：[正常与噪声实机对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/RESULT.md)（device-report）。
- [REOPEN-REG]：[两颗功放原有读写与送音顺序](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/paired.json)（trace）。
- [REOPEN-GAIN]：[独立音量修正的 48 组模拟](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/gain-only-host.json)（offline-comparison）。
- [TOP11]：[候选 11 安装和实机复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/ACTIVATION.md)（system-health）。
- [TOP11-LIVE]：[实际驱动和双功放停流记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/live-recheck.log)（system-health）。
- [TOP11-BOOT]：[候选 11 启动状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/probe-daily-readiness.log)（system-health）。
- [TOP11-MANUAL]：[候选 11 分声道十轮与八次功放启停对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/manual-2027/RESULT.md)（manual-test-log）。
- [DAILY11]：[保留音频候选 11 的日常功能更新](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/RESULT.md)（report）。
- [DAILY11-VERIFY]：[启动、软件包和文件系统核验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/final-check.log)（runtime）。
- [DAILY11-AUDIO]：[音频驱动与桌面进程保持不变](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/probe-preserved-audio11.log)（runtime）。
- [DAILY11-BOOT]：[启动结果留存与定时补采](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/boot/apply.log)（runtime）。
- [DAILY11-B]：[B 槽三分区与已知摘要对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/final-b-slot-readonly.log)（read-only）。
- [DAILY11-HOME]：[实际挂载、应用环境与卡片插件](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/features.log)（read-only）。
- [DAILY11-QUOTA]：[用户配额和服务状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/keep.log)（read-only）。
- [DAILY11-PY]：[两个拼音布局的隐藏输入和延迟选词检查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/pinyin/updated.log)（isolated-editor）。
- [DAILY11-AF]：[主摄 HAL 14 扫描与确认记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/af/hal14-session.json)（device-log）。
- [DAILY11-CAM]：[磁盘与运行库版本核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/runtime-ids.log)（runtime）。
- [DAILY11-BASE]：[相机基础包三处差异纳管](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/base/review.json)（package-delta）。
- [DAILY11-FP]：[普通用户的指纹服务访问](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/probe-fingerprint-readiness.log)（read-only）。
- [HADK11]：[HADK 清单、libhybris 和驱动核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hadk-after11-20261218/RESULT.md)（hardware-audit）。
- [RC1]：[当前 7 个真机增量包和待激活项](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/RESULT.md)（mixed-report）。
- [RC1-HW]：[7 包及上游文件校验、模块运行状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/system/installed-current.log)（phone-replay）。
- [RC1-MEM]：[真实内存与温度读取、临时 PSI 监听回收](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/sdk/live-candidate.log)（phone-replay）。
- [RC1-SIM]：[构建机中隔离的 MCE 和 DSME 总线回放](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/sdk/replay.log)（offline-validation）。
- [RC1-ALS]：[原版与新光感通道的隔离对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/als/comparison.json)（offline-validation）。
- [RC1-SSC]：[TCS3701 息屏直接采样](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/als/ssc-raw.log)（phone-replay）。
- [RC1-APP]：[QtMultimedia 和已安装图库配置的普通用户对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/video/cache-r2.log)（phone-replay）。
- [RC1-IRIS]：[Iris 硬编码和硬解码往返](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/video/first.log)（phone-replay）。
- [RC1-MP4]：[两个 GStreamer 播放器的硬件解码和连续跳转](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/video/installed-r2.log)（phone-replay）。
- [RC1-SW]：[屏蔽硬件节点时两种播放路径的软件回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/video/controls-r2.log)（phone-replay）。
- [RC1-ABI]：[Iris 原版模块完整复现与候选对照编译](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/kernel/r56.log)（offline-validation）。
- [RC1-TX]：[整组模拟事务与两轮独立安装卸载](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/system/combined-replay.log)（phone-replay）。
- [RC1-SYSTEM]：[当前启动、A 槽和文件系统](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/system/rc1-final.log)（phone-replay）。
- [RC1-AUDIO]：[音频候选 11 未更改](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/system/rc1-final-audio.log)（phone-replay）。
- [RC1-BUILD]：[板级 Image、1393 个模块、QEMU 与独立 RPM 实测](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-abi-20261218/README.md)（offline-kernel-verification）。
- [RC1-LOAD]：[版本校验、清单引用与同名模块核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-abi-20261218/guards.json)（offline-analysis）。
- [RC1-HYBRIS]：[libhybris 单独加载、窗口对象及图形缓冲回读](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hybris-closure-20261218/RESULT.md)（isolated-phone-test）。
- [RC1-POWER]：[休眠和看门狗的实机差异及离线测试](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-abi-20261218/POWER.md)（mixed-scope）。
- [RC1-ABI2]：[58,501 项模块导入校验及早期启动模块回放](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-abi-20261218/release-verification.json)（offline-kernel-verification）。
- [RC1-QEMU]：[7.2.8-marble-hadk1 的 QEMU 启动及正反例](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-abi-20261218/guest-final.log)（qemu-virt）。
- [MERGE]：[候选安装、脚本执行、回退与风险](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/RESULT.md)（integration）。
- [MERGE-BOOT]：[两次真实 LVM 激活及 systemd 交接](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-candidate-20261219/RESULT.md)（qemu-virt）。
- [MERGE-PM]：[MCE 自动休眠接口与新 ABI 启动](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-power-20261219/RESULT.md)（qemu-virt）。
- [MERGE-GPU]：[六个联动 RPM 和图形读回](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hybris-full-20261219/RESULT.md)（isolated-device）。
- [MERGE-SCREEN]：[桌面缩放、挖孔及镜头标记](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/display.log)（live）。
- [MERGE-ROLL]：[最终组合在真机临时根的 RPM 升降级](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/monitor/refreshed.log)（isolated-device）。
- [MERGE-HW]：[服务与电源状态复验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/post-current.log)（live）。
- [MERGE-ACT]：[温控、内存、光感激活状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/post-next-start.log)（live）。
- [MERGE-LED]：[原厂设备树的 LED 通道](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/factory-led.json)（factory-reference）。
- [MERGE-PSI]：[手机 PSI 两个监听器及真实热区正反对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/monitor/RESULT.md)（isolated-device）。
- [KGSL19]：[真实 KGSL 中断与修正版 Qt Wayland 复验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-handoff-20261219/RESULT.md)（isolated-device）。
- [KGSL19-RAW]：[独立渲染器的命令、像素与回退统计](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-handoff-20261219/reproducible.json)（isolated-device）。
- [KGSL19-FINAL]：[生产桌面仍用原厂 Adreno 驱动的检查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-handoff-20261219/release2-b/post.log)（live）。
- [RESCUE19]：[修正版启动与 12 类失败后的 USB 救援](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/rescue-20261219/RESULT.md)（qemu-virt）。
- [SLOTS19]：[A 槽前缀、GPT 和 B 槽全分区只读验证](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/rescue-20261219/slots02.log)（live）。
- [IPHB19]：[普通用户 IPHB 短定时通知、合并与取消](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/heartbeat-20261219/RESULT.md)（live）。
- [USBLVM19]：[双系统根安装、两种卷切换故障恢复与重新启动](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-archive-20261220/RESULT.md)（qemu-virt）。
- [USBLVM19-REP]：[独立磁盘复验和用户卷摘要复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-staging-20261220/retained/usb-lab-20261219-rollback/repeated.json)（qemu-virt）。
- [MTP19]：[真实系统的重复开发者模式和隔离进程修正](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/mtp-20261219/RESULT.md)（live-isolated）。
- [MTP19-RAW]：[手机临时根内两种程序和配置列表回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/mtp-20261219/phone4.log)（live-isolated）。
- [QUOTA19]：[真机匿名文件计费、回收与 QEMU 限额](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/quota-20261219/RESULT.md)（live-and-virt）。
- [USBNS19]：[Android init USB 规则和有效挂载边界](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/mtp-20261219/boundary.json)（live）。
- [FS19]：[7 种本地文件系统及 NFS4、SMB3 回环试验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/filesystems-20261219/RESULT.md)（live-and-virt）。
- [SLEEP19]：[MCE、DSME 和普通用户的 QEMU 挂起与定时唤醒](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sleep-20261219/RESULT.md)（qemu-virt）。
- [WAKETIMER19]：[实际 DSME 定时器与挂起统计](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sleep-20261219/capability.log)（live）。
- [WAKEFIX19]：[两种定时器处理方案的时间和降级对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sleep-20261219/timing.json)（qemu-virt）。
- [V3PACK19]：[48 包安装、降级及两次虚拟系统交接](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/combined-20261219/RESULT.md)（offline-and-virt）。
- [REPOS19]：[四仓库签名和 742 个 RPM 逐包核验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/signatures-20261219/RESULT.md)（offline）。
- [ROOT19]：[两次空根安装、厂商镜像与真实系统对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/RESULT.md)（offline-and-live）。
- [LAYOUT19]：[启动配置与异常回退测试](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/test-layout.json)（host-fixture）。
- [DT2W19]：[实体 Goodix 与 MCE 的只读配置和唤醒统计](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/marble-wake-20261219-052101.log)（live）。
- [DT2W19-CHECK]：[MCE 实际程序与候选包的双击配置核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/wake.json)（offline-and-live）。
- [IR19]：[红外隔离与 15 个系统服务状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/marble-boot-sources-20261219-051358.log)（live）。
- [CLEAN19]：[内核构建标识差异、26 项警告和中断范围](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/clean-kernel-20261219/RESULT.md)（offline）。
- [DEFAULTS19]：[空根 40 行校验差异归属和实机摘要](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/defaults.json)（offline-and-live）。
- [CHARGE19]：[普通供电、USB 状态及关机充电分支](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/charge-20261219/RESULT.md)（live-and-offline）。
- [TYPEC19]：[原版 Type-C 电源误判、修正与历史异常](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-supply-20261219/RESULT.md)（live-and-offline）。
- [TYPEC19-RPM]：[手机隔离安装、23 例原程序对照和回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-supply-20261219/usbc-rpm2-20261219-055502.log)（device-isolated）。
- [TYPEC19-IN]：[真机供电、数据角色和两个电源接口](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-supply-20261219/supply-20261219-054202.log)（live）。
- [TYPEC19-48]：[第 4 版 48 包手机临时根升级和回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-supply-20261219/integration/run1.log)（device-isolated）。
- [TYPEC19-POST]：[原服务、系统清单、临时目录和候选 11 复查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-supply-20261219/supply-final-20261219-055928.log)（live）。
- [THERM19]：[DSME 延迟测点、MCE 内存通知与温度通道核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/monitor-lifecycle-20261219/RESULT.md)（live-and-offline）。
- [THERM19-SIG]：[手机隔离进程与受控内存读数、真实温度](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/monitor-lifecycle-20261219/verified.json)（device-isolated）。
- [THERM19-ADC]：[八路原厂测点的设备树与主线模块证据](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/monitor-lifecycle-20261219/adc.json)（offline）。
- [THERM19-FIT]：[设备树观测候选与救援启动配对核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/monitor-lifecycle-20261219/board-verified.json)（offline）。
- [ALS19]：[独立环境光读取器、SensorFW 与两个 Qt 接口](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/RESULT.md)（device-isolated）。
- [ALS19-MCE]：[低负载构建、亮度对照及回退范围](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/POLICY.md)（mixed-report）。
- [ALS19-CHECK]：[七次隔离亮度对照和单包回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/verified-policy.json)（device-isolated）。
- [ALS19-48]：[第 6 版 48 包组合及回退记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/policy-joint/run.log)（device-isolated）。
- [ALS19-ACT]：[生产服务亮屏时的空快照及映射](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/mce6-live-20261219-074259.log)（live）。
- [ALS19-POST]：[两个临时根与生产进程、背光和光感对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/verified-joint.json)（mixed-report）。
- [ALS19-AUDIO]：[组合测试后候选 11 文件和进程复查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/mce6-after-20261219-074253.log)（live）。
- [BINDER19]：[Android 光感到 SensorFW 的实际传递与丢失点](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/als-binder-20261219/RESULT.md)（live-and-isolated）。
- [BINDER19-IN]：[正常会话与临时待机请求的传感器对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/als-binder-20261219/als-events2-20261219-080538.log)（live）。
- [BINDER19-OUT]：[转发实物样本后的私有 Qt 与 MCE 输出](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/als-binder-20261219/als-joined3-20261219-081254.log)（device-isolated）。
- [BINDER19-AUDIT]：[十轮时间戳对齐和 90 个反例](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/verified-binder.json)（offline）。
- [BINDER19-POST]：[系统服务、跟踪状态和音频候选 11 复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/als-binder-20261219/als-binder-final-20261219-081314.log)（live）。
- [INIT19]：[Android 容器启动循环、影响与试验范围](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/RESULT.md)（live-and-isolated）。
- [INIT19-POST]：[两类重复请求、客户进程和音频核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/init-post-20261219-082903.log)（live）。
- [INIT19-ROLL]：[七处覆盖的逐项回退和 LXC 解析](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/verified.json)（device-isolated）。
- [INIT19-CLASS]：[Android 启动类别、声明和潜在冲突](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/catalog.json)（offline）。
- [INIT19-WATCH]：[包含容器诊断的七项普通启动判定](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/boot-readiness-android.json)（measured）。
- [HWAPI19]：[原厂健康接口与两版容器配置](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-handoff-20261219/RESULT.md)（live-and-isolated）。
- [HWAPI19-HAL]：[六轮健康接口注册与 12 次电池读数](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-handoff-20261219/verified-health.json)（device-isolated）。
- [HWAPI19-CLASS]：[启动规则与第 2 版恢复路径](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-handoff-20261219/verified.json)（live-and-isolated）。
- [HWAPI19-RADIO]：[移动数据服务归属与第 3 版文件回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-handoff-20261219/verified-roles.json)（live-and-isolated）。
- [HWAPI19-END]：[原容器、服务与候选 11 复查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-handoff-20261219/final-status-20261219-090628.log)（live）。
- [PKG19]：[第 7 版规则交付与 49 包回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/RESULT.md)（live-and-isolated）。
- [PKG19-HOST]：[启动器归属和容器准备顺序](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/policy-inventory-20261219-091156.log)（live）。
- [PKG19-TRIAL]：[两次原生打包及隔离生成核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/verified.json)（device-isolated）。
- [PKG19-49]：[升级与基础根安装后双向回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/verified-joint.json)（device-isolated）。
- [PKG19-RPM]：[49 包联合事务原始记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/joint1/run.log)（device-isolated）。
- [PKG19-END]：[原系统的进程、启动和音频状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/delivery-final-20261219-092505.log)（live）。
- [INIT19-JOBS]：[等待脚本与 BootControl 父子进程记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/verified-progress.json)（live）。
- [INIT19-READY]：[容器进度与普通启动联合判定](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/boot-readiness-progress.json)（live）。
- [HOLD19]：[槽位确认时刻和试验根保护](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/confirmation-20261219/RESULT.md)（live-and-isolated）。
- [HOLD19-STATE]：[确认服务的同启动记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/confirmation-20261219/confirm-state-20261219-093535.log)（live）。
- [HOLD19-NATIVE]：[两轮条件检查和文件恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/confirmation-20261219/verified.json)（device-isolated）。
- [HOLD19-LAYOUT]：[实际启动链接与 34 步异常恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/confirmation-20261219/held-layout.json)（offline）。
- [WDT19]：[实机看门狗和 DSME 核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/watchdog-20261219/RESULT.md)（live-and-isolated）。
- [WDT19-LIVE]：[主线设备树与看门狗注册状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/watchdog-20261219/board-wdt3-20261219-095904.log)（live）。
- [WDT19-MODEL]：[看门狗恢复内存模型](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/watchdog-20261219/verified.json)（device-isolated）。
- [WDT19-BOARD]：[原厂和主线设备树、Lineage 运行记录与现用模块核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/watchdog-20261219/hardware.json)（live-and-isolated）。
- [WDT19-OWNER]：[DSME 实际程序、模块文件与候选 11](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/watchdog-20261219/watchdog-owner-20261219-101137.log)（live）。
- [KMSG19]：[启动日志与亮屏事件复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/RESULT.md)（live-and-isolated）。
- [KMSG19-RUN]：[运行中的日志读取器和临时根回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/verified.json)（device-isolated）。
- [KMSG19-ARCH]：[初始内存盘、FIT 和加载器复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/archive.json)（offline）。
- [KMSG19-POWER]：[普通与充电配置的临时根试验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/view3/run.log)（device-isolated）。
- [KMSG19-LOG]：[本次和历史内核日志的时间范围](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/journal-storage-20261219-101944.log)（live）。
- [KMSG19-GPU]：[同一接收时钟下的 MCE 和 GPU 事件分组](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/timeline.json)（live）。
- [KMSG19-RAW]：[内核和 MCE 状态时戳](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/kgsl-dual-20261219-103707.log)（live）。
- [KMSG19-UNDO]：[从新引导文件反向重建上一版并逐字节比较](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/reverse.json)（offline）。
- [WL19]：[真实 Lipstick 连接与应用渲染边界](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/RESULT.md)（live-and-isolated）。
- [WL19-CTRL]：[生产合成器与共享格式](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/wl-ctrl1-20261219-104956.log)（live）。
- [WL19-GL]：[客户端与私有 v3 窗口对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/verified.json)（live-and-isolated）。
- [WL19-CALC]：[计算器程序、私有按键及焦点复验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/verified-calc.json)（device-isolated）。
- [WL19-COVER]：[计算器主画面、卡片与新输入行](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/calculator.png)（device-isolated）。
- [WL19-END]：[生产桌面、历史错误和音频复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/client-verified-20261219-111309.log)（live）。
- [HZ19]：[0b 面板双模式试验和风险](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/RESULT.md)（live-and-isolated）。
- [HZ19-LIVE]：[实际连接器与休眠时序](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/refresh-live-20261219-112200.log)（live）。
- [HZ19-TE]：[11 份旧启动的 HWC2 与同步信号](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/physical.json)（historical）。
- [HZ19-DT]：[原厂时序和临时设备树增删](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/panel.json)（offline）。
- [HZ19-RUN]：[两次独立构建与面板内存测试](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/verified.json)（device-isolated）。
- [HZ19-END]：[临时环境清理与候选 11](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/refresh-final-20261219-113935.log)（live）。
- [GAL19]：[图库查询与缩略图失效处理](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/RESULT.md)（live-and-isolated）。
- [GAL19-BASE]：[系统索引和图库包](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/index-inventory-20261219-114343.log)（live）。
- [GAL19-ORIG]：[原版服务返回旧路径缓存](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/run18/run.log)（device-isolated）。
- [GAL19-FIX]：[私有库实测与第 1 次 RPM 撤销](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/run19/run.log)（device-isolated）。
- [GAL19-AGAIN]：[另一份 RPM 的响应与回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/run20/run.log)（device-isolated）。
- [GAL19-ROLL]：[恢复原版后复现](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/run21/run.log)（device-isolated）。
- [GAL19-CHECK]：[四份图库和缩略图服务记录复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/verified.json)（device-isolated）。
- [GAL19-PIX]：[合成图片的缩略图像素验证](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/pixels.json)（offline）。
- [GAL19-END]：[原索引、应用包、音频与清理](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/index-final-20261219-120202.log)（live）。
- [CSD19]：[设备配置、用例条件和依赖结果](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/RESULT.md)（live-and-isolated）。
- [CSD19-HW]：[真机配置文件和按键](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/features-before-20261219-120755.log)（live）。
- [CSD19-TEST]：[61 个测试的配置与条件](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/CASES.md)（offline）。
- [CSD19-TRIAL]：[三种依赖组合与逐个声明试验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/trial2/trial.log)（device-isolated）。
- [CSD19-CHECK]：[逐项来源和证据反例](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/verified.json)（offline）。
- [CSD19-END]：[六个进程与音频候选 11](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/features-final-20261219-121410.log)（live）。
- [TEMP8]：[温度重试、单包更新和整组回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/RESULT.md)（live-and-isolated）。
- [TEMP8-BEFORE]：[原程序的发现时限与实际 IPHB 重采](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/run4/trial.log)（device-isolated）。
- [TEMP8-AFTER]：[已打包模块与测点丢失恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/run5/trial.log)（device-isolated）。
- [TEMP8-V]：[五轮温度生命周期复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/verified.json)（device-isolated）。
- [TEMP8-UNDO]：[实际执行温度包的升级和回退脚本](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/current1/trial.log)（device-isolated）。
- [TEMP8-DISK]：[未加载模块的真实单包升级](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/disk2/trial.log)（live）。
- [TEMP8-PAIR]：[首次整合，退回首版观察者](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/verified-joint.json)（device-isolated）。
- [TEMP8-REBASE]：[新清单上的安装、升级和降级](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/joint2/run.log)（device-isolated）。
- [TEMP8-CHECK]：[真实变化和两次回退验证](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/installed.json)（live-and-isolated）。
- [TEMP8-END]：[真实服务、音频和温度复查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/observer-final-20261219-124841.log)（live）。
- [LAUNCH9]：[LXC 真实挂载与独立 Health 分派](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/RESULT.md)（live-and-isolated）。
- [LAUNCH9-BEFORE]：[原服务四次采样与进程链](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/progress-20261219-125104.log)（live）。
- [LAUNCH9-VIEW]：[实际 LXC 文件身份与只读权限](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/case3/run.log)（device-isolated）。
- [LAUNCH9-API]：[按需请求、Health 应答与电池节点](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/combo2/run.log)（device-isolated）。
- [LAUNCH9-CHECK]：[六轮挂载与四次独立分派复验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/verified.json)（device-isolated）。
- [LAUNCH9-UNIT]：[systemd 238 双轮解析和选择器拒绝测试](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/verified-unit.json)（device-isolated）。
- [LAUNCH9-PKG]：[第 9 版整组安装、撤销和复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/verified-joint.json)（device-isolated）。
- [LAUNCH9-AFTER]：[原有启动失败的后续采样](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/progress-after-20261219-131043.log)（live）。
- [LAUNCH9-END]：[控制组清理和真实依赖查询](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/unit-end-20261219-131544.log)（live）。
- [PAIR9]：[第 9 版引导和只读试验根](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/RESULT.md)（integration）。
- [PAIR9-SPACE]：[真机根卷和 home 的容量与分区起点](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/volumes-20261219-151551.log)（live）。
- [PAIR9-DEV]：[现用 mapper 节点的设备号和底层关系](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/mapper-20261219-152249.log)（live）。
- [PAIR9-EXEC]：[真机临时根的执行与撤销原始记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/ram6/run.log)（device-isolated）。
- [PAIR9-CHECK]：[两轮挂载和错误证据复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/verified.json)（device-isolated）。
- [PAIR9-FIT]：[三版配对关系、两次构建与板级树差异](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/archive.json)（offline）。
- [PAIR9-REV]：[逆向重建前一版引导文件](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/reconstructed.json)（offline）。
- [PAIR9-ROOT]：[795 个 RPM 的空根清单](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/clean.json)（offline）。
- [PAIR9-PROFILE]：[安装中断与临时配置撤销](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/profile.json)（offline）。
- [PAIR9-END]：[临时挂载、系统包、音频和进程收尾](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/pair-finish-20261219-152816.log)（live）。
- [RAM9]：[两阶段 RAM 引导文件与真实进度](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/RAM.md)（integration）。
- [RAM9-CHECK]：[内存交接长度和双实现对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/usb.json)（offline）。
- [RAM9-STATE]：[当前图形和启动身份判据](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/runtime.json)（mixed）。
- [RAM9-GL]：[十个库和实际 Lipstick 映射](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/runtime-graphics-20261219-154944.log)（live）。
- [RAM9-BOOT]：[当前系统的引导字段和挂载](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/runtime-20261219-154755.log)（live）。
- [RAM9-JOBS]：[实际 Android 进度与主进程标识](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/progress-20261219-154756.log)（live）。
- [RPM9]：[第 9 版发行包在真机临时根的事务](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/INSTALL.md)（device-isolated）。
- [RPM9-RUN]：[797 条安装与 753 条回退日志](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/rpm2/run.log)（device-isolated）。
- [RPM9-UNDO]：[783 个基线文件和链接的实际回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/rpm3/run.log)（device-isolated）。
- [RPM9-CHECK]：[两轮实机事务和 36 次错误证据检查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/db.json)（device-isolated）。
- [RPM9-END]：[安装试验后的清理和音频核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/db-final-20261219-161147.log)（live）。
- [FULL9]：[第 9 版真机空根与升级实测](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/RESULT.md)（device-isolated）。
- [FULL9-PKGS]：[795 个包的限速校验与接收](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/input1/run.log)（device-isolated）。
- [FULL9-FIRST]：[完整脚本、挂载与升级试验第一轮](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/case8/run.log)（device-isolated）。
- [FULL9-REPEAT]：[第二轮全新安装和两次撤销](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/case9/run.log)（device-isolated）。
- [FULL9-CHECK]：[空根安装和 Android 配置核查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/verified.json)（device-isolated）。
- [FULL9-DELTA]：[40 个校验差异及本轮包归属](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/deltas.json)（device-isolated）。
- [FULL9-HW]：[现用图形、传感器和 Binder 输入](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/empty-config-20261219-164331.log)（live）。
- [FULL9-FS]：[仅用于临时根的 13 个变更与挂载验证](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/storage.json)（offline）。
- [FULL9-USB]：[USB 内存候选双份读回](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/archive.json)（offline）。
- [FULL9-RESTORE]：[逆向恢复上一版内存候选](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/reverse.json)（offline）。
- [FULL9-PROBE]：[启动身份和 92 文件协议的离线反例](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/activation.json)（offline）。
- [FULL9-END]：[清理手机安装根和输入缓存](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/empty-finish-20261219-165737.log)（live）。
- [NOW19]：[现用版增量修正、实测及风险](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/RESULT.md)（device）。
- [NOW19-STATE]：[真实进程映射、活动服务与音频候选 11](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/on-phone-20261219-185035.log)（device）。
- [NOW19-EGL]：[原厂 EGL 子驱动链接安装与两次独立复验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/adreno-link-fixed-20261219-184638.log)（device）。
- [NOW19-LIB]：[六包联动安装与新进程独立加载](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/hybris-apply-20261219-184923.log)（device）。
- [NOW19-GPU]：[修正链接后仍有 AHB 中断](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/adreno-guard-20261219-184944.log)（device）。
- [NOW19-LCK]：[锁屏周期、光感与 GPU 上下文](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/locked-member-20261219-183240.log)（device）。
- [NOW19-ALS]：[实机启用后普通用户双客户端对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/qt-profile-20261219-182814.log)（device）。
- [NOW19-UI]：[环境光开关的系统能力判断](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/channel-install-20261219-182713.log)（device）。
- [NOW19-CHAN]：[传感器可用清单复验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/channel-activate-20261219-182801.log)（device）。
- [NOW19-IDLE]：[原有轮询和只读事件监听的 CPU 开销](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/quiet-net-20261219-175627.log)（device）。
- [NOW19-IMS]：[事件配置包已安装，未切换路由服务](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/event-stage-20261219-175752.log)（device）。
- [NOW19-MTP]：[UDisks2 媒体路径修复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/first-boot-20261219/media-repair-20261219-175515.log)（device）。
- [NOW19-REV]：[本轮十包真机内存根逆序撤销](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/rollback-group-20261219-185138.log)（device-isolated）。
- [QALS]：[实际 Qt 首事件及背光时序](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/RESULT.md)（device）。
- [QALS-ABI]：[默认 Qt 库实际编译](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/qt1/build.log)（device）。
- [QALS-CTRL]：[默认 Qt 插件对照与降级](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/trial1.log)（device-isolated）。
- [QALS-ON]：[三包装入后的普通用户测试](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/active1.log)（device）。
- [QALS-REP]：[独立默认 Qt 路径复验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/active2.log)（device）。
- [QALS-CHIP]：[SSC 读出的实际环境光字段](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/fields1.log)（device）。
- [QALS-PANEL]：[锁屏亮起的背光写入与驱动时序](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/wake-trace-20261219-191015.log)（device）。
- [QALS-SIM]：[隔离 MCE 的合成照度和面板时序回归](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/cycle1.log)（device-isolated）。
- [QALS-TX]：[背光候选手机内存安装与降级](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/rpm2.log)（device-isolated）。
- [QALS-END]：[已加载进程、旧版策略和待启动状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/next-20261219-194528.log)（device）。
- [QALS-GUARD]：[更新后的服务、包头与候选 11 核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/post-20261219-194922.log)（device）。
- [SUP19]：[五个后台服务的等待逻辑与恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/supervision-20261219/RESULT.md)（device）。
- [SUP19-CPU]：[同机熄屏时的监控开销](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/supervision-20261219/shadow2.log)（device）。
- [SUP19-RPM]：[监控脚本独立安装](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/supervision-20261219/stage.log)（device）。
- [SUP19-TEST]：[手机上的退出与降级验证](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/supervision-20261219/trial2.log)（device-isolated）。
- [SUP19-END]：[实际进程及待生效状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/supervision-20261219/after-20261219-201058.log)（device）。
- [S210]：[第二阶段与原厂 Health 注册](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/RESULT.md)（report）。
- [S210-RUN]：[实际 init 分派、服务映射及硬件读数](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/cap3/run.log)（device）。
- [S210-STOCK]：[供体原声明下两次按需请求均被拒绝](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/test20/run.log)（device）。
- [S210-LIVE]：[生产容器仍在等待](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/finish.log)（device）。
- [S210-DIST]：[全新安装与首次启动](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/distribution.md)（report）。
- [S210-TX]：[正常脚本和触发器下的升级与回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/switch10.json)（device）。
- [S210-LOG]：[完整安装、首次任务与两层回退的原始记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/case4/run.log)（device）。
- [S210-USB]：[首次启动版 USB 文件与逆向重建](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/first-image.json)（offline）。
- [S210-END]：[试验目录清理和音频 11 核验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/cleanup.log)（device）。
- [S210-DONOR]：[供体目录差异和私有归档](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/DONOR.md)（report）。
- [S210-META]：[供体属性与文件清单核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/donor.json)（offline）。
- [D20]：[背光修正安装、退出及实际映射](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/RESULT.md)（report）。
- [D20-TEMP]：[安装前检查、临时根卸载和私有亮屏](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/private.log)（device）。
- [D20-PKG]：[生产安装和完整包头摘要](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/install.log)（device）。
- [D20-READ]：[从手机已装模块运行受控显示](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/fromdisk.log)（device）。
- [D20-LIVE]：[当前实际模块和 9 项待生效条件](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/module.log)（device）。
- [D20-END]：[新清单、模拟前后和音频 11 核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/boundary.log)（device）。
- [G20]：[GPU 名称与 AHB 实测](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adreno-20261220/RESULT.md)（report）。
- [G20-DT]：[两份同机来源和引导树副本修正](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adreno-20261220/device-tree.json)（offline）。
- [G20-CARD]：[原厂卡片尺寸 730、725 和 730 对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adreno-20261220/model1.log)（device）。
- [G20-FULL]：[原厂全屏尺寸 725、730 和 725 对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adreno-20261220/panel1.log)（device）。
- [G20-CHECK]：[原厂 IRQ、渲染器、属性及像素](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adreno-20261220/metrics.json)（device）。
- [I20]：[熄屏监控、无线驱动和回放限制](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/idle-20261220/RESULT.md)（report）。
- [I20-TIMER]：[内核定时器和挂起计数](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/idle-20261220/timers1.log)（device）。
- [I20-RING]：[同机两轮 WCN6855 状态环计数](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/idle-20261220/rings.json)（device）。
- [I20-ARM]：[候选逻辑 ARM64 隔离回放](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/idle-20261220/run1/build.log)（device）。
- [I20-LUX]：[TCS3701 独立光感事件](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/idle-20261220/ambient1.log)（device）。
- [R20]：[完整合并归档及有限文件系统恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/root-session/README.md)（report）。
- [R20-RAM]：[手机未启动系统根与事务撤销](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/root-session/audit.json)（device）。
- [R20-FS]：[离线 ext4 启动子集还原](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/root-session/restored.json)（offline）。
- [R20-READ]：[私有组合归档逐项读回](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/root-session/verified1.json)（offline）。
- [D20-HAL]：[800 条记录时 Android 启动阻塞的复查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/android.json)（device）。
- [D20-MCE]：[加载条件未通过，禁止误报实机生效](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/condition.log)（device）。
- [BT20]：[普通用户蓝牙发现与电源恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/RESULT.md)（report）。
- [BT20-FIRST]：[同一客户端停止发现并关闭电源](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/discovery2.log)（device）。
- [BT20-EXIT]：[客户端退出时 BlueZ 自动结束发现](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/release1.log)（device）。
- [BT20-AGAIN]：[重新发现及撤销](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/discovery3.log)（device）。
- [BT20-CHECK]：[三次发现、状态复查和 51 项反例](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/verified.json)（device）。
- [BT20-END]：[电源、配对、rfkill 和音频核验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/end.log)（device）。
- [WG20]：[WireGuard 双栈路由、DNS 和断开恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/RESULT.md)（report）。
- [WG20-BASE]：[原系统 IPv4 临时网络对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/stack9/run.log)（device）。
- [WG20-FAIL]：[原版双栈失败样本](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/stack8/run.log)（device）。
- [WG20-A]：[第二份 RPM 的双栈传输和回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/fixed9/run.log)（device）。
- [WG20-B]：[第一份 RPM 的双栈传输和回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/fixed10/run.log)（device）。
- [WG20-DNS]：[DNS 回调独立 GLib 对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/dns1/build.log)（device）。
- [WG20-POST]：[模块集合、网络和 800 条包头恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/final.log)（device）。
- [CM20]：[完整 ConnMan 网络对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/connmand-20261220/RESULT.md)（report）。
- [CM20-BUILD]：[ConnMan 完整进程和回退复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/connmand-20261220/verified.json)（offline）。
- [CM20-RPM]：[ConnMan 私有 RPM 安装与回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/connmand-20261220/case9/run.log)（device）。
- [CM20-APP]：[HTTP/1 重连及用户会话](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/http-session-20261220/RESULT.md)（report）。
- [CM20-POST]：[试验后实机状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/connmand-20261220/final.log)（device）。
- [HADK2-OFFLINE]：[hadk2 离线内核发行门](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-power-20261219/hadk2-offline-gate.json)（offline）。
- [HADK2-HALIUM]：[hadk2 Halium staging 交接门](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/hadk2-halium-staging-gate.json)（offline）。
- [INIT-POLICY]：[Android post-data policy candidate gate](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/policy-candidate-gate.json)（offline）。
- [INIT-POLICY-RPM]：[Android init policy candidate RPM 回退](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/policy-candidate-rpm-gate.json)（device）。
- [FIT20]：[保留第十版完整板级树的离线引导](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hadk2-fit-refresh-20261220/RESULT.md)（report）。
- [FIT20-READ]：[两次生成、独立封装及反向恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hadk2-fit-refresh-20261220/verified.json)（offline）。
- [FIT20-PAIR]：[第二份 v4 传输文件摘要](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hadk2-fit-refresh-20261220/pair2/record.json)（offline）。
- [INIT-UNDO]：[临时挂载残留和撤销](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/recovery/RESULT.md)（report）。
- [INIT-UNDO-LOG]：[中断与正常撤包实机试验](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/recovery/isolated1.log)（device）。
- [INIT-UNDO-AFTER]：[试验后系统、挂载与音频状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/recovery/after.log)（device）。
- [CM20-73]：[重新检查 IPv6 地址前缀](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/connmand-20261220/case11/run.log)（device）。
- [CM20-HTTP]：[四次 8 MiB 读回复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/http-session-20261220/verified.json)（device）。
- [B20]：[7.2.8 新启动的复查记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/RESULT.md)（report）。
- [B20-GATE]：[新启动的 17 项逐项检查](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/readiness.json)（offline）。
- [B20-CHECK]：[实际模块、温度趋势和诊断复核](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/verified.json)（offline）。
- [B20-SLOT]：[GPT、A 槽、文件系统和服务](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-current.log)（device）。
- [B20-BOOT]：[启动画面扫描和前台交接](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-boot-boundary.log)（device）。
- [B20-SCREEN]：[DRM 交接、桌面和屏幕锁定状态](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/scanout.log)（device）。
- [B20-PROCS]：[新进程实际加载的组件](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-next-start.log)（device）。
- [B20-TEMP]：[四次生产 DSME 与 MCE 读数](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/trend1.log)（device）。
- [B20-DISPLAY]：[真实背光模块和内存压力监听器](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-display.log)（device）。
- [B20-MAPS]：[桌面图形库映射和完整性](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/mapped1.log)（device）。
- [B20-GPU]：[新启动原厂驱动 AHB 事件](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-gpu-events.log)（device）。
- [B20-CAM]：[相机服务及三个 ISP 库摘要](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-probe-running-camera.log)（device）。
- [B20-INIT]：[Android 服务与进程链四次采样](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-android-progress.log)（device）。
- [B20-IMS]：[IMS 事件监听器和路由](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/ims.log)（device）。
- [B20-WATCH]：[五个服务实际监控和父子进程](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-watch.log)（device）。
- [B20-MAIL]：[邮件启动条件日志汇总](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/session.log)（device）。
- [B20-AUDIO]：[候选 11 最终只读核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/audio-finish.log)（device）。
- [B20-USB]：[USB 回退历史材料的保留范围](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-archive-20261220/RESULT.md)（report）。
- [K20]：[原版键帽、横竖候选与焦点切换](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/keyboards-20261220/RESULT.md)（report）。
- [K20-CHECK]：[键盘升级与回退核对](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/keyboards-20261220/verified.json)（offline）。
- [K20-CONTROL]：[早期候选发生跨编辑器误提交](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/keyboards-20261220/test5/run.log)（device）。
- [K20-A]：[首份第 4 版键盘包试装及恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/keyboards-20261220/rpm3/run.log)（device）。
- [K20-B]：[另一份第 4 版键盘包试装及恢复](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/keyboards-20261220/rpm4/run.log)（device）。
- [K20-END]：[正常系统仍在用第 2 版键盘](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/keyboard-finish.log)（device）。

[V9-RELEASE]: </Users/zerox/WorkSpace/Sailfish OS/work/builds/release-v9/release-manifest.json>
[V9-V8]: </Users/zerox/WorkSpace/Sailfish OS/work/reports/build-release-v8.md>
[V9-AUDIT]: </Users/zerox/WorkSpace/Sailfish OS/work/reports/audit-v7-historical-gaps.md>
[LIVE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/v9-parity-current-inventory-complete.log
[UX-PACKAGES]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/official-ux-comparison.json
[UX-PROVIDERS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/v9-parity-ux-providers.log
[BOOT-RESULT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-feedback-20261216/ACTUAL-R2-RESULT.md
[RECOVERY]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-staging-20261220/retained/wave11i-ui-audio-ozwpswhz/readonly-rescue/live-recovery-20261216-194851/RECOVERY-RESULT.md
[W1]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE1-FIX-REPORT.md
[W6C]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE6C-VERIFICATION-REPORT.md
[W8F]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE8F-MIC-PROOF-AND-AMP-FIX-REPORT.md
[W10A]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE10A-POLISH-FIXES-REPORT.md
[W11B]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11B-FIXES-AND-VERIFY-REPORT.md
[W11D]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11D-FINAL-VERIFICATION.md
[W11E]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11E-FINAL-VERIFICATION.md
[W11F]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11F-FINAL-VERIFICATION.md
[W11G]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11G-UNIFIED-ZOOM-VERIFICATION.md
[W11H]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-official-lvm2-v5/WAVE11H-CAMERA-POWER-VERIFICATION.md
[AUDIO-REVIEW]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-resume-20261216/REVIEW.md
[FP-VOLUME]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/v9-parity-fingerprint-volume-readiness.log
[PINYIN-CANDIDATE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/pinyin-compat-20261216/rpm-review.json
[IMPLEMENTED-W1]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/docs/marble-v9-parity-implementation-wave1.md
[FP-READY]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/implementation-wave1/parity-fingerprint-ready-final.log
[WIFI-DATA]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/v9-parity-20261216/implementation-wave1/parity-current-wifi-data.log
[BOOT-REGRESSION]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-feedback-regression-20261217/REVIEW.md
[BOOT-R3]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-feedback-regression-20261217/ACTUAL-R3-RESULT.md
[AUDIO5-RESULT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-resume-20261216/ACTUAL-CANDIDATE5-RESULT.md
[V9-POWER-AUDIT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-resume-20261216/v9-power-audit-20261216T182400Z/REPORT.md
[AUDIO6-V9-LIFECYCLE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-v9-lifecycle-20261217/ACTUAL-RESULT.md
[DAILY18]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/parity/current.log
[DAILY18-FP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/parity/fp.log
[DAILY18-WIFI]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/parity/wifi.log
[DAILY18-KEY]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/keys/installed4.log
[DAILY18-QT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/keys/qt-test.log
[DAILY18-PA]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/keys/pulse-role.log
[DAILY18-AF]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/focus/search.json
[DAILY18-INCIDENT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/audio/RESULT.md
[DAILY18-TDM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-v9-tdm-20261218/RESULT.md
[DAILY18-BOOT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hwc2-recovery-20261218/RESULT.md
[DAILY18-CAM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/tx-apply.log
[REBOOT18]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/parity/new-boot.log
[DAILY18-RESULT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/RESULT.md
[DAILY18-LIVE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/keys/after-reboot.log
[DAILY18-HAL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/live-runtime.log
[DAILY18-GPU]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/background-after.log
[DAILY18-STATE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usable-20261218/background-verify.log
[PCM9-REPORT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/RESULT.md
[PCM8-APP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/timeline.json
[PCM9-LIVE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/live.log
[PCM9-DAILY]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/daily.log
[PCM9-KEYS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/keys.log
[PCM9-BOOT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/boot-state.log
[PCM9-CAM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/runtime.log
[PCM9-MANUAL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/compare-latest.json
[PCM9-MARKS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-app-recurrence-20261218/MANUAL.md
[TDM10]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/RESULT.md
[TDM10-LIVE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/check-live.log
[TDM10-ACDB]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/media-map.json
[TDM10-BOOT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/probe-daily-readiness.log
[TDM10-GPU]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/graphics/RESULT.md
[TDM10-KEYS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/keys.log
[TDM10-CAM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/runtime.log
[TDM10-HEARING]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-right-path-20261218/manual-1950/RESULT.md
[REOPEN-10]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/RESULT.md
[REOPEN-REG]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/paired.json
[REOPEN-GAIN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/gain-only-host.json
[TOP11]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/ACTIVATION.md
[TOP11-LIVE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/live-recheck.log
[TOP11-BOOT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/probe-daily-readiness.log
[TOP11-MANUAL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-reopen-20261218/manual-2027/RESULT.md
[DAILY11]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/RESULT.md
[DAILY11-VERIFY]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/final-check.log
[DAILY11-AUDIO]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/probe-preserved-audio11.log
[DAILY11-BOOT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/boot/apply.log
[DAILY11-B]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/final-b-slot-readonly.log
[DAILY11-HOME]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/features.log
[DAILY11-QUOTA]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/keep.log
[DAILY11-PY]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/pinyin/updated.log
[DAILY11-AF]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/af/hal14-session.json
[DAILY11-CAM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/runtime-ids.log
[DAILY11-BASE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/base/review.json
[DAILY11-FP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/daily-after11-20261218/probe-fingerprint-readiness.log
[HADK11]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hadk-after11-20261218/RESULT.md
[RC1]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/RESULT.md
[RC1-HW]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/system/installed-current.log
[RC1-MEM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/sdk/live-candidate.log
[RC1-SIM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/sdk/replay.log
[RC1-ALS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/als/comparison.json
[RC1-SSC]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/als/ssc-raw.log
[RC1-APP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/video/cache-r2.log
[RC1-IRIS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/video/first.log
[RC1-MP4]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/video/installed-r2.log
[RC1-SW]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/video/controls-r2.log
[RC1-ABI]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/kernel/r56.log
[RC1-TX]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/system/combined-replay.log
[RC1-SYSTEM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/system/rc1-final.log
[RC1-AUDIO]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adaptation-rc1-20261218/system/rc1-final-audio.log
[RC1-BUILD]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-abi-20261218/README.md
[RC1-LOAD]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-abi-20261218/guards.json
[RC1-HYBRIS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hybris-closure-20261218/RESULT.md
[RC1-POWER]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-abi-20261218/POWER.md
[RC1-ABI2]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-abi-20261218/release-verification.json
[RC1-QEMU]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-abi-20261218/guest-final.log
[MERGE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/RESULT.md
[MERGE-BOOT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-candidate-20261219/RESULT.md
[MERGE-PM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-power-20261219/RESULT.md
[MERGE-GPU]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hybris-full-20261219/RESULT.md
[MERGE-SCREEN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/display.log
[MERGE-ROLL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/monitor/refreshed.log
[MERGE-HW]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/post-current.log
[MERGE-ACT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/post-next-start.log
[MERGE-LED]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/factory-led.json
[MERGE-PSI]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/monitor/RESULT.md
[KGSL19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-handoff-20261219/RESULT.md
[KGSL19-RAW]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-handoff-20261219/reproducible.json
[KGSL19-FINAL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-handoff-20261219/release2-b/post.log
[RESCUE19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/rescue-20261219/RESULT.md
[SLOTS19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/rescue-20261219/slots02.log
[IPHB19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/heartbeat-20261219/RESULT.md
[USBLVM19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-archive-20261220/RESULT.md
[USBLVM19-REP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/release-staging-20261220/retained/usb-lab-20261219-rollback/repeated.json
[MTP19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/mtp-20261219/RESULT.md
[MTP19-RAW]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/mtp-20261219/phone4.log
[QUOTA19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/quota-20261219/RESULT.md
[USBNS19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/mtp-20261219/boundary.json
[FS19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/filesystems-20261219/RESULT.md
[SLEEP19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sleep-20261219/RESULT.md
[WAKETIMER19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sleep-20261219/capability.log
[WAKEFIX19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sleep-20261219/timing.json
[V3PACK19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/combined-20261219/RESULT.md
[REPOS19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/signatures-20261219/RESULT.md
[ROOT19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/RESULT.md
[LAYOUT19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/test-layout.json
[DT2W19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/marble-wake-20261219-052101.log
[DT2W19-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/wake.json
[IR19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/marble-boot-sources-20261219-051358.log
[CLEAN19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/clean-kernel-20261219/RESULT.md
[DEFAULTS19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/standalone-20261219/defaults.json
[CHARGE19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/charge-20261219/RESULT.md
[TYPEC19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-supply-20261219/RESULT.md
[TYPEC19-RPM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-supply-20261219/usbc-rpm2-20261219-055502.log
[TYPEC19-IN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-supply-20261219/supply-20261219-054202.log
[TYPEC19-48]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-supply-20261219/integration/run1.log
[TYPEC19-POST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-supply-20261219/supply-final-20261219-055928.log
[THERM19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/monitor-lifecycle-20261219/RESULT.md
[THERM19-SIG]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/monitor-lifecycle-20261219/verified.json
[THERM19-ADC]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/monitor-lifecycle-20261219/adc.json
[THERM19-FIT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/monitor-lifecycle-20261219/board-verified.json
[ALS19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/RESULT.md
[ALS19-MCE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/POLICY.md
[ALS19-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/verified-policy.json
[ALS19-48]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/policy-joint/run.log
[ALS19-ACT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/mce6-live-20261219-074259.log
[ALS19-POST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/verified-joint.json
[ALS19-AUDIO]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/mce6-after-20261219-074253.log
[BINDER19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/als-binder-20261219/RESULT.md
[BINDER19-IN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/als-binder-20261219/als-events2-20261219-080538.log
[BINDER19-OUT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/als-binder-20261219/als-joined3-20261219-081254.log
[BINDER19-AUDIT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/sensor-events-20261219/verified-binder.json
[BINDER19-POST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/als-binder-20261219/als-binder-final-20261219-081314.log
[INIT19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/RESULT.md
[INIT19-POST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/init-post-20261219-082903.log
[INIT19-ROLL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/verified.json
[INIT19-CLASS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/catalog.json
[INIT19-WATCH]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/boot-readiness-android.json
[HWAPI19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-handoff-20261219/RESULT.md
[HWAPI19-HAL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-handoff-20261219/verified-health.json
[HWAPI19-CLASS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-handoff-20261219/verified.json
[HWAPI19-RADIO]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-handoff-20261219/verified-roles.json
[HWAPI19-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-handoff-20261219/final-status-20261219-090628.log
[PKG19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/RESULT.md
[PKG19-HOST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/policy-inventory-20261219-091156.log
[PKG19-TRIAL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/verified.json
[PKG19-49]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/verified-joint.json
[PKG19-RPM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/joint1/run.log
[PKG19-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/delivery-final-20261219-092505.log
[INIT19-JOBS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-delivery-20261219/verified-progress.json
[INIT19-READY]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/integration-20261219/boot-readiness-progress.json
[HOLD19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/confirmation-20261219/RESULT.md
[HOLD19-STATE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/confirmation-20261219/confirm-state-20261219-093535.log
[HOLD19-NATIVE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/confirmation-20261219/verified.json
[HOLD19-LAYOUT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/confirmation-20261219/held-layout.json
[WDT19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/watchdog-20261219/RESULT.md
[WDT19-LIVE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/watchdog-20261219/board-wdt3-20261219-095904.log
[WDT19-MODEL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/watchdog-20261219/verified.json
[WDT19-BOARD]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/watchdog-20261219/hardware.json
[WDT19-OWNER]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/watchdog-20261219/watchdog-owner-20261219-101137.log
[KMSG19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/RESULT.md
[KMSG19-RUN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/verified.json
[KMSG19-ARCH]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/archive.json
[KMSG19-POWER]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/view3/run.log
[KMSG19-LOG]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/journal-storage-20261219-101944.log
[KMSG19-GPU]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/timeline.json
[KMSG19-RAW]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/kgsl-dual-20261219-103707.log
[KMSG19-UNDO]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/early-log-20261219/reverse.json
[WL19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/RESULT.md
[WL19-CTRL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/wl-ctrl1-20261219-104956.log
[WL19-GL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/verified.json
[WL19-CALC]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/verified-calc.json
[WL19-COVER]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/calculator.png
[WL19-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/graphics-client-20261219/client-verified-20261219-111309.log
[HZ19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/RESULT.md
[HZ19-LIVE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/refresh-live-20261219-112200.log
[HZ19-TE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/physical.json
[HZ19-DT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/panel.json
[HZ19-RUN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/verified.json
[HZ19-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/display-rates-20261219/refresh-final-20261219-113935.log
[GAL19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/RESULT.md
[GAL19-BASE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/index-inventory-20261219-114343.log
[GAL19-ORIG]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/run18/run.log
[GAL19-FIX]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/run19/run.log
[GAL19-AGAIN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/run20/run.log
[GAL19-ROLL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/run21/run.log
[GAL19-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/verified.json
[GAL19-PIX]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/pixels.json
[GAL19-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/gallery-20261219/index-final-20261219-120202.log
[CSD19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/RESULT.md
[CSD19-HW]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/features-before-20261219-120755.log
[CSD19-TEST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/CASES.md
[CSD19-TRIAL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/trial2/trial.log
[CSD19-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/verified.json
[CSD19-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/csd-20261219/features-final-20261219-121410.log
[TEMP8]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/RESULT.md
[TEMP8-BEFORE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/run4/trial.log
[TEMP8-AFTER]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/run5/trial.log
[TEMP8-V]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/verified.json
[TEMP8-UNDO]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/current1/trial.log
[TEMP8-DISK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/disk2/trial.log
[TEMP8-PAIR]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/verified-joint.json
[TEMP8-REBASE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/joint2/run.log
[TEMP8-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/installed.json
[TEMP8-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/power-session-20261219/observer-final-20261219-124841.log
[LAUNCH9]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/RESULT.md
[LAUNCH9-BEFORE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/progress-20261219-125104.log
[LAUNCH9-VIEW]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/case3/run.log
[LAUNCH9-API]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/combo2/run.log
[LAUNCH9-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/verified.json
[LAUNCH9-UNIT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/verified-unit.json
[LAUNCH9-PKG]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/verified-joint.json
[LAUNCH9-AFTER]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/progress-after-20261219-131043.log
[LAUNCH9-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/init-runtime-20261219/unit-end-20261219-131544.log
[PAIR9]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/RESULT.md
[PAIR9-SPACE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/volumes-20261219-151551.log
[PAIR9-DEV]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/mapper-20261219-152249.log
[PAIR9-EXEC]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/ram6/run.log
[PAIR9-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/verified.json
[PAIR9-FIT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/archive.json
[PAIR9-REV]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/reconstructed.json
[PAIR9-ROOT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/clean.json
[PAIR9-PROFILE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/profile.json
[PAIR9-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/pair-finish-20261219-152816.log
[RAM9]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/RAM.md
[RAM9-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/usb.json
[RAM9-STATE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/runtime.json
[RAM9-GL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/runtime-graphics-20261219-154944.log
[RAM9-BOOT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/runtime-20261219-154755.log
[RAM9-JOBS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/progress-20261219-154756.log
[RPM9]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/INSTALL.md
[RPM9-RUN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/rpm2/run.log
[RPM9-UNDO]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/rpm3/run.log
[RPM9-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/db.json
[RPM9-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/paired-trial-20261219/db-final-20261219-161147.log
[FULL9]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/RESULT.md
[FULL9-PKGS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/input1/run.log
[FULL9-FIRST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/case8/run.log
[FULL9-REPEAT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/case9/run.log
[FULL9-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/verified.json
[FULL9-DELTA]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/deltas.json
[FULL9-HW]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/empty-config-20261219-164331.log
[FULL9-FS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/storage.json
[FULL9-USB]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/archive.json
[FULL9-RESTORE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/reverse.json
[FULL9-PROBE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/activation.json
[FULL9-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/empty-image-20261219/empty-finish-20261219-165737.log
[NOW19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/RESULT.md
[NOW19-STATE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/on-phone-20261219-185035.log
[NOW19-EGL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/adreno-link-fixed-20261219-184638.log
[NOW19-LIB]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/hybris-apply-20261219-184923.log
[NOW19-GPU]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/adreno-guard-20261219-184944.log
[NOW19-LCK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/locked-member-20261219-183240.log
[NOW19-ALS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/qt-profile-20261219-182814.log
[NOW19-UI]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/channel-install-20261219-182713.log
[NOW19-CHAN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/channel-activate-20261219-182801.log
[NOW19-IDLE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/quiet-net-20261219-175627.log
[NOW19-IMS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/event-stage-20261219-175752.log
[NOW19-MTP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/first-boot-20261219/media-repair-20261219-175515.log
[NOW19-REV]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/live-graphics-20261219/rollback-group-20261219-185138.log
[QALS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/RESULT.md
[QALS-ABI]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/qt1/build.log
[QALS-CTRL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/trial1.log
[QALS-ON]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/active1.log
[QALS-REP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/active2.log
[QALS-CHIP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/fields1.log
[QALS-PANEL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/wake-trace-20261219-191015.log
[QALS-SIM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/cycle1.log
[QALS-TX]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/rpm2.log
[QALS-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/next-20261219-194528.log
[QALS-GUARD]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/brightness-20261219/post-20261219-194922.log
[SUP19]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/supervision-20261219/RESULT.md
[SUP19-CPU]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/supervision-20261219/shadow2.log
[SUP19-RPM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/supervision-20261219/stage.log
[SUP19-TEST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/supervision-20261219/trial2.log
[SUP19-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/supervision-20261219/after-20261219-201058.log
[S210]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/RESULT.md
[S210-RUN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/cap3/run.log
[S210-STOCK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/test20/run.log
[S210-LIVE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/finish.log
[S210-DIST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/distribution.md
[S210-TX]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/switch10.json
[S210-LOG]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/case4/run.log
[S210-USB]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/first-image.json
[S210-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/cleanup.log
[S210-DONOR]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/DONOR.md
[S210-META]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/donor.json
[D20]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/RESULT.md
[D20-TEMP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/private.log
[D20-PKG]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/install.log
[D20-READ]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/fromdisk.log
[D20-LIVE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/module.log
[D20-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/boundary.log
[G20]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adreno-20261220/RESULT.md
[G20-DT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adreno-20261220/device-tree.json
[G20-CARD]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adreno-20261220/model1.log
[G20-FULL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adreno-20261220/panel1.log
[G20-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/adreno-20261220/metrics.json
[I20]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/idle-20261220/RESULT.md
[I20-TIMER]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/idle-20261220/timers1.log
[I20-RING]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/idle-20261220/rings.json
[I20-ARM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/idle-20261220/run1/build.log
[I20-LUX]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/idle-20261220/ambient1.log
[R20]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/root-session/README.md
[R20-RAM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/root-session/audit.json
[R20-FS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/root-session/restored.json
[R20-READ]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/root-session/verified1.json
[D20-HAL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/android.json
[D20-MCE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/backlight-20261220/condition.log
[BT20]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/RESULT.md
[BT20-FIRST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/discovery2.log
[BT20-EXIT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/release1.log
[BT20-AGAIN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/discovery3.log
[BT20-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/verified.json
[BT20-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/bluetooth-20261220/end.log
[WG20]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/RESULT.md
[WG20-BASE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/stack9/run.log
[WG20-FAIL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/stack8/run.log
[WG20-A]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/fixed9/run.log
[WG20-B]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/fixed10/run.log
[WG20-DNS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/dns1/build.log
[WG20-POST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/tunnel-20261220/final.log
[CM20]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/connmand-20261220/RESULT.md
[CM20-BUILD]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/connmand-20261220/verified.json
[CM20-RPM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/connmand-20261220/case9/run.log
[CM20-APP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/http-session-20261220/RESULT.md
[CM20-POST]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/connmand-20261220/final.log
[HADK2-OFFLINE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/kernel-power-20261219/hadk2-offline-gate.json
[HADK2-HALIUM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/halium-loops-20261219/hadk2-halium-staging-gate.json
[INIT-POLICY]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/policy-candidate-gate.json
[INIT-POLICY-RPM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/policy-candidate-rpm-gate.json
[FIT20]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hadk2-fit-refresh-20261220/RESULT.md
[FIT20-READ]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hadk2-fit-refresh-20261220/verified.json
[FIT20-PAIR]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/hadk2-fit-refresh-20261220/pair2/record.json
[INIT-UNDO]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/recovery/RESULT.md
[INIT-UNDO-LOG]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/recovery/isolated1.log
[INIT-UNDO-AFTER]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/android-init-20261219/recovery/after.log
[CM20-73]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/connmand-20261220/case11/run.log
[CM20-HTTP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/http-session-20261220/verified.json
[B20]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/RESULT.md
[B20-GATE]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/readiness.json
[B20-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/verified.json
[B20-SLOT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-current.log
[B20-BOOT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-boot-boundary.log
[B20-SCREEN]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/scanout.log
[B20-PROCS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-next-start.log
[B20-TEMP]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/trend1.log
[B20-DISPLAY]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-display.log
[B20-MAPS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/mapped1.log
[B20-GPU]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-gpu-events.log
[B20-CAM]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-probe-running-camera.log
[B20-INIT]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-android-progress.log
[B20-IMS]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/ims.log
[B20-WATCH]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/post-watch.log
[B20-MAIL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/session.log
[B20-AUDIO]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/audio-finish.log
[B20-USB]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/usb-archive-20261220/RESULT.md
[K20]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/keyboards-20261220/RESULT.md
[K20-CHECK]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/keyboards-20261220/verified.json
[K20-CONTROL]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/keyboards-20261220/test5/run.log
[K20-A]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/keyboards-20261220/rpm3/run.log
[K20-B]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/keyboards-20261220/rpm4/run.log
[K20-END]: /Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-recheck-20261220/keyboard-finish.log
