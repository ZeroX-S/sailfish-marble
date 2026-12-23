# Marble 服务监控

手机后续安装了[背光时序包](../light/current/README.md)。回退到 799 条记录后，才可使用本页的历史恢复脚本。

[真机结果与待验项](../../../../../work/marble-mainline/supervision-20261219/RESULT.md) · [整机验收](../../../../../work/marble-mainline/integration-20261219/MATRIX.md)

## 设计

[watch.c](watch.c)只读取 systemd、子进程存活状态和调制解调器的两个就绪条件。没有启动、停止或配置硬件的接口。IMS 数据与定位监控使用 pidfd 等待。相机、振动和调制解调器还要核对服务状态，保留 2 秒间隔，以一个常驻连接查询。额外查询远端处理器状态和 netmgr 套接字的只有调制解调器监控。每个等待器启动时关闭继承的额外文件描述符，设置父进程终止信号，在父进程更换或系统管理器查询超时后退出。

[render.py](render.py)读取仓库中通过摘要核对的本机脚本，为五条服务在报就绪后插入一段等待逻辑，保留原有的判断和退出清理。原版负责编排启动、设备注册和关闭。任一等待器退出时，父脚本重新执行原来的健康检查。包内原始文件列表、命令和加载路径都独立校验。相机和振动仍会先校验原有运行目录，随后对服务模式选择新文件。没有修改相机算法、音频链路、基带参数、定位授权或网络规则。

## 复核

在仓库根目录执行。离线核对只使用本轮已有的脚本和记录。

~~~sh
source .codex-private-recovery/marble-current-paths.sh
SRC=$P/supervision
OUT=$W/supervision-20261219
set -eo pipefail
python3 -B "$SRC/check.py" "$OUT" | cmp - "$OUT/result.json"
~~~

[单任务构建](compile.py)及[打包](pack.py)依赖之前已核对的工具链档案。手机端使用 CPU 0、nice 19 和独立临时目录。需同一绑定、相同文件身份和新的输出编号。构建未使用主机编译器。源快照由 [agents.sh](agents.sh)、[providers.sh](providers.sh)、[source.sh](source.sh) 和原版 RPM 对照。shell 启动脚本的检查包括手机实际的调整，不能只取旧包文件替代。私有验证通过 [trial.py](trial.py) 和原项目的 upload-probe.py 完成。只运行取自包内的监督部分，退出、父进程终止和缺失输入由一次性试验对象触发。此处没有测试重启或实际故障恢复。

[只读检查](current.sh)在手机上核对已安装包、五个服务实际子进程、pidfd 数量及其所属 cgroup、原有路由和临时目录。使用与启动编号相符的绑定后，可执行下列命令。只给远端脚本设置 EXPECT_LOADED=1 才要求五个服务均已激活。该严格检查已在待生效状态实测返回 1。

~~~sh
python3 -B "$I/phone.py" "$SRC/current.sh" --seconds 30 --log "supervision-$(date +%Y%m%d-%H%M%S).log"
~~~

## 回退

当五个原服务仍使用原有入口、包头摘要精确匹配本轮 799 条记录时，[undo.sh](../../../../../work/marble-mainline/supervision-20261219/undo.sh) 配合原项目 upload-probe.py 和 [watch.rpm](../../../../../work/marble-mainline/supervision-20261219/pack1/watch.rpm) 可移除这一个包。它不发出任何服务重启或重载命令。已执行两次私有根撤销和生产根删除预检。实际生产根保留该包。若管理器已重读配置、服务已重新启动或清单已变化，必须核对当前进程与配置，不能直接重用本次入口。

撤销前一批 Qt 更新需要先恢复到 798 条原始包头，见[光感回退说明](../light/README.md)。包头回退不覆盖整机回退。
