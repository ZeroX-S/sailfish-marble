# Marble 温度测点的迟到、丢失和恢复

[实机记录](../../../../../../../../work/marble-mainline/power-session-20261219/RESULT.md) · [候选补丁](0001-dsme-revisit-delayed-zones.patch) · [温度包](temperature.spec) · [验收清单](../../../../../../../../work/marble-mainline/integration-20261219/MATRIX.md)

## 本地复现

从仓库根目录顺序检查。需要当前手机与软件包归档。下面的命令只在本地读取材料，不联网、不编译、不启动虚拟机或服务。构建源为固定的 DSME 0.84.9、libdsme 0.67.0 与项目的首版温度模块。原 0.1-1 保持可重建。

~~~sh
set -eo pipefail
P=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/monitor/session
D=work/marble-mainline/power-session-20261219
nice -n 19 python3 -B "$P/build-watch.py" --check "$D" | cmp - "$D/inputs.json"
nice -n 19 python3 -B "$P/verify.py" "$D" | cmp - "$D/verified.json"
nice -n 19 python3 -B "$P/joint-proof.py" "$D" | cmp - "$D/verified-joint.json"
nice -n 19 python3 -B "$P/verify-installed.py" "$D" | cmp - "$D/installed.json"
~~~

## 测试边界

1. [采集](inventory.sh)读取固定机型和系统的设备、包、内存、休眠和服务状态。只调用已经运行的生产总线服务。不得把未加载的模块或超时当作有效温度。
2. [隔离根](enter.sh)使用独立 PID、挂载、网络、IPC 和 UTS 命名空间。准入时只把电池和 13 个 CPU 节点绑定为只读文件。根内没有真实系统总线、输入设备、音频、相机、电源控制、闹钟或看门狗。沿用[降权程序](../drop.c)。内核拒绝唤醒定时器是预期现象。
3. [观测脚本](query)启动原版 dsme-server、startup.so 和七个组件，以本地管道代替看门狗父进程的输入。心跳先由真实 heartbeat.so 应答，再交给 IPHB 和温度模块。模拟心跳间隔约 4 秒，生产配置标称间隔 12 秒。测试持续时间来自手机单调时间，未改变系统时钟。原程序的首次重试与稳定态定时均保留。
4. [长时间观察](prolong.inc)仅移动临时视图内 cpu0 的软链接，保留真实温度文件供独立比对。用原版和打包后的两套观察者检查 D-Bus、心跳、IPHB 请求与工作进程。新逻辑在初始重试到期后按已有内部心跳检查，持续缺失时检查间隔至少十个单调时钟整秒，找到后停止。回调不请求唤醒或发出重启命令。
5. [构建](build-watch.py)只编译一个 C 文件，核对 ARM64 导入、运行库以及目标 dsme-server 是否导出需要的函数。[打包](pack.py)分别匹配现用内核与 hadk2 依赖。试验程序的硬件路径只在已有私有挂载视图下可用。[现用包临时回退](current-root.sh)执行真实安装前脚本，禁用触发器。整组 RPM 测试沿用原有临时根事务，跳过脚本和触发器。
6. [组合清单](release.py)固定 49 个候选组件。[回退输入](refresh.py)在手机完成单包更新后，重新绑定回退 RPM 和真实板级包头清单，不改写历史事务。整合包和真实系统的基线有明确区别。旧版本下的运行仅可重放原始记录。

## 设备更新与回退

[单包入口](disk.py)不提供重启或热加载。默认 check，要求已绑定的原启动、完整回退包、插件未加载、当前服务运行且相关包和 794 个其他包的摘要一致。[单包事务](install.sh)的反向选择为 rollback-unloaded，限原会话、原包已验证且插件仍未加载。它可能改变真实系统，不属于上方离线复核命令。后续启动或服务变化后不得重用旧预检。激活后回退需要重新确认运行进程和对应内核、针对该次会话制定恢复方案。

[启动后检查](check-active.sh)需要前一次真实启动编号，核对目标内核、两个 RPM 包头之一、完整模块清单、插件 inode、实际 D-Bus 对端和两个读数。只证明提供者身份及温度可读性。机身表面测点、校准、真实负载保护、深睡唤醒与端到端电源管理需要独立证据。[系统级检查](../../../system/next-start.sh)仍要求其他模块也已激活。
