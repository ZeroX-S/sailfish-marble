# Marble hadk2 早期引导与救援

[复验记录](../../../../../../../work/marble-mainline/rescue-20261219/RESULT.md) · [故障矩阵](../../../../../../../work/marble-mainline/rescue-20261219/verified.json) · [最新整机验收](../../../../../../../work/marble-mainline/integration-20261219/MATRIX.md)

[pack.py](pack.py)只操作固定哈希的本地候选文件。前置输入是已重建的 hadk2 FIT、Android v4 启动文件、手机当前公开认证记录及原载入器的已验证摘要。实机原始身份不复制到仓库。新包保持原有模块、设备树、恢复认证方式和 UFS 读取范围。**不能把它作为单独的日用启动文件。** 生产根仍用原版模块、原版服务及原有 ABI，本次候选必须配合相应的根目录。没有切换、写入或重启手机的逻辑。

## 当前版与原始对照

[两张独立磁盘的完整升级和恢复](../../../../../../../work/marble-mainline/usb-archive-20261220/RESULT.md)使用 pack.py --protect-volumes 生成的第 4 版。默认的第 2 版仅为复核旧记录保留。第 3 版提前启用网卡的试验未消除主机无载波，未用于最终试验。第 4 版对 sda33 上直接映射的每个活动卷执行只读检查。生产手机没有切换到此版本。

[测试主机跟踪与修正](build-host-trace.sh)只编译运行在虚拟主机端的 usbnet 模块。使用现有 Linux 构建机内核工作目录，参数为新目录名以及 events、delay、delay-fix、fix 或 clean-fix。后者不包含延迟及跟踪。移除 GNU build ID 后应与第二次构建字节一致，既有模块的 SHA-256 由 test-usb.py 复验。来宾端保留标准 USB gadget 驱动。

[回退演练](roundtrip.py)在新临时目录创建 6 GiB 测试盘。只对这个新创建的常规文件启用持久化写入。使用两份已固定散列的测试系统，分别验证安装、切换间隙恢复、升级、错误模块索引恢复和恢复后启动。进入救援的专用测试环境有额外归档，设备启动文件没有恢复专用的破坏性写命令。正常启动使用 QEMU snapshot 隔离写入。脚本不会载入真机身份材料或连接实体控制器。

## 复验

在仓库根执行。第一组仅复核本地文件和现有日志，第二组会使用本机 HVF 和新的临时测试盘重新启动多次虚拟机。需要 Python 3.11 或更高版本、qemu-system-aarch64、原始已核对的工作目录、至少 12 GiB 空闲空间、e2fsprogs 1.47.4 的 debugfs 和 e2fsck及 ARM64 环境。虚拟机没有外部网卡、USB 直通或主机块设备。第二组只使用合成的临时 SCSI 和已签入验收记录的只读系统样本。请保留完整的区分大小写的 Linux 模块归档。

~~~sh
R=platforms/xiaomi/marble-sailfish/mainline/release-readiness
W=work/marble-mainline
C=$W/rescue-20261219
python3 -B "$R/kernel/rescue/verify.py" "$C" | cmp - "$C/verified.json"
# The archived summaries lack the serial logs. Use fresh output trees for these commands.
D=$W/usb-lab-20261219-rollback
D2=$W/usb-lab-20261219-repeat4
python3 -B "$R/kernel/rescue/verify-recovery.py" "$D" test2 | cmp - "$D/verified.json"
python3 -B "$R/kernel/rescue/verify-recovery.py" "$D" --repeat "$D2" | cmp - "$D/repeated.json"
~~~

~~~sh
bash "$R/kernel/rescue/reproduce.sh" "$W/usb-lab-$(date +%Y%m%d-%H%M%S)"
~~~

[构建虚拟控制器](build-loopback.sh)使用独立 ARM64 构建机的现有 Linux 7.2.8、hadk2 输出和符号表。只编译测试模块，不写入原镜像。测试模块和 3 个主机端驱动存放在工作目录 modules 下，生成时已验证版本。[虚拟主机客户端](build-client.sh)使用固定源码的静态 dbclient。测试客户端按本次启动临时生成的公钥核对本机测试服务，密钥只存在于客体内存。测试用身份及控制器名称替换仅在 [test-usb.py](test-usb.py) 构造的额外归档中。对设备出包文件的 160 个 CPIO 条目做一一比对，禁止混入测试文件。

## 判定依据

- 依据 [Linux configfs 文档](https://docs.kernel.org/usb/gadget_configfs.html)确认组合设备枚举。实际通过 USB 的网络配对、DHCP 和 IP 报文还须在独立网络空间中成功。测试的设备端和模拟主机端不共享网卡或路由表。不会把内核打印的 configured 字段单独判作重连成功。
- [devpts](https://docs.kernel.org/filesystems/devpts.html) 使内核支持的虚拟终端可分配。保留 SSH 非交互命令路径与交互终端两个独立检查。需要实际终端读回成功标记。测试不使用物理手机的私有认证材料。
- 依照 [ext4 挂载说明](https://docs.kernel.org/filesystems/ext4/admin.html)，初检使用只读加 noload，避免读取候选根时回放日志。成功进入读写挂载后再次检查，以防日志回放导致关键文件发生变化。错误设备不激活 LVM。已经识别的设备在故障分支才设置只读。只读设置失败会留下错误记录，不能判作已保护。
- 只有进入 systemd 测试目标才算正向交接成功。故障场景中的 USB 认证测试不证明能还原真实手机。当前仍无物理启动、UFS 引导器执行、真实 USB 断连恢复、UI 和关机的验收结论。
