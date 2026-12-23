# WCN6855 状态环计时试验

[同机证据和边界](../../../../../../work/marble-mainline/idle-20261220/RESULT.md) · [默认关闭的候选](0001-marble-ath11k-idle.patch)

从仓库根目录顺序执行。只重放留存资料，无 SSH、挂载、VM 或内核构建。

~~~sh
S=platforms/xiaomi/marble-sailfish/mainline/idle/current
D=work/marble-mainline/idle-20261220
set -eo pipefail
nice -n 19 python3 -B "$S/candidate.py" "$D" | cmp - "$D/patch.json"
nice -n 19 python3 -B "$S/trace.py" "$D" | cmp - "$D/rings.json"
nice -n 19 python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
~~~

- [inputs.py](inputs.py)从固定的 pmaports 清单验证 Linux 7.2.8，仅选择无线驱动文件。首次解包要求新的 ath11k 子目录。补丁只在临时目录中应用，并用反向操作逐文件复原。未进入默认构建或现用固件。
- [timers.sh](timers.sh)统计内核定时器。[latency.py](latency.py)生成 CPU 时序脚本，[status_count.py](status_count.py)生成只含六项允许函数和定时器边界的事务。使用同一已绑定的 phone.py，临时实例用完即回收，未开启全局跟踪。先验证内核和运行身份，不读取网络包。初始返回值试验 [reaped.sh](reaped.sh)在此内核上不受支持。
- [model.py](model.py)在受限手机工具目录中编译一个 ARM64 测试单元，复用已验证的串行工具链、CPU 0、nice 19 和 152 MiB 地址空间上限。它从补丁代码提取计时器、匹配条件、忙状态判断和恢复函数。[模型](model.c)只模拟时钟和描述符返回，不能替代实际网络压力或休眠测试。原手机不加载新模块。
