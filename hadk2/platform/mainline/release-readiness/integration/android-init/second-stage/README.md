# marble 第二阶段启动、Health 和第 10 版试验配置

[合并归档与启动文件局部撤销](root/README.md)需要 Python 3.14、libarchive 和 e2fsprogs。快速离线重放入口为 bash replay.sh。原始 799 条手机记录之后新增了背光包，现用系统与候选归档分别计数。

[真机结果与已知缺口](../../../../../../../../work/marble-mainline/halium-loops-20261219/RESULT.md) · [第 9 版准备代码](../harness/README.md) · [启动检查](../README.md) · [整体验收](../../../../../../../../work/marble-mainline/integration-20261219/MATRIX.md)

目录名中的 20261219 是启动试验开始日。续测和第 10 版构建完成于 2026-12-20。所有命令从仓库根解析。文件依赖同一私有证据树，不分发供体文件。运行系统的配套脚本和旧证据原样保留。

## 本地复核

下列步骤不连接手机，不运行加载器，不访问分区。依赖 Python 3.11 或更新版本、bsdtar、sh、相同版本的 RPM 及原始实验记录。最后一条会在临时目录重压缩一次早期内存盘。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/android-init/second-stage
D=work/marble-mainline/halium-loops-20261219
nice -n 19 python3 -B "$S/proof.py" "$D" | cmp - "$D/proof.json"
nice -n 19 python3 -B "$S/images.py" "$D" | cmp - "$D/images.json"
nice -n 19 python3 -B "$S/policy10.py" "$D" | cmp - "$D/inputs10.json"
nice -n 19 python3 -B "$S/verify10.py" "$D" | cmp - "$D/runtime10.json"
nice -n 19 python3 -B "$S/verify-rpm.py" "$D" | cmp - "$D/transaction.json"
nice -n 19 python3 -B "$S/gate10.py" --emit "$D" | cmp - "$D/trial-witness10.sh"
nice -n 19 python3 -B "$S/gate10.py" --check "$D" | cmp - "$D/gate10.json"
nice -n 19 python3 -B "$S/volatile.py" --reverse "$D" | cmp - "$D/reverse10.json"
~~~

## 验证顺序与限制

1. [输入](input.sha256)、[实机状态](identity.sh)、[引导选择](sku.sh)与[电量路径](find-capacity.sh)绑定了测试对象。定位程序不转储库，按 ELF 文件头读取节表并检查输入路径是否唯一。额外的[字节回读](literal-check.sh)只生成原字节流与候选字节流的摘要。
2. [启动器](runner.py)重用已核对的第 9 版准备与撤销过程。[运行环境](runtime.sh)限制 Android 可执行文件与命令、供电输入和服务声明。[进入脚本](enter.sh)先切换根并卸载旧树，后映射独立 UID、去除重启、设备创建、模块、时钟和唤醒等能力，再保留命名空间内挂载权限供 init 设置 APEX。只读 proc 中有三项内核参数覆盖到内存普通文件，所有写入只留在临时根。没有真实 kmsg 设备。[前置检查](preflight.sh)实测切换命名空间后的根及文件摘要。任意前提变化必须重新识别设备。
3. [独立日志接收器](diagnostic.c)只读 Android init 分配的日志套接字，不能启动服务或发起 Binder 操作。使用[单核构建](build.py)。[观察程序](observe.sh)先拦在数据阶段的同步执行之前，核实子目录尚不存在，再放行。[Health 检查](measure.sh)用原版 lshal 查询两个具体接口。[外层读回](links.inc)核对实际文件描述符和映射，[清理](reap.inc)只针对该次启动根、会话、可执行文件及用户映射都匹配的私有 PID 1。测试不含生产启动命令。
4. [第 10 版](policy10.py)由已存第 9 版的已核对输入生成。[准备片段](capacity.inc)先校验启动参数、VINTF、供体和权限，只在临时目录创建输入路径已调整的副本。未选定时仍执行原启动器。选定且准备失败时不会混用另一套规则。[同机试验](compat.py)核对新映射、相同供体、反例、回退与进程回收。
5. [RPM 事务](transaction.py)以 799 条现用记录副本为起点，仅在独立目录执行，验证两版转换及回到 753 条参考记录。第一组试验禁用脚本与触发器。[安装包输入](set10.py)及[全新安装](full10.py)使用另一套逻辑，从空数据库执行全部 RPM、安装脚本和触发器。新生成的控制文件只在临时的覆盖层中使用。两个场景的安装记录不能互换。
6. [离线引导文件](volatile.py)复用已验证的只读卷保护和早期恢复路径，原始内核、设备树和第 9 版输入文件保持不变。使用临时目录逐字节还原旧 USB 文件。没有对应的写盘、刷写或重启入口。
7. [试验首次启动后的采集](gate10.py)区分原生产系统、工程候选与验收通过。生成的试验读取器只观察已运行的服务，拒绝系统、文件、映射和进程不符。若后续有单独授权的工程启动，可在绑定到新启动编号后按顺序采集 early、before、renderer、progress、after 五份日志。前后使用生成的 trial-witness10.sh，其余取自上级 Android 进度、试验 renderer 与早期日志工具。核对命令为 gate10.py --evaluate D 日志目录 上次启动编号。即使通过，确认程序也不会标记分区、宣布物理恢复或批准发行。

实机试验受现有会话、准确文件版本和已验证设备绑定限制。必须让原有桌面、网络及调试连接保持可用。不得将这些临时试验入口当作系统安装程序。辅助实验仍需串行，保持单核低负载。启动与安装脚本的具体输入、退出码及失败记录同正式日志一起保存在试验目录。

## 完整根、首次任务与最终工程文件

仍从仓库根使用上文 S 和 D。重放程序读取私有软件包、命令清单及日志。最后一步以临时文件逆向恢复此前的存储版文件，完成后回收临时目录。

~~~sh
nice -n 19 python3 -B "$S/verify-full.py" "$D" case2 | cmp - "$D/clean10.json"
nice -n 19 python3 -B "$S/first10.py" --check "$D" | cmp - "$D/first10.json"
nice -n 19 python3 -B "$S/verify-full.py" "$D" --first case3 | cmp - "$D/jobs10.json"
nice -n 19 python3 -B "$S/verify-full.py" "$D" --switch case4 | cmp - "$D/switch10.json"
nice -n 19 python3 -B "$S/first-gate.py" "$D" --check | cmp - "$D/first-gate.json"
nice -n 19 python3 -B "$S/report.py" "$D" | cmp - "$D/summary.json"
nice -n 19 python3 -B "$S/first-image.py" "$D" --verify | cmp - "$D/first-image.json"
~~~

[完整私有安装](../../../../../../../../work/marble-mainline/halium-loops-20261219/distribution.md)使用了三种搭配。case2 只验证完整根、存储适配及容器文件挂载。case3 另加两种首次启动任务流程的对照，case4 再验证两个方向的 RPM 切换。首次任务只运行于新建的空白内存层，不能对真实用户或已有根直接执行。设备日志与测试前后运行记录分别保留。脚本中的预期摘要为实机观测值，硬件、版本、系统状态或 RPM 内容发生变化时需要重新验证。

带首次启动任务的文件配套使用 first10/trial-witness.sh 和 first10/job-reader.sh。两者只能在已经授权并实际完成工程启动之后采集。读取顺序为 early、jobs、before、renderer、progress、after。各自文件名加上 .log。早期和图形检查使用[已有路径](../../trial/README.md)，progress 取自 [boot-health.sh](../boot-health.sh)。[联合检查器](first-gate.py)的参数为 D、--evaluate、日志目录和前次启动编号。它检查前后各 105 个文件和 42 个挂载、同一套运行库及设备进程、新启动编号、只读保护、早期连续记录、9 条完成事件和系统状态。两款第一会话检查器的输出格式不同，不能交叉套用。实际命令不启动 Health、定位、实时闹钟或音频。

## Android 软件目录

[供体记录和风险](../../../../../../../../work/marble-mainline/halium-loops-20261219/DONOR.md) · [非递归只读检查](donor-integrity.sh) · [元数据副本](replica.c) · [已关闭构建实例的只读来源核对](reference.py) · [私有 PAX 输入](donor-package.py)

归档读取使用 Python 3.14 和本机 libarchive。检查的短路径只比对已经保存的读回记录。下一条长路径逐条读取三个大文件，不展开到宿主系统。它会解码约 3.1 GB 原始内容，请分开顺序运行。

~~~sh
nice -n 19 python3 -B "$S/donor-verify.py" "$D" | cmp - "$D/donor.json"
nice -n 19 python3 -B "$S/donor-readback.py" "$D" | cmp - "$D/donor/readback.json"
~~~

[第 10 版更新索引](index10.py)从已校验的结果读取每条新增证据和缺口。验收表区分内核与 18 个硬件领域，保留振动器、触觉反馈和未知能力。HADK 25 项和项目的 18 类 80 项分别判定，未观察到的硬件行为不能按临时根结果计为通过。

## 本地安装输入与包级回退

[索引生成器](distribution.py)逐个核对 795 份软件包的包头，把第 10 版与真机空根的实装清单、关键启动文件、驱动和 187 份非空安装脚本逐项比对。输入索引中的 RPM 路径相对于工作区的 work/marble-mainline。试验前后记录与原始 RPM 和供体内容须保留在私有目录。指纹、硬件密钥和真实设备账号均不属于安装输入。

[ext4 恢复检查](ext4-restore.py)在 24 GiB 以上可用空间时才启动本地复验。它用 mke2fs、debugfs 和只读 e2fsck 逐个验证独立软件树，只创建未挂载的临时普通文件。需要兼容的 e2fsprogs 和 Python 3.14。写入前逐次比较新建文件的路径、设备号、inode、大小和权限。它不能操作手机或原始虚拟磁盘。每份试验文件在结束时回收。

[统一离线复核](replay.sh)默认读取存量证据及小型本地试验。使用 --full 还会重新解码归档、还原两代早期引导文件、在临时文件内重建三套 ext4 目录，并重算软件包及配套文件摘要。两种模式都不启动虚拟机、不访问手机、不触发任何系统启动。新的参考归档需要已关闭的原构建实例和已核验输入，日常回读不依赖虚拟机。

~~~sh
bash "$S/replay.sh"
~~~

**版本边界**。完整首次启动输入采用 first10、ram1 和 release10。这里的发行清单只供工程验证，含既定的 hadk2 组合和 49 个硬件组件。它没有取代现有手机环境中的新传感器、IMS 或监控更新。配套 [交付记录](../../../../../../../../work/marble-mainline/halium-loops-20261219/NEXT.md)明确列出了仍未完成的实机条件。
