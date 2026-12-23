# 复核 Marble 环境光事件

[实机证据](../../../../../../../work/marble-mainline/als-binder-20261219/RESULT.md)区分原系统收到的 Binder 事件、客户端是否实际收到数据帧、以及用隔离环境处理该样本的输出。

## 仅核对本地记录

在仓库根目录执行，使用已存的源码、RPM、脚本和日志。无需连接设备或编译。

~~~sh
set -eo pipefail
R=platforms/xiaomi/marble-sailfish/mainline/release-readiness
D=work/marble-mainline/sensor-events-20261219
nice -n 19 python3 -B "$R/als/events/verify-binder-path.py" "$D" | cmp - "$D/verified-binder.json"
~~~

## 实机步骤和边界

1. 用[只读设备核对](inspect.sh)和[跟踪接口检查](tracing-state.sh)确认启动编号、进程、已加载插件、原有跟踪注册及屏幕。只有匹配记录中的设备和构建才可使用这些脚本。新启动或包变更后需要重新核对。
2. [单任务入口](build-client.py)用已经验证的 C 工具集编译[普通用户光感客户端](als-session.c)。它只申请自己的 alssensor 会话，检查服务端套接字，读取受限帧数和 D-Bus 快照，并在退出前撤销自身的待机请求、停止和释放会话。不得与其他构建或试验并行。
3. [生成器](compose.py)核对 ARM64 ELF 符号、指令序列和文件摘要。[临时跟踪](observe.sh)只向空的注册表追加本组诊断事件。它在独立实例内订阅并限定 SensorFW 线程，记录句柄 51 或 52 的启停、光感时间和数值、缓存分支与查询次数。退出时逐个删除自身事件，复核原始跟踪状态。此操作会临时修改 tracefs，不能当成只读盘点。
4. [通道与 Qt 对照](passthrough.py)复用上一阶段私有的进程、挂载及总线隔离环境。只将已核对的两项数值转发一次。原系统没有被注入输入，没有启动新的 Android HAL。取证结束后不得把诊断转发器装到系统里。[作用域试验](scoped.py)采用真实 RPM 目录，并且只向本次应用进程设置 QT_PLUGIN_PATH。[联合检查](combined.py)加上用户态 MCE 测试观察器。它只读取进程内模拟的显示状态和亮度策略。
5. [最终检查](audit-end.sh)确认无残留。复核时要求传感器事件序列、用户会话、内联通道比较、时间戳、实际映射、订阅释放、背光和清理标记共同满足。每次都使用新的工作目录及日志名。早期失败记录和诊断草稿仅保留用于追溯。

当前不应据此宣告 HADK 98 通过。仍需正常进程加载后验证实际光照和面板、口袋遮挡与唤醒后的重复订阅。
