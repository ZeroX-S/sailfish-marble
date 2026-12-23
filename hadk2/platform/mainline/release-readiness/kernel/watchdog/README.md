# Marble 7.2.8 看门狗候选

[试验记录](../../../../../../../work/marble-mainline/watchdog-20261219/RESULT.md) · [验收表](../../../../../../../work/marble-mainline/integration-20261219/MATRIX.md)

## 离线复核

在仓库根目录依次执行。所需的本机输入包括原厂引导树片段、此前的两份 Android 日志、原始内核及 DSME 文件和本次的独立构建结果。只从本地镜像中读取指定设备树切片，不连接手机，不编译或启动内核。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/kernel/watchdog
D=work/marble-mainline/watchdog-20261219
nice -n 19 python3 -B "$S/derive.py" "$D" | cmp - "$D/patches.json"
nice -n 19 python3 -B "$S/board.py" "$D" | cmp - "$D/hardware.json"
nice -n 19 python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
~~~

[硬件复核](board.py)分别检查所选的原厂基础树、覆盖、历史运行时树和主线候选，并核对两次[被动采集](observe.sh)及[程序归属](check-owner.sh)。只输出白名单字段，原始内核日志不随报告分发。Linux 启动时的设备树描述与固件直接报告的 UID 是两个独立输入。

[源码处理](derive.py)固定原始文件摘要。它从未应用旧跟踪补丁的 7.2.8 文件开始。不要在旧的 0001-observe 补丁上叠加本轮补丁。[发现修正](candidate/0001-marble-scm-watchdog-discovery.patch)保留原有 UUID 优先，参考 [Qualcomm 标识的补丁](https://lists.openwall.net/linux-kernel/2026/11/09/62)，在 SCM 设备的 watchdog_discovery 子目录只读提供 wdt_uid、wdt_route、wdt_error。读取时不会触发固件访问。unmatched 包含调用不受支持的情况，不等于硬件不存在。

[恢复修正](candidate/0002-marble-gunyah-watchdog-resume.patch)参考[上游恢复路径](https://lists.openwall.net/linux-kernel/2026/11/09/960)，额外将错误码传回挂起与恢复回调。没有改变设备打开、超时重编程、关机或探测行为。[原来的构建脚本](build.sh)只验证早期日志方案，其结果不能用于本轮两个补丁的内核对象验收。

[内存模型](model.py)从对应版本提取发现、探测、启停、挂起恢复和 DSME 代码。仅[发现测试](discovery.inc)和[内存后端](life.c)实现模拟调用，不编入实际 SMCCC 传输或重启函数。[单任务构建](model-build.sh)检查程序依赖、导入和指令，确认边界后在私有工具目录运行。每次使用新的 runN，两个原始构建分别保存在 run1 和 run2。本模型不具备真实看门狗节点、复位能力或上机安装入口。
