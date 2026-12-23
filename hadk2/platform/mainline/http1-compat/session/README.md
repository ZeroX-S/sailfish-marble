# HTTP/1 应用会话复验

[实机结果](../../../../../../work/marble-mainline/http-session-20261220/RESULT.md) · [完整 ConnMan 对照](../../wifi-control/tunnel/daemon/README.md)

从仓库根目录执行以下重放。只读取已有证据，重新核对载荷、RPM 输入、应用 PID、服务端请求、两侧摘要、负 DNS 结果和清理。无需启动虚拟机、连接手机或编译。

~~~sh
set -eo pipefail
D=work/marble-mainline/http-session-20261220
S=platforms/xiaomi/marble-sailfish/mainline/http1-compat/session
nice -n 19 python3 -B "$S/evidence.py" "$D" | cmp - "$D/verified.json"
~~~

[客户端和服务端](session.c)仅在另建的测试网络中配合，[试验生成器](trial.py)使用与实机对照相同的分流管理器及详细的[会话步骤](http.inc)。测试使用独立总线、临时用户目录和匿名数据。未验证桌面切换。
