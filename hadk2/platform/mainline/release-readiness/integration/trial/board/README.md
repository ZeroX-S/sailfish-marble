# 保留完整设备树的 RAM 第二阶段

[离线结果](../../../../../../../../work/marble-mainline/hadk2-fit-refresh-20261220/RESULT.md) · [已验证的第 10 版输入](../../android-init/second-stage/first-image.py) · [第一阶段尺寸与地址校验](../transport.py)

从仓库根目录执行以下只读复验。需要原本机私有输入、Python 3.14、fdtput 和 fdtget。没有网络、SSH、启动、修改分区或写入现有输入的步骤。试验逆向重建只在一次性目录中执行。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/trial/board
D=work/marble-mainline/hadk2-fit-refresh-20261220
nice -n 19 python3 -B "$S/check.py" "$D" | cmp - "$D/verified.json"
~~~

[构建入口](refresh.py)只接受名称为 hadk2-fit-refresh-20261220 的私有目录。参数依次给出目录和 pair1 或 pair2，以 ram1 或 ram2 为输入。已有输出会被拒绝。使用旧版完整板级树，任何旧属性变化都会阻止发布文件。逐个核对供体内核版本、面板、RTC、GPU、热敏通道、外设、完整启动参数、恢复入口及早期模块。仅撤销新增属性即可还原旧设备树字节。[复验程序](check.py)独立调用 AOSP 封装器并验证完整第二阶段。旧载荷和错误对照保留原始摘要。该程序验证离线文件，不判断手机已经安装、启动或恢复。
