# ConnMan 分流验证

[实机结果](../../../../../../../work/marble-mainline/connmand-20261220/RESULT.md)使用相同发布版[源码](https://github.com/sailfishos/connman/tree/c5da8352793aba73a6d8d25ee490e520ad98547c)。从仓库根目录执行只读重放，无网络、无构建、无手机操作。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/wifi-control/tunnel/daemon
D=work/marble-mainline/connmand-20261220
nice -n 19 python3 -B "$S/material.py" "$D" | cmp - "$D/inputs.json"
nice -n 19 python3 -B "$S/evidence.py" "$D" | cmp - "$D/verified.json"
~~~

[编译](native.py)、[链接对照](link.py)以及[网关变更](gateway.py)仅用于已绑定的同一手机和新目录。前三组对照使用 [VPN 字段修正](../0001-connman-reset-vpn-route.patch)、[DNS 清理](../0002-connman-remove-empty-dns-in-iterator.patch)及 [IPv6 链路](0003-connman-ipv6-link-prefix.patch)。最后加入[分流修正](0004-connman-split-default.patch)。[试验](split.py)与[独立包试装](transaction.py)只生成供既有传输脚本使用的私有载荷，使用新网络、挂载、进程命名空间。只接受已知的原始进程、模块与软件包。禁止用独立包手动替换正常运行的网络管理器。
