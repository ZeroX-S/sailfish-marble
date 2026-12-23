# Marble 第 9 版启动规则与独立 LXC 复验

[真机记录](../../../../../../../../work/marble-mainline/init-runtime-20261219/RESULT.md) · [第 7 版规则编译器](../delivery/README.md) · [第 8 版温度与回退](../../monitor/session/README.md)

本目录区分三件事。LXC 是否真正挂载候选文件，Health 是否能在隔离的 Android 库与 Binder 上响应，以及 systemd 238 如何选择启动器。**完整 Android init 尚未在候选上运行。** 本地重放不连接手机，设备测试不会使用生产容器执行试验脚本。

## 本地重放

从项目根目录依次运行。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/android-init/harness
D=work/marble-mainline/init-runtime-20261219
nice -n 19 python3 -B "$S/publish.py" --check "$D" | cmp - "$D/inputs.json"
nice -n 19 python3 -B "$S/validate.py" "$D" | cmp - "$D/verified.json"
nice -n 19 python3 -B "$S/joint-proof.py" "$D" | cmp - "$D/verified-joint.json"
nice -n 19 python3 -B "$S/unit-proof.py" "$D" | cmp - "$D/verified-unit.json"
~~~

## 版本选择与撤销

[打包入口](publish.py)从已核对的 hadk2 板级启动器生成 [选定路径](0001-prepare-before-lxc.patch)，保留启动器属主。原来的 52 份规则和摘要保持不变。另加[服务覆盖文件](zzz-marble-hardware-policy.conf)、[选择器](select.sh)、[参数规则](select.awk)、[准备入口](prepare.sh)、启动器副本和校验清单。测试用程序和供体文件均不打包。

正常启动不含选择参数时，选择器交给原版 start-android。试验参数 `marble.hardware_policy=1` 只设计给独立可恢复的 hadk2 引导。原有引导文件没有新增此参数，脚本不写入启动参数。参数重复、无效或处在参数分隔符后面时拒绝。选定路径要求真实板型、内核、宿主准备和固定输入成立。处理顺序如下。

1. 复核原始启动器、候选启动器和图形准备状态，按原版顺序准备配置、编解码器和 Binder 条目。不得以预先生成的配置覆盖该阶段。
2. 准备程序保留外层 0755 权限，只在临时的 0700 根中生成文件。只复制受控输入和原有 BusyBox，调用未改动的规则编译器。校验内容、属主、文件模式、路径和基础配置，整目录发布。选定后准备失败会退出，不会退回另一套未经验证的规则。
3. LXC 读取已发布的 android.conf。停止路径仍由原启动器管理。正常清理只在容器已停止、所有输出与原始记录一致时撤销，未知文件会使清理拒绝。保留错误时的运行目录供人工审阅。测试版本的安装和撤销仅在私有 RPM 根进行，不改当前 systemd 服务。
4. 启动器仍将属性套接字稳定视作启动其他宿主服务的先决条件。它不会宣告系统整体已启动。真实验收继续使用 [Android 进度核查](../progress.py)及[开机检查](../../check-boot.py)，另检查切回原配置的物理恢复。

## 隔离试验

- [首次挂载](exercise.py)重建 217 个真机输入和 41 项覆盖。[LXC 环境](runtime.sh)为新名称及独立配置目录，读取[测试 PID 1](guest.sh)核对五个命名空间、已读文件的摘要、设备号、inode 和只读挂载。外层用单独的挂载视图重定位路径，避免接触运行中的 Android 容器。
- [扩展用例](health_case.py)只导入[列出的只读内容](imports.inc)。新建的 Binder 节点分别与生产设备比对，拒绝重用。系统与厂商目录挂载只读，套接字及数据目录只在测试环境中创建，控制脚本和服务均为 UID 1000，无能力、不允许获取新特权。禁止使用真实属性控制、输入、相机、音频、闹钟和块设备。
- [专用分派程序](dispatch.c)只接受该次启动的原厂 hwservicemanager 对 IHealth 的特定请求，并只启动固定的原版 Health 二进制。它读取真实测试挂载中的接口声明。不会转发属性写入，不是通用 Android init。帧格式按 [Android 12.1 Bionic](https://android.googlesource.com/platform/bionic/+/refs/tags/android-12.1.0_r1/libc/bionic/system_property_set.cpp)，服务发现参考 [init 接口说明](https://android.googlesource.com/platform/system/core/+/refs/tags/android-12.1.0_r1/init/README.md)。[采样](health.sh)使用独立节点上的原厂 lshal。枚举返回 72 需要保留受限原因和两个接口，数据调用必须均返回 0。
- [两种模式的完整复核](combo.py)把生成器包装、发布、独立 LXC 和服务发现串起来。新的 0755 试验工作区仅可位于受限路径，核对真实 LXC 服务的 41 个文件挂载。基本配置中有真实显示、传感器、控制和共享硬件路径，试验用隔离前缀代替这部分。原版启动器、完整命令和实际生产 init 没有运行。
- [49 包组合](joint9.py)沿用 current2 的回退包，清除新版执行入口及服务覆盖后才能降级，核对已装启动器及 6 个 libhybris 包。与前版相同，事务禁用自动脚本和触发器，另执行限定的前置逻辑。
- [单元校验](unit.py)使用同版本 systemd-analyze 的 verify 模式和六份匹配的基础配置。程序运行于独立 chroot，只能操作测试子树与自己的临时控制组。禁用自动生成器、手册检查和系统总线。[校验](unit-proof.py)要求原始、候选、故意错误及撤销四种解析结果和完整的加载诊断对照。此处不启动目标单元或系统管理器。
