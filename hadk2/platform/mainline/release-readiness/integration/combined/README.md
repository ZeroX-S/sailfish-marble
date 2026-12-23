# 48 包联合回退

[记录](../../../../../../../work/marble-mainline/combined-20261219/RESULT.md) · [整机检查](../../../../../../../work/marble-mainline/integration-20261219/MATRIX.md)

在仓库根执行已有证据检查，或者用新编号再次运行两个本地虚拟机。

~~~sh
A=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/combined
D=work/marble-mainline/combined-20261219
python3 -B "$A/verify.py" "$D" | cmp - "$D/verified.json"
python3 -B "$A/boot.py" "$D" "boot$(date +%Y%m%d%H%M%S)"
~~~

[trial.sh](trial.sh)在 Linux ARM64 构建机原工程目录内建立独立 revision3，拒绝已存在的目标。该流程保留第二版的真实安装顺序、外部依赖、RPM 触发器、收集范围及缓存核对。输入包括正式服务脚本与已验证的私有模块、[定时器版](../../kernel/sleep/README.md)、[USB 模式包](../../mtp/README.md)。绝不连接手机。

[collect.sh](collect.sh)把两个系统清单、脚本执行结果和[临时测试盘](export.sh)带回本机。镜像有独立验收目标，仅供 QEMU，不能作为手机启动盘。保留的编译输入需要原始目录和已校验固件。该流程没有用于实体安装、设备切换和恢复的命令。
