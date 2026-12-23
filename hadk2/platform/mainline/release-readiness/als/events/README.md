# Marble 环境光与 MCE

[传感器与 Qt 对照](../../../../../../../work/marble-mainline/sensor-events-20261219/RESULT.md) · [低负载构建及亮度策略实测](../../../../../../../work/marble-mainline/sensor-events-20261219/POLICY.md)

## 用已有记录复核

在仓库根目录依次运行。三个 Python 程序都只使用归档和本地源码。使用 Python 3.11 以上、Git 和 bsdtar。

~~~sh
L=platforms/xiaomi/marble-sailfish/mainline/release-readiness/als/events
D=work/marble-mainline/sensor-events-20261219
set -eo pipefail
nice -n 19 python3 -B "$L/verify.py" "$D" | cmp - "$D/verified.json"
nice -n 19 python3 -B "$L/verify-policy.py" "$D" | cmp - "$D/verified-policy.json"
nice -n 19 python3 -B "$L/verify-joint.py" "$D" | cmp - "$D/verified-joint.json"
~~~

## 构建与验证顺序

1. [只读检查](low-load-state.sh)核查 SSH 已绑定的本次启动、已装包、进程启动时间、温度和其他构建进程。[服务清单](mce-inventory.sh)区分原始可执行文件和当前服务实际映射的板级版本。
2. [源码准备](mce-source.py)从原始 MCE 1.122.7 归档解出核心源文件，包含 SystemUI 的头文件。保留既有 Goodix 缩放补丁，另加[时间戳判断](first-timestamp.patch)。Git 的仓库发现范围止于新临时目录，四份输出摘要均须匹配。第 12 次中断的输入不能复用。
3. [单任务入口](build.py)的 `--build-mce` 仅允许在已绑定手机的内存目录中构建一次。[编译步骤](mce-build.sh)每个文件后等待一秒，逐个链接和检查。只有远端清理成功、输出摘要与日志一致时才接收产物。每次都用全新的 `buildN`，不复用失败或中断的目录。
4. [ELF 对照](mce_abi.py)核对原版板级二进制和独立构建结果的动态符号、重定位和共享库。[亮度试验](policy.py)在私有总线和私有进程中对照空来源、模拟明暗变化及 TCS3701。MCE 没有实际屏幕、电源或音频设备。独立读取器时间戳来自接收时的单调时钟。
5. `--package-mce` 只打包已核对的文件，使用[单线程打包步骤](pack-policy.sh)和[第 3 版规格](light-policy.spec)。[临时安装与降级](policy_trial.py)先检查旧内核拒绝 hadk2、错误触控配置拒绝升级，再从私有系统根安装的 RPM 取回两个插件和 MCE。退回旧包后检查原文件、权限、包头与入口。随后在独立环境运行取出的文件。
6. [加载检查](policy-loader.sh)逐个解析 24 个模块，用 `--version` 退出，不调用模块初始化。亮度试验只初始化原亮度滤波器和测试观察器。测试代码、模拟输入、SSC 读取器都未放入 RPM。

7. [组合验证](joint_policy.py)用第 5 版归档作来源，更新两个清单项。`--prepare` 只在新目录生成输入清单和脚本。`--run` 经 SSH 分段发送 48 包组合及回退包，手机使用私有挂载空间、单核和有上限的内存盘。整组不自动运行安装脚本。[额外检查](policy-precheck.sh)分别对两个临时根的板级文件和发行版文件执行从 RPM 取出的光感安装前脚本。

所有实机步骤使用受信 SSH 绑定及新的日志名称。上面两个离线命令不会自动执行这些步骤。RPM 仅在临时根测试。系统安装、服务切换、新内核启动和分区回退仍需分别验证。

