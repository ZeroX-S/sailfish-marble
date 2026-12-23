# Marble ConnMan 和 WireGuard 实机复核

[本轮完整记录](../../../../../../work/marble-mainline/tunnel-20261220/RESULT.md) · [实机回退与遗留问题](../../../../../../work/marble-mainline/tunnel-20261220/verified.json)

## 离线重放

从仓库根目录执行，Python 3.14、Git、bsdtar。默认复验不联网，不执行设备操作，也不重建 ConnMan。

~~~sh
S=platforms/xiaomi/marble-sailfish/mainline/wifi-control/tunnel
D=work/marble-mainline/tunnel-20261220
set -eo pipefail
nice -n 19 python3 -B "$S/tools.py" "$D" | cmp - "$D/tool.json"
nice -n 19 python3 -B "$S/prepare.py" "$D" --drivers | cmp - "$D/pins.json"
nice -n 19 python3 -B "$S/plugin.py" "$D" | cmp - "$D/build2/src.json"
nice -n 19 python3 -B "$S/dns.py" "$D" | cmp - "$D/dns1/pins.json"
nice -n 19 python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
~~~

[tools.py](tools.py) 从已核对的 Jolla 5.3.0.26 索引确认 wg 的工具包、字节长度和文件摘要。首次缺包才用 --fetch。另两份发行版源码和头文件均取自同版本 [aarch64 软件源](https://releases.jolla.com/releases/5.3.0.26/jolla/aarch64/oss/aarch64/)，由 [plugin.py](plugin.py) 对照索引后读出指定成员。目录中不含手机用户的 VPN 配置或密钥。

## 手机运行边界

- [readiness.sh](readiness.sh)、[kernel.sh](kernel.sh) 与 [resolved.sh](resolved.sh)只核对程序、接口、编译选项和组件版本。手机端使用绑定身份的 phone.py。只在相同板型、内核版本和已确认启动的空闲窗口进行试验。
- [plugin.py](plugin.py)只构建独立 VPN 插件。原版与修正版都保留访问策略。[package.py](package.py)只在单独内存根中打包，不会启动服务。两个打包输出经过内容与版本一致性检查。手机版构建采用单核 CPU 0、nice 19、一项作业和 1 MiB/s 的传输上限，无主机编译或 VM。
- [prepare.py](prepare.py) 的 inspectN 生成临时配置发现试验。stackN 只走原版 IPv4。fixedN 配合 pack1 或 pack2 才会生成对应私有安装、双栈连接与卸载。N 必须是新的数字编号。由绑定的 upload-probe.py 将该目录的 payload.tar 和 test.sh 作为一次事务传递，外部超时 112 秒。未提供向生产网络安装或激活的操作。原版双栈退出记录仅供离线检查。
- [test.sh](test.sh)首先核对实际手机和完整模块清单。[transaction.sh](transaction.sh)在单独的 tmpfs 内导入现有 RPM 数据库，执行安装、核验和卸载。[isolate.sh](isolate.sh)限制系统总线、网络、根目录和设备节点。两个虚拟端点由 [network.inc](network.inc) 和 [peer.inc](peer.inc) 互连，管理程序由正式发行版提供。所有临时身份与 DNS 服务仅存在于试验根中，不使用外部网络。检查的网络隔离不改变内核模块属于整机的事实。脚本仅在模块最初未加载、试验结束且无持有者时撤销。实际执行失败要先核对失败退出、清单和临时目录，再判断是否可以继续。
- [DNS 补丁](0002-connman-remove-empty-dns-in-iterator.patch)影响完整主程序。[dns.py](dns.py)验证源文件、应用和反向复原，使用源文件中的真实回调配合手机 GLib 测试集合与资源清理。此项结果不能代替完整主程序的联测。
- 安装发行版之前仍需独立的网络恢复通道、同版本完整程序及机上回退验证。试验中已经移除了候选和临时模块，不要在设备上重复执行旧会话的清理事务。

[完整 ConnMan 分流、重连及临时 RPM 回退](daemon/README.md)已完成隔离验证，现用网络未切换。
