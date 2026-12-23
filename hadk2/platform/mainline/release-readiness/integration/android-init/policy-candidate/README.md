# 七文件 Android 启动策略的私有回退试验

[真机结果](../../../../../../../../work/marble-mainline/android-init-20261219/recovery/RESULT.md) · [处理正式第 10 版的代码](../second-stage/README.md)

本包只用于回归早期七文件样本，含供体文件，不得公开分发。测试根位于独立挂载命名空间。包只保存只读数据，启动脚本仅在临时目录恢复元数据以验证挂载和语法。正式启动仍需第 10 版单独的 42 项规则和配套内核。不能把这份 RPM 装入生产系统代替第 10 版。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/android-init/policy-candidate
D=work/marble-mainline/android-init-20261219/recovery
nice -n 19 python3 -B "$S/package.py"
nice -n 19 python3 -B "$S/verify-package.py" | cmp - "$D/verified.json"
~~~

默认命令只读。仅在确认的本次实机环境可选用 package.py --private-build buildN BINDING 在新目录重打包。单核低优先级，使用临时 ARM64 工具环境。[试验](trial.sh)在绑定设备的 upload-probe.py 下使用相同摘要的 candidate.rpm 作为输入，单独保留输出与外层退出码。每次使用新的日志名。先以返回 73 测试命名空间销毁，再在新副本撤销挂载和卸载包。PID、启动时间、服务重启次数、Android 配置、800 个包头及临时目录均须复原。没有执行 Android init。
