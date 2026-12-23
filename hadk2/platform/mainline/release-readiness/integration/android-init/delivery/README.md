# Marble 启动规则的可回退交付

[第 9 版启动规则](../../../../../../../../work/marble-mainline/init-runtime-20261219/RESULT.md)在独立 LXC 中实际挂载 41 份覆盖文件。4 次按需分派、8 次独立 Health 查询及 49 包回退通过。未切换真实服务。生产 Android 仍在等待，启动验收未通过。

[手机记录](../../../../../../../../work/marble-mainline/init-delivery-20261219/RESULT.md) · [第 3 版输入与原厂健康服务试验](../handoff/README.md) · [启动验收](../README.md)

## 只复核已存证据

在仓库根目录运行，保留此工作区的本机记录与原先的 RPM 输入。以下命令不会连接手机、恢复构建机或启动 LXC。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/android-init/delivery
D=work/marble-mainline/init-delivery-20261219
nice -n 19 python3 -B "$S/recipe.py" --check "$D"
nice -n 19 python3 -B "$S/receipts.py" "$D" | cmp - "$D/verified.json"
nice -n 19 python3 -B "$S/audit.py" "$D" | cmp - "$D/verified-joint.json"
nice -n 19 python3 -B "$S/verify-progress.py" "$D" | cmp - "$D/verified-progress.json"
~~~

## 如何复现

1. [归属核对](inventory.sh)和[主机视图](sources.sh)仅采集文件身份、目录结构和系统状态。工具依赖已确认过的这次启动。新系统需要重新核对输入、原厂接口及服务归属。
2. [打包准备](recipe.py)重新推导前一轮规则，再逐行引用本机供体已有文本。只有本项目的增补行作为字面值收入。版本文件、头部和构建输入均需一致。[RPM 规格](init-policy.spec)只在 /usr/share/marble-init-policy 下提供只读规则与显式工具。没有服务、自动触发器、系统配置覆盖或执行位。
3. [打包命令](pack.sh)使用先前核过的五个打包工具 RPM。两次调用 recipe.py --package 均使用新编号、已绑定的手机和隔离的单核 ARM64 工具环境。没有编译内核、启动虚拟机或改动现用 RPM 数据库。
4. [短事务](trial.py)以本地旧归档中两份 hadk2 RPM 的五个文件、手机上已知的 BusyBox、[新包](../../../../../../../../work/marble-mainline/init-delivery-20261219/build1/policy.rpm)和本轮校验逻辑作为输入。[运行边界](standalone.sh)要求设备和启动号一致、息屏、低温和独立临时区。生成的 trial.tar 仅作本地验证，含私有板级脚本，不用于发布。
5. [文件试验](exercise.sh)在独立临时根中按启动器原有顺序重组配置，保留图形和传感器准备、编解码器包含项、原有 sysctl 映射及 Binder 设备号。只读取设备元数据。不会执行原厂脚本、写入 sysctl 或向容器添加设备。单独的 [Binder 校验](binder.awk)允许三个编号随映射改变，并检查归属、顺序和成对规则。其他准备结果须逐字节匹配。
6. [配置生成器](stage.sh)仅在离线副本中运行。它拒绝生产环境标记，核对宿主文件、权限、有效传感器覆盖与启动配置，再按[行号规则](edits.awk)生成 41 份文件。最后一步校验成功才公布新的目录。撤销仅处理完整且未改变的副本。原始 android.conf 始终保留。临时配置追加了 [LXC 文件挂载项](https://linuxcontainers.org/lxc/manpages/man5/lxc.container.conf.5.html)，实际系统没有启用。
7. [联合试验](joint.py)以第 6 版已存事务为基础，在新编号目录生成清单及脚本。--prepare 仅准备输入。--run 使用同一绑定的手机，在两个临时根里用 RPM 核对依赖和文件回退，再用安装后的实际包文件重复启动规则试验。速率上限每秒 1 MiB。所有远端操作都必须沿用既有身份核对、编号和清理逻辑。
8. [收尾采集](final.sh)对照原系统、音频候选 11 与容器进程。[包与独立试验](receipts.py)以及[联合复核](audit.py)分别产生结果。已存传输摘要与手机端逐文件对照互补。离线轻量复核不会重新散列大归档。

[进程名对照](inspect-progress.sh)辨别 Android ps 与内核 comm 的差异。[两轮核对](verify-progress.py)重放启动时刻、父子进程、已准备目录、设备挂载与日志汇总。新格式使用 [progress.py](../progress.py) 判定。结合先前六份同启动的宿主记录，只用于说明当前仍有问题。

## 使用限制

该包仅用于 hadk2 的隔离验收。原系统不满足依赖。未接入实际启动器，不能用包安装成功代替通电启动，也不能把 RPM 文件回退当成系统卷或 A/B 分区恢复。额外的产品目录、设备号、图形层、服务声明或供体变化均须重新核对。尚未覆盖 APEX、全部动态属性与外部控制动作。
