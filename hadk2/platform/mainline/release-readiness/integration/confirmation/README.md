# 试验根的槽位确认检查

[手机时间线和试验结果](../../../../../../../work/marble-mainline/confirmation-20261219/RESULT.md) · [新版空根组装器](../standalone/stage.py)

在仓库根目录执行已有记录的轻量复核。不会启动虚拟机、连接手机或操作分区。

~~~sh
set -eo pipefail
J=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration
D=work/marble-mainline/confirmation-20261219
nice -n 19 python3 -B "$J/standalone/test-layout.py" work/marble-mainline/standalone-20261219 | cmp - "$D/held-layout.json"
nice -n 19 python3 -B "$J/confirmation/verify.py" "$D" | cmp - "$D/verified.json"
~~~

[现状](observe.sh)、[版本检查](parser.sh)及[收尾检查](post.sh)仅查询已有状态和日志。不调用槽位程序。[单文件构建](build-check.py)复用已校验的 Sailfish ARM64 工具包和限速入口。[条件程序](condition.c)仅使用本机版本的 condition_new 和 condition_test 接口验证两个固定条件。

[试验包准备](assemble.py)从两个固定摘要的 RPM 读取服务内容和启用链接元数据，不提取槽位工具。[运行入口](entry.sh)与[隔离环境](view.sh)建立临时内存盘和独立进程、挂载、网络及 IPC 环境。[保护脚本](protect.sh)只接受试验路径，不提供移除真机配置或运行确认服务的命令。[测试](test.sh)在空副本完成服务文件的替换和撤销。新的升级演练在放入目标服务前用 --stage 建立保护，替换后用 --verify 检查。空根使用 [stage.py](../standalone/stage.py) 自带的相同条件。

实际文件测试不等于 RPM 自动安装、完整服务管理器启动或真机槽位切换。此处的保护不自动进入正在运行的系统、现有 RPM 或发布镜像。
