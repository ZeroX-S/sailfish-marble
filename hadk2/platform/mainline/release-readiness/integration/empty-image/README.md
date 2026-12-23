# 在 marble 内存中从空根安装 Sailfish OS

[安装、挂载与恢复报告](../../../../../../../work/marble-mainline/empty-image-20261219/RESULT.md) · [第 9 版试验根](../trial/README.md) · [旧空根构建记录](../standalone/README.md)

## 可复核范围

[输入清单](receive.py)对 795 个 RPM 进行限速读取，核对每个文件的全长摘要。真实手机的[接收脚本](receive.sh)只接受独立临时目录。在构建前核对开机编号、原有服务、温度、屏幕、可用内存和真实 RPM 数据库。输入传输不读写分区。没有自动控制手机启动、刷写、网络或服务的入口。

[安装顺序](assemble.py)来自已经验证的 ARM64 引导包组。它将空根安装分成 16、58、646、32、43 五批，检查每一步的数据库内容。使用包头中的原脚本和触发器。临时提供指纹包的数字属主和属组，完成后撤销。[隔离层](isolate.sh)在独立的挂载、网络、UTS、IPC 和 PID 命名空间中运行。包管理器从归档解包产生。它和目标根都不含真实系统总线、显示服务、用户目录、块设备和音频节点。安装进程只有文件、属主、组、chroot 和文件能力相关权限，不能控制系统时钟、加载模块或重启。外层只在本次命名空间里处理新建挂载。所有安装只用于一次性内存根。

[临时设置](prepare-files.sh)核对 99 个输入，临时提供原先单独测试的 14 个启用链接、13 个屏蔽项和四个配置文件。[引导检查](validate.sh)使用真实 initramfs 的 BusyBox。[厂商树检查](android.sh)调用目标根的 mount-android，仅向它提供本机现有的三份只读 Android 目录，使用空的临时 data。它会退出并撤回挂载。没有启动 Android init、图形服务或硬件客户端。

## 临时挂载修正

[生成器](storage.py)根据原 RPM 的精确内容产生 13 个替换文件和一个新的挂载表解析器。发布代码只并入试验内存盘，并且在原来的 86 文件核对通过后才执行。所有写入均限于内存上层，原包及生产配置保持原字节。临时文件清单、目录、权限和内容均在替换前后核对，图形准备器、启动规则、启动器中的嵌套摘要共同更新。任何不匹配均停止交接。

[挂载规则](trial-mounts.awk)和[存储检查](storage.sh)要求试验专用的 OverlayFS 上下层、同一根下的 home、无独立 home 挂载、三个实卷写保护、正确设备、启动参数、内核和本次启动编号。真实设备试验只执行文件系统分支和旧内核拒绝分支。没有伪造内核发行号或写保护状态。旧硬件路径仍须通过原逻辑卷检查。[实际试验](layers.sh)在嵌套上层执行发布，保留和撤回上层时分别核查文件和挂载。

[硬件服务配置复算](configure.sh)从新安装的设备配置和真实设备号重建配置文本。它只查询节点编号，不操作 Binder、传感器或屏幕。与运行中配置逐字节比较后调用包内规则生成器，再检查 LXC 解析、41 个文件和撤销。完整服务启动仍待实机验证。

[升级与恢复](roundtrip.sh)仅在刚生成的系统根上执行。旧包自带脚本拒绝的场景必须明确显示失败。脚本使用独立的只读基底和临时可写层，不修改生产系统及其 RPM 数据库。

## 本机只读复验

从项目根目录执行。需要原始私有证据和软件包。不启动手机命令、虚拟机或内核编译。逆向重建段仅在临时目录生成文件，结束时删除。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/empty-image
D=work/marble-mainline/empty-image-20261219
nice -n 19 python3 -B "$S/rpm_survey.py" "$D" | cmp - "$D/survey.json"
nice -n 19 python3 -B "$S/test-mounts.py" | cmp - "$D/mounts.json"
nice -n 19 python3 -B "$S/storage.py" --check "$D" | cmp - "$D/storage.json"
nice -n 19 python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
nice -n 19 python3 -B "$S/archive-check.py" "$D" | cmp - "$D/archive.json"
nice -n 19 python3 -B "$S/usb-image.py" --reverse "$D" | cmp - "$D/reverse.json"
~~~

[逐行文件归属](compare.py)读取本次安装的实际差异，并和本次 795 个包的文件表逐一核对。旧清单仍保持原值。另有[试验根启动后检查](activation.py)，将原来的启动检查增加到两次各核对 92 个运行文件、保护条件和本次启动的存储记录。只在经过授权且已经运行的候选上采集，将生成的 trial-witness.sh 用于前后两次见证。其余三份采集仍采用[前一版运行检查顺序](../trial/README.md)。以下只做离线重放。

~~~sh
nice -n 19 python3 -B "$S/compare.py" "$D" | cmp - "$D/deltas.json"
nice -n 19 python3 -B "$S/activation.py" --check "$D" | cmp - "$D/activation.json"
~~~

[内存引导文件生成](usb-image.py)基于此前同一内存传输格式，只更改 init 和关联的 FIT 内容及摘要。程序不触碰真实引导工具。候选没有发行签名，旧加载器返回时可能重置手机。真实交接、硬件激活和物理恢复仍未验证。
