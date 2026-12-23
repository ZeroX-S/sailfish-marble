# Marble 配对引导与只读试验根

[实机记录与限制](../../../../../../../work/marble-mainline/paired-trial-20261219/RESULT.md) · [原引导](../early-log/README.md) · [第 9 版规则](../android-init/harness/README.md) · [空根与回退](../standalone/README.md)

这里的 boot 仍从 boot_a 读取 FIT。它不能单独用作 B 槽后备或一次性内存启动，也不含完整试验根。救援材料和包内容保留在私有目录。没有面向设备的安装或刷写入口。

## 离线复验

在仓库根目录执行。需要本机的私有记录，Python 3、bsdtar 和 Bash。各命令为单进程顺序运行，不启动虚拟机或连接手机。最后一个步骤在一次性工作目录重新压缩内存盘，不编译内核。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/trial
D=work/marble-mainline/paired-trial-20261219
nice -n 19 python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
nice -n 19 python3 -B "$S/compose.py" --check "$D" | cmp - "$D/clean.json"
nice -n 19 python3 -B "$S/profile.py" "$D" | cmp - "$D/profile.json"
nice -n 19 python3 -B "$S/archive.py" "$D" | cmp - "$D/archive.json"
nice -n 19 python3 -B "$S/reconstruct.py" "$D" | cmp - "$D/reconstructed.json"
~~~

[基础输入](material.py)核对本地 RPM 及其包头、目标文件字节和模式。[组装清单](compose.py)针对独立的 Linux 安装环境生成 795 个 RPM 的分组、摘要、预期头及安装脚本。[试验配置](profile.py)只在专用临时目录复核，与现用双卷配置使用不同入口和摘要。现用实机和试验清单的差异保留在报告里。清单未执行完整安装。

[规则](guard.sh)核对明确的试验参数、只读来源、挂载前后关键文件和链接。[卷映射](volume.sh)比较主次设备号、卷名和父设备，避免依赖符号链接表示。[生成器](derive.py)把它们加入原有救援和早期日志流程。充电启动不满足该专用试验配置。[打包](engine.py)只接受固定起点和新的 pairN 子目录。[读回](archive.py)复核两份输出、原系统的本地前缀、所有错误配对及设备树填充。[逆向重建](reconstruct.py)保留旧的加载器命令长度和原来的内存盘文件顺序。所用旧文件只用于最终比较，旧 init 为显式重建输入。

## 手机测试范围

[卷清点](inventory.sh)、[容量](capacity.sh)、[引导字段摘要](arguments.sh)和[映射核对](volume-check.sh)用于既有 SSH 绑定内的只读事务。映射核对先拼入 volume.sh。运行后进行[清理核查](post.sh)和[候选 11 只读核对](../../../parity/probe-preserved-audio11.sh)。

[隔离试验](lab.py)采用校验过的限速传输入口。它只在屏幕关闭、真实开机编号、设备型号、内核版本和软件包一致时向临时内存目录发送样本。只运行[私有视图](view.sh)内的[文件与执行测试](lab.sh)。没有提供 LVM、分区、内核控制或生产服务操作。试验只用内核可见的 PID 子集和受限文件目录。真实引导脚本只检查语法，没有执行。该测试不会修改设备上的生产包。若设备已经重新启动，需重新核实绑定并建立下一轮独立记录。

## 独立的 USB 封装和实际运行身份

[USB 文件和真机对照](../../../../../../../work/marble-mainline/paired-trial-20261219/RAM.md)记录两个同长度文件。只读[验证程序](transport.py)复用历史第一阶段的原始字节，核对启动命令和三份内部载荷，并用两种独立方式生成第二阶段。旧启动器返回时可能复位。此目录不包含 USB 发送或自动重启程序。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/trial
D=work/marble-mainline/paired-trial-20261219
nice -n 19 python3 -B "$S/transport.py" --check "$D" | cmp - "$D/usb.json"
nice -n 19 python3 -B "$S/test-runtime.py" "$D" | cmp - "$D/runtime.json"
~~~

[运行时检查](runtime.py)读取已有日志。采集必须来自同一次另行授权且已运行的试验环境，在开机 105 秒后进行。先取[早期日志](../early-log/collect.sh)保存为 early.log。随后用[试验身份](witness.sh)生成 before.log，用[图形库映射](renderer.sh)生成 renderer.log，用[完整 Android 进度](../android-init/boot-health.sh)生成 progress.log，再次用相同的身份脚本生成 after.log。每个只读采集段均须限时并校验远程退出码。不要对失败的段补写成功记录。将独立存放的记录目录作为第二个位置参数，--previous 指定之前真实的启动编号。运行时检查成功只说明列出的交接条件成立。它不执行服务，不改变槽位，也不授予安装或发行许可。测试脚本只在内存中使用构造样本。

[已装版本接口核对](runtime-shape.sh)与入口检查均未改动现用系统。实际试验启动的肯定分支尚未在手机运行，overlay 的真实挂载保护、进程视图及 systemd 条件属性仍需验证。

## 从设备包头核对发行清单

[小范围 RPM 事务](db.py)使用手机上独立的临时文件系统、网络和挂载命名空间，限制为 CPU 0 和 nice 19。读取当前设备包头后，在隔离根中移除 40 个原板级包、一份原设备配置和一个本地诊断应用的包头。操作仅针对临时库。四个基础 RPM 和六个原版 libhybris 建立试验基线，50 个包执行目标安装，其中 6 个为版本更新。装入 797 条记录后，单独的[临时配置](db-profile.sh)验证 RPM 实际文件及候选 BusyBox 规则。降级和回退仍使用临时根。事务使用 --noscripts 和 --notriggers，不替代完整新机安装、线上升级或物理回退。

[原始记录和说明](../../../../../../../work/marble-mainline/paired-trial-20261219/INSTALL.md)。在前面的仓库目录及变量环境中，以下命令只复核小文件，不启动安装。

~~~sh
nice -n 19 python3 -B "$S/db.py" --check "$D"
nice -n 19 python3 -B "$S/db-check.py" "$D" | cmp - "$D/db.json"
~~~
