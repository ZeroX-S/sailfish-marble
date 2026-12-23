# Marble 的 ARM64 定时唤醒对照

[测试结果](../../../../../../../work/marble-mainline/sleep-20261219/RESULT.md) · [驱动和锁的核对](../../../../../../../work/marble-mainline/sleep-20261219/verified.json) · [两版时间比较](../../../../../../../work/marble-mainline/sleep-20261219/timing.json)

## 离线复验

在仓库根执行。使用 Python 3.11 或更新版本。时间计算对照还需要 C 编译器和 patch。

~~~sh
K=platforms/xiaomi/marble-sailfish/mainline/release-readiness/kernel/sleep
W=work/marble-mainline
D=$W/sleep-20261219
python3 -B "$K/verify.py" "$D" | cmp - "$D/verified.json"
python3 -B "$K/timing.py" "$W/adaptation-rc1-20261218/ref/dsme-0.84.9/modules/iphb.c" | cmp - "$D/arithmetic.json"
python3 -B "$K/verify-timing.py" "$D" | cmp - "$D/timing.json"
python3 -B "$K/verify-repeat.py" "$D" | cmp - "$D/repeat-202612190410.json"
~~~

以下命令另开 6 个隔离的 QEMU 客体，要求 Apple Silicon、HVF、现有私有系统样本、固定的模块和 RPM。每次生成新运行编号，不覆写历史记录。所有电源操作均限定在来宾中。不能在手机 shell 执行来宾内文件。

~~~sh
bash "$K/repeat.sh"
~~~

## 程序和试验层次

- [run.py](run.py)不连接主机物理设备、串口或网卡。加载核对过的 7.2.8-marble-hadk2 Image。普通系统镜像以只读方式运行，所有写入位于 RAM 的 OverlayFS 上层。虚拟机仅启用测试所需模块。没有手机身份材料、声卡或真实电源键。
- [手机电源清点](phone.sh)与[进程文件核对](match.sh)和[已有定时器标志](capability.sh)只读取公开的系统配置、统计和装载状态，未申请实际休眠或设置 RTC。
- [virt_wfi.c](virt_wfi.c)与[idle-build.sh](idle-build.sh)在已验证的 lab 内核输出上构建仅限 ARM virt 的空闲回调，不能用于实体机。[automatic.c](automatic.c)加上 [auto-build.sh](auto-build.sh) 使用原 MCE 唤醒锁源码。[delayed.c](delayed.c)只对核实过的虚拟来宾 DSME 进程施加受控的消费延迟。[listener.c](listener.c)通过 [build.sh](build.sh)使用 libiphb 的实际 ABI 编译两次。
- [epoll-build.sh](epoll-build.sh)在 Linux 构建机内独立的 sleep-virt 目录从 0.84.9 构建原版、定时器保护和整秒修正三个模块。它会验证输入压缩包、MCE 头文件、原 ELF、导出符号和依赖。工作目录与[USB 构建](../../mtp/README.md)中的 5.3.0.26 sysroot 同级。只在 Linux 构建环境运行。两个独立源码修正为 [wakeup.patch](wakeup.patch) 与 [whole-seconds.patch](whole-seconds.patch)。
- [package.sh](package.sh)需要新输出目录名及 guard 或 timing。包仍要求匹配版本的 DSME、板级适配与内核。只有模块配置与校验过的基线匹配时才接受就地替换。两个实验版本均验证从 1.hadk2.2 安装及退回到该版本，不支持两实验版互相覆盖。没有更改真机上的温度配置。
- [transaction.sh](transaction.sh)只接受指定虚拟机、只读试验盘与临时根。它安装和验证两包，在独立 bind 挂载上临时选择 3 个 DSME 模块，验证后卸载临时挂载、移除新增包并降级。需要真实 MCE 进程和 cpu-keepalive 的行为，不能根据仅有进程或文件名进行验收。

回归记录中关机阶段保留了虚拟闪存的挂起提示。不能据此推断实际机型的系统关机、实体 RTC 或闪存表现。
