# Marble 监测模块与板级温度输入

[实际结果及剩余风险](../../../../../../../../work/marble-mainline/monitor-lifecycle-20261219/RESULT.md) · [上一轮真实 PSI 监听](../../../../../../../../work/marble-mainline/integration-20261219/monitor/RESULT.md)

## 只读复验

在仓库根运行。需要 Python 3.11 以上、fdtoverlay、fdtget 及本机留存的原始档案。只读本机证据，临时生成一个小型设备树，不接触手机或虚拟机。

~~~sh
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/monitor/lifecycle
D=work/marble-mainline/monitor-lifecycle-20261219
python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
python3 -B "$S/adc.py" "$D" | cmp - "$D/adc.json"
python3 -B "$S/verify-pair.py" "$D" | cmp - "$D/board-verified.json"
~~~

[verify.py](verify.py)核对两份输入归档、私有进程和通知顺序，验证缺失和重复测点不会得到错误温度。17 个错误样本用于检查判据。[adc.py](adc.py)交叉检查工厂 DTBO、Lineage 树、目标 PMIC、模块记录、全部旧属性和新增通道。--write 只用于首次创建两个新文件。[pair.py](pair.py)的 trial1 或 trial2 仅生成全新目录的本地私有实验文件，保留原始引导器和救援路径。校验完成前结果只保存在 .partial 前缀的目录中。[独立复核](verify-pair.py)重新核对每个产物的内容和身份。

## 设备边界

[prepare.py](prepare.py)从既有核验档案中只提取已校验的权限收缩程序，封装 [enter.sh](enter.sh)和 [query](query)。它接受证据目录和新的 probe 加数字编号。生成的 tar 和 sh 供已绑定启动编号的项目 upload-probe.py 使用。[外层检查](phone.sh)确认生产进程、原有温度接口、包文件和临时目录状态。测试不施加真实压力。采集的 PSI 数值只用于私有进程，温度节点仅只读挂载。

[thermal-map.sh](thermal-map.sh) 和 [adc-source.sh](adc-source.sh)记录现有设备和厂商引用。[board-state.sh](board-state.sh)只支持后续获准引导候选后的核查。传入上次真实启动编号 PREVIOUS_BOOT，使用新绑定的设备会话。默认只核对输入路径。显式 READ_SAMPLES=1 时才按通道进行两次有时限的读取。它不会手动加载驱动、改热控或启动设备。两次数字读取只能说明通道响应，不能替代传感器位置和校准验证。
