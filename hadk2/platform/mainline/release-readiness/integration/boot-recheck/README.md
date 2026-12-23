# 新启动核对

[独立实测](../../../../../../../work/marble-mainline/boot-recheck-20261220/RESULT.md) · [整合清单](../../../../../../../work/marble-mainline/integration-20261219/MATRIX.md) · [键盘测试](../../../pinyin-compat/keyboards/README.md)

本组记录属于普通 Linux 7.2.8 启动，独立于历史整合启动、虚拟机与 hadk2 候选。以下命令在仓库根目录执行，默认仅检查现有文件。

~~~sh
set -eo pipefail
J=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration
W=work/marble-mainline
D=$W/boot-recheck-20261220
nice -n 19 python3 -B "$J/test-boot.py" "$W/integration-20261219"
nice -n 19 python3 -B "$J/boot-recheck/evidence.py" "$D" | cmp - "$D/verified.json"
nice -n 19 python3 -B "$J/check-matrix.py" "$W/integration-20261219"
~~~

[联合启动检查](../check-boot.py)接受七份实机日志。用本轮目录和旧启动编号作为 --previous 参数时，应返回 1 并列出三个未通过项。返回 2 表示输入不匹配，返回 0 才表示该检查通过。旧格式有三项无路径的模块记录。新版采集将 MCE 压力与背光模块、桌面 Qt 与 libhybris 模块分别列出，按完整路径和进程核对。

[采集入口](observe.py)只适用于事先用已绑定 SSH 核验过的手机和新证据目录，不会发起重启。新目录须有经审核的本地 phone.py 和对应的私有 phone-binding.json。先运行 [身份检查](first.sh)，再按入口顺序采集现用系统、启动摘要、音频身份、相机库、模块、图形日志、服务监控、MCE 和 Android。其余读数用 [IMS](../../../idle/current.sh)、[温度趋势](trend.sh)、[库映射](mappings.sh)、[启动接管](scanout.sh)与[用户单元](session.sh)获取。收尾记录由 [键盘清单](../../../pinyin-compat/keyboards/facts.sh)和[音频身份](../../../parity/probe-preserved-audio11.sh)产生。没有读取用户键入内容、邮件或录制音频。

[索引更新](observed.py)保留旧整合的 boot 字段，当前设备由 current_boot 与 current_baseline.current_boot_id 标记。先执行 dec20.py --register，再执行本目录 observed.py --register，随后依次运行 matrix.py、parity/render-plan.py 和 check-matrix.py。原有的 Wave 12B 和 Wave 12C 记录保留于整合报告上方。
