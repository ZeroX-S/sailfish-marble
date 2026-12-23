# 背光时序补丁的现用系统入口

[实机记录](../../../../../../work/marble-mainline/backlight-20261220/RESULT.md) · [原始问题与独立复验](../README.md)

在仓库根目录离线检查已有文件，不调用手机。

~~~sh
D=work/marble-mainline/backlight-20261220
S=platforms/xiaomi/marble-sailfish/mainline/light/current
set -eo pipefail
python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
~~~

[私有事务](private.py)验证前一轮脚本和输入摘要，将临时根起点更新到已装五项服务监控的 799 条包头。[生产事务](pending.py)默认只生成 test 预检脚本。已验证的脚本保留在本轮实机记录目录，使用同一启动编号和已绑定的 upload-probe.py 传递经过版本与摘要核对的单个 display.rpm。verify 模式不会改变生产系统。install 模式已经执行过，不重复安装。

撤销入口为实机记录目录的 [remove.sh](../../../../../../work/marble-mainline/backlight-20261220/remove.sh)。仅在原 MCE 和原来 15 个进程的状态符合检查，且当前 800 条指纹仍为 3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e 时可用。该脚本使用同一个 RPM 校验来源，执行卸载试算后只删除新增包，核对 799 条指纹 54d65b6a3caea6884d966c989b9713c8ba9f5d3db40b0644467c538a0f2029a3、运行进程和旧模块。随后才适合使用更早的[服务监控恢复入口](../../supervision/README.md)。如果已经启动了新版 MCE 或更换了系统基线，需要重新检查服务和恢复路径。撤销脚本不操作手机的启动分区或重新启动服务。

## 运行状态检查

[units.sh](units.sh)和[dependency.sh](dependency.sh)仅检查本轮启动的模块身份、服务、覆盖路径和文件系统。原系统的 PID 记录只适用于此启动。[activation.sh](activation.sh)读取当前 MCE 的进程和映射，检查主程序、两个运行中模块、内存等级和 PSI 监听器。必须先用实际手机身份对应的已绑定访问入口。仅安装新 RPM 时预期返回 3。若出现 0，也还要有真实亮灭屏和光感变化的功能证据。不会重新启动服务、改变设备锁、申请唤醒或操作音频。

[wake.py](wake.py)默认只在内存中回放旧失败样本并验证判据。从已校验的新程序读取亮度写函数位置，不能直接照用旧版位置。新的测量要求加载状态检查通过、同一已批准启动中的真实新进程、锁屏和空闲、无通话、触发前显示为关闭，且只能使用一个有界的亮灭周期。没有得到对应同意时不执行亮屏动作。核对真实亮屏必须同时匹配供电、面板启用、每次亮度写入及返回、背光节点、关屏和跟踪清理。模拟数据不能用作实体结果。
