# Marble 关机充电入口

[实机只读观察与离线结果](../../../../../../../work/marble-mainline/charge-20261219/RESULT.md) · [全局验收](../../../../../../../work/marble-mainline/integration-20261219/MATRIX.md)

从仓库根运行测试。只需 Python、bsdtar、Bash、POSIX sh 和既有私有归档。只读取本机数据并在临时目录测试，不向手机发出命令。

~~~sh
J=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration
D=work/marble-mainline/charge-20261219
python3 -B "$J/charge/derive.py" | cmp - "$D/init.preview"
python3 -B "$J/charge/verify.py" "$D" | cmp - "$D/verified.json"
~~~

- [observe.sh](observe.sh)、[usb-status.sh](usb-status.sh) 和 [usb-events.sh](usb-events.sh)是分开执行的只读采样。通过项目中已绑定手机和启动编号的包装器运行，拒绝新的设备身份。既有记录保留采样时刻，不能当作持续的 USB 状态。
- [derive.py](derive.py)只从固定摘要的救援 init 生成脚本文本。不覆盖原文件，不组装 FIT 或启动镜像。它保留已有根设备、模块和 systemd 摘要校验，在移动挂载点前选择 PID 1 参数。
- [charge-policy.sh](charge-policy.sh)识别精确的 androidboot.mode=charger 或 systemd.unit=actdead.target。默认模式不修改服务。充电分支在内存中的 /run/systemd 创建 5 个临时屏蔽，覆盖旧版普通会话完成通知、SSH 套接字、服务、实例模板与生成主机密钥的服务。它不改真实 SSH，普通系统使用的独立恢复脚本不变。异常、重复或冲突参数走已存在的救援分支。尚未确认真实机器的引导原因格式，不能作为安装包使用。
- [verify.py](verify.py)限制读取现有启动候选的前 1 MiB，校验 U-Boot 默认参数。测试只执行候选函数与已校验的发行版 get-initial-bootstate 脚本，命令行输入和输出路径位于临时目录。它不执行 switch_root、目标服务或板级驱动。另比对两种启动完成通知、启动目标、USB 电池依赖、充电界面和手机的 7 个文件。

还须验证固件与 U-Boot 的启动原因传递、实际 systemd 事务、临时屏蔽优先级、从充电切回桌面的恢复和关机闹钟。临时屏蔽在当前设计中会随本次 /run 保留。如果同次启动内需要转入普通模式，须先验证撤销流程。
