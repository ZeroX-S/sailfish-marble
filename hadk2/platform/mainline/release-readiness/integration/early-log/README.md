# Marble 早期内核日志

[实机时间线](../../../../../../../work/marble-mainline/early-log-20261219/RESULT.md) · [普通启动判定](../README.md) · [充电分支](../charge/README.md)

## 在本机重放

在仓库根目录以普通用户运行，保留实验目录和先前的原厂、ADC、内核与编译输入。前两条命令核对小文件和已有构建记录。第三条读取两套新引导文件及原始对照，核对 FIT、加载器和初始内存盘。第四条在临时目录做一次反向恢复，结束后自动撤销临时文件。四条都不连接手机，不重新编译或运行虚拟机。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/early-log
D=work/marble-mainline/early-log-20261219
nice -n 19 python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
nice -n 19 python3 -B "$S/timeline.py" "$D" | cmp - "$D/timeline.json"
nice -n 19 python3 -B "$S/unpack.py" "$D" | cmp - "$D/archive.json"
nice -n 19 python3 -B "$S/reverse.py" "$D" | cmp - "$D/reverse.json"
~~~

## 信息来源与限制

[运行状态](inventory.sh)、[归档分布](retention.sh)、[逐文件复核](segments.sh)分别核对设备、服务时刻、内核原始时间和接收时间。该版手机的 dd 不支持 iflag=nonblock，首次日志里没有读到独立的序号。后续改用[静态读取器](window.c)。不使用清空操作、修改日志等级、写入内核日志或转出原文。[Linux 设备接口](https://raw.githubusercontent.com/torvalds/linux/master/Documentation/ABI/testing/dev-kmsg)说明了每次打开的读取位置、序号与溢出处理。

[实机工具构建](build.py)只在已绑定的手机内存目录进行，限速每秒 1 MiB，只使用 CPU 0 和单任务。解析器和静态程序分开编译，取自同一源文件。[测试输入](cases.inc)不会打进读取器。静态库来自与原系统匹配的 glibc-static 2.41+git6-1.12.1.jolla.aarch64，使用已核验的 Jolla 仓库元数据检查摘要。它未安装至生产系统。

[离线生成器](stage.py)以已有救援 init 和[充电策略](../charge/derive.py)为输入，增加[临时文件生成逻辑](hook.sh)与[运行时单元](bridge.service)。通过 [systemd 238 的运行时搜索路径](https://raw.githubusercontent.com/systemd/systemd/v238/man/systemd.unit.xml)和[文件输出实现](https://raw.githubusercontent.com/systemd/systemd/v238/src/core/execute.c)在新启动的 /run 写入三份摘要。仅在挂载临时目录后、交给系统前各执行一次快速读取。后续独立读取持续至本次开机单调时钟的第 95 秒，计时器和记录数量均设上限。缺设备、服务冲突或临时目录不可用时，原引导逻辑继续执行，完整证据判定会拒绝缺失的摘要。没有改写 journald 配置、日志限额、默认内核参数、实际系统或用户文件。

[隔离试验](lab.py)通过[独立挂载](view.sh)运行[试验脚本](lab.sh)。只在私有目录中准备 initrd 工具、指定启动编号和只读 kmsg。未运行 PID 1、systemd 管理器、引导命令、块设备访问或真实充电切换。实际系统已运行超过 95 秒，所以 follow 只执行了一次读空缓冲区的操作。不能据此推断系统早期的持续采样有效。

[配对程序](bundle.py)仅生成离线工程副本，以之前核验的 12 路 ADC 板级候选为基础。每次使用新的 bundleN 目录，内核及设备树保持原字节，加载器更新 FIT 摘要，保留原厂外层头格式。包含原有救援材料，只保留在本机，不作为公开发行包。未接入已在临时根验证过的 Android 规则或实际看门狗驱动。

[反向恢复](reverse.py)以新成品和原有 PID 1 脚本为输入，移除读取器，恢复早期 init、原档案长度和配套加载器。最后才读取上一版镜像做逐字节对照。该过程没有真实分区输入，也不调用引导或刷写工具。

## 真实开机后如何判读

[只读收集](collect.sh)在独立授权的启动完成后检查三份摘要、启动编号、单元来源、读取器摘要、启动画面记录和权限。外层连接仍需按新设备状态重新核验。将该次采集记录单独保存，再用 [coverage.py](coverage.py) 的 --previous 参数传入先前的启动编号。

- 退出 2 表示输入缺失、格式错误、旧记录或不同版本混合。
- 退出 1 表示覆盖不全或捕获了应检查的错误。多次读取的区间可能重叠，错误计数保留在各自区间，不能相加。
- 退出 0 仅表明该次读取从首条内核记录连续覆盖至启动交接，所列错误条件没有触发。成功必须有新启动编号、内核与主板标记、三个时序正确且连续的区间，以及与启动画面结束相交的真实后续采样。现有 7.2.8 的普通开机检查仍独立执行，不接受补采作为新启动。
- [GPU 事件](gpu-timeline.sh)与[同一接收时钟](align.sh)分别核对错误类别与 MCE 状态。[分组逻辑](timeline.py)要求两次读取的原始时间匹配，按 POWER_UP 至 OFF 划分区间。它不触发显示或 GPU 客户端，也不用于进程归因。
