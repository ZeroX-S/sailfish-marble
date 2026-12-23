# Halium 容器初始化核对

[第 10 版实机第二阶段与 Health](../../../../../../../work/marble-mainline/halium-loops-20261219/RESULT.md) · [完整安装与首次任务](../../../../../../../work/marble-mainline/halium-loops-20261219/distribution.md) · [供体属性和归档](../../../../../../../work/marble-mainline/halium-loops-20261219/DONOR.md)

2026 年 12 月 20 日，原厂 init 在手机独立环境完成了同步启动脚本和 Health 分派。第 10 版三次从空白内存根安装 795 个 RPM，独立 LXC 每次实际挂载 42 项。原系统仍运行 Linux 7.2.8，启动循环未消除，试验没有更改手机槽位或完成实体回退。以下记录保留各自版本和当时状态。

[第 9 版启动规则](../../../../../../../work/marble-mainline/init-runtime-20261219/RESULT.md)在独立 LXC 中实际挂载 41 份覆盖文件。4 次按需分派、8 次独立 Health 查询及 49 包回退通过。未切换真实服务。生产 Android 仍在等待，启动验收未通过。

[第 7 版隔离交付](delivery/README.md)把 41 个覆盖文件的生成规则做成独立工程包，加入临时根联合试验。现用启动器未改变。

后续[独立 Binder 和启动规则复核](handoff/README.md)覆盖两次 37 文件、两次 41 文件的临时挂载回退及实际 IHealth 查询。以下第 1 版记录保留原范围。

[普通启动检查](boot-health.sh)记录四个采样点。[新的判定逻辑](progress.py)校验主进程起始时刻、四个基础服务、临时挂载、两个目录及固件阶段的标记，再调用[基础检查](health.py)核对等待、服务和时间窗口。旧的 post-android-health.log 保留为历史证据。新的第七份文件名为 post-android-progress.log。常规采集应在已绑定的手机上运行，外层超时时间建议为 41 秒。它只输出等待和错误计数、初始化状态、时间和进程编号，不发起定位、不请求槽位服务。退出 0 只表示完成了采集。[启动判定](../check-boot.py)会独立检查记录，缺失、采集不完整或与本次启动不匹配都不能通过。

[实机结果与边界](../../../../../../../work/marble-mainline/android-init-20261219/RESULT.md) · [局部修正清单](../../../../../../../work/marble-mainline/android-init-20261219/candidate/changes.json)

从仓库根目录重放已存的小文件证据。以下操作不连接手机，不启动虚拟机或容器。

~~~sh
set -eo pipefail
A=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/android-init
D=work/marble-mainline/android-init-20261219
nice -n 19 python3 -B "$A/analyze.py" "$D" | cmp - "$D/catalog.json"
nice -n 19 python3 -B "$A/verify.py" "$D" | cmp - "$D/verified.json"
~~~

- [观测进程](origin.sh)、[默认挂载](context.sh)、[服务拥有者](services.sh)与[按时间配对的等待记录](waiters.sh)只读现有状态。没有向 BootControl、IHealth 或定位接口发出功能请求。
- [启动规则](catalog.sh)按目录提取服务及触发条件。[静态分析](analyze.py)保留声明重复情况及各个类别的待审条目，不等价于执行 Android init。
- [计划生成](plan.py)按原始采集摘要验证 10 份源文件和两份 LXC 配置，生成 7 个受控文件副本。[测试包](trial.py)只收入这些文件、摘要及挂载试验脚本。源文件和配置均与本设备的这次运行绑定。此处没有安装或激活入口。
- [手机试验](test-phone.sh)要求临时目录位于 /run，固定单核和最低调度优先级。[挂载验证](test-prepare.sh)只使用独立内存盘中的文件副本。通过 [LXC 配置的文件挂载项](https://linuxcontainers.org/lxc/manpages/man5/lxc.container.conf.5.html)描述覆盖方式。LXC 仅用于解析，实际测试由私有命名空间逐个挂载副本，再按逆序卸载。没有验证 LXC 启动时的挂载或 Android 的运行行为。
- [验证器](verify.py)检查独立日志窗口、唯一进程、归属、输入摘要、反例和回退。近期配置变化、补丁切换或新启动都需要重新采集。当前候选仍有后续服务风险，未收入默认启动链。
