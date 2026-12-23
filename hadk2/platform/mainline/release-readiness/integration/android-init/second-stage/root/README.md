# 第 10 版根归档复验

[实机、完整归档和局部恢复结果](../../../../../../../../../work/marble-mainline/halium-loops-20261219/root-session/README.md)

以下命令从仓库根目录开始，使用 Python 3.14、libarchive 和本机 e2fsprogs。按顺序执行，无手机访问、VM、启动或挂载。

~~~sh
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/android-init/second-stage
D=work/marble-mainline/halium-loops-20261219
T=$D/root-session
set -eo pipefail
nice -n 19 python3 -B "$S/root/receipt.py" "$D" --check | cmp - "$T/reconciled.json"
nice -n 19 python3 -B "$S/root/filesystem.py" "$D" | cmp - "$T/restored.json"
~~~

快速复核验证原始的完整读回凭证和源清单，重放实机安装记录以及选定的 ext4 写入和撤销。以下独立命令还会重新解压和读回 2 GiB 私有归档。

~~~sh
nice -n 19 python3 -B "$S/root/verify_tree.py" "$D" root1 | cmp - "$T/verified1.json"
~~~

[原始采集器](capture.py)仅适用于一次性的全新安装临时根，旧 input2 已回收。保留 case1 的失败和 case2 的成功。重新生成归档时可完全离线复用 case2 和原始的本机输入，向 [combine.py](combine.py) 指定 D、case2 和未使用的 rootN 目录。不会从用户正在运行的系统直接复制文件。工程归档、模块、供体和设备绑定均不得公开。

[样本选取](subset.py)仅创建本机私有的内容索引，要求新的输出位置，现有 selection.json.zst 已生成。[ext4 试验](filesystem.py)使用自己新建的未挂载文件，测试后回收。目录按实际元数据构造，编号临时文件与归档目标路径分离，不执行软件载荷。该试验与 795 包安装、实际早期引导和物理分区恢复分别判定。
