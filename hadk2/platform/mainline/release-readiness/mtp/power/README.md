# Marble UCSI 供电判断

[观察、安装试验和局限](../../../../../../../work/marble-mainline/usb-supply-20261219/RESULT.md) · [旧版模式去重](../README.md)

## 本地复核

在仓库根执行。仅需要 Python 3.11 或更高版本、bsdtar 和留存的工程目录。不会连接设备或启动虚拟机。

~~~sh
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/mtp/power
D=work/marble-mainline/usb-supply-20261219
python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
python3 -B "$S/paired.py" | sh -n
python3 -B "$S/combine.py" "$D" | cmp - "$D/rpm2.sh"
~~~

[verify.py](verify.py)对照 UCSI 与高通充电器节点、生产程序摘要、两次原生构建、原版对照、两次 RPM 安装及隔离运行响应。检查延时处理分支的时间、早期和最终模式、控制状态、回退记录以及试验前后的生产进程。另用 15 种错误样本验证拒绝条件。轻量检查不重新哈希 143 MiB 的整组输入包，传输端和接收端在试验时均已核对其 SHA-256。

## 构建和设备验证

1. [观察](observe.sh)和[资源检查](build-state.sh)使用已绑定启动编号的项目 phone.py。旧引导编号不适用于新会话。
2. [工具清单](tool-inputs.py)使用已有的四仓库验签记录和固定索引，默认仅核对本地包。首次获取缺失文件才需 --fetch。没有安装编译工具。[手机构建入口](phone-build.py)对固定上游提交同时应用 [原有模式补丁](../modes.patch)和 [Type-C 修正](type-c.patch)，把普通文件传给已绑定设备。使用 --build-tmpfs、证据目录、新的 trial 加数字编号和本次私有连接配置。它只输出构建结果和日志到新的本地目录。
3. [外层](invoke.sh)限制温度、可用内存、电量、时间、CPU 亲和性及优先级。[隔离环境](inside.sh)中的工具由 rpm2cpio 解包，编译与打包在丢弃进程能力后进行。只绑定必要的程序、库和四个字符设备。系统目录用只读绑定或私有内存上层。[编译](compile.sh)和 [RPM 配方](usb-modes.spec)不执行生产安装。工具链、结果文件和测试运行目录都在结束后清理。
4. [原版对照](phone.sh)复现现有进程对已观察电源字段的判定。[生成器](paired.py)加入新旧程序、角色和[协商后复查](settle.sh)用例。[组合脚本](combine.py)使用已固定的第 1 和第 2 版 RPM 生成 paired-rpms.tar 以及传给项目 upload-probe.py 的脚本。其[安装](install.inc)及[回退](remove.inc)都只操作 /run 的临时数据库和目录。临时进程没有生产 D-Bus、真实控制器、真实用户文件或网络访问，未使用 -f 强制连接。
5. [第 4 版输入](integration.py)把既有第 2 版临时根输入中的 DSME 更新到 hadk2.4，加入第 2 版 USB 包并与第 3 版整合包清单核对。它只接受新输出目录。[生成的事务](build-trial.py)由 [受限传输器](run-fixture.py)用 --temporary-rpm 显式执行，参数为证据目录、已绑定手机的配置和新日志文件名。只导出原系统数据库，在内存根执行新装、升级及回退。最终用 [after.sh](after.sh)、[tail.sh](tail.sh)及项目的候选 11 校验脚本复查手机状态。

以上实现未启动真实的 USB 服务替换。正式上线前需复查数据角色切换、Type-C 事件投递、锁屏拒绝、充电策略和连接恢复。不能把隔离测试中的模拟控制节点当作真实线缆传输。
