# Marble CSD 配置与依赖检查

[实机记录](../../../../../../../work/marble-mainline/csd-20261219/RESULT.md) · [61 项配置对照](../../../../../../../work/marble-mainline/csd-20261219/CASES.md) · [官方硬件适配清单](https://hadk.sailfishos.org/ha-checklist/)

工具只检查配置、依赖和记录。没有 CSD 启动和测试执行入口，不能得到工厂测试的通过标志。没有在此处设置官方屏蔽项。正式测试是否启用由原版程序、实际设置和运行上下文决定。

## 本地重放

从仓库根目录顺序执行，使用同一批本地归档。无需手机、虚拟机或网络。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/system/csd
D=work/marble-mainline/csd-20261219
nice -n 19 python3 -B "$S/index.py" "$D" | cmp - "$D/selected.json"
nice -n 19 python3 -B "$S/catalog.py" "$D" | cmp - "$D/cases.json"
nice -n 19 python3 -B "$S/catalog.py" "$D" --md | cmp - "$D/CASES.md"
nice -n 19 python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
~~~

[索引解析](index.py)固定目标版本、仓库地址、包路径、数量和 SHA-256，用已验证签名的 Jolla 仓库元数据核对。明确请求获取时才下载单包。两个专有包仅供本地核对，不加入工程包或发布目录。内容 RPM 仅作依赖输入，不展开、播放或复制其中素材。完整摘要复核包括本次工作目录的 receipt.sha256。

[设备基线](live.sh)比对真实 SSU、包名、三个配置文件的归属和关键进程。正式只读取证通过现有固定设备绑定执行。[依赖检查入口](trial.py)用当前会话的受限传输入口，参数为 `--test-only DIR trialN BINDING`，只在当前目标启动且已有的设备条件匹配时有效。使用全新目录，单核、nice 19、传输上限 1 MiB/s。它不会重连其他设备。

[独立配置视图](replay.sh)使用受限 tmpfs 和独立挂载命名空间，按 90、91、92 的顺序读回能力，逐个改变私有副本中的一个值。两项默认值分别由临时覆盖文件设为零并恢复。[RPM 试验](trial.sh)在复制的数据库上限定只查询或试装，禁止脚本和触发器。原始根及临时根清单在试验前后分别比较。结束后验证 [原系统](after.sh)的目录、音频、进程和配置。

[目录解析](catalog.py)只读取已固定摘要的测试清单元数据和页面名称。它独立核对全满足、任一满足及老化备用条件。[项目分组](groups.tsv)提供相关项目和试验所需条件，避免将缺少某个声明等同于没有硬件。[复核程序](verify.py)将主包、内容包和捕获插件三步结果分开，包含缺失行、重复行和末尾退出码对照。第一轮配置证据单独保留，只有第二轮完成了全部依赖检查。
