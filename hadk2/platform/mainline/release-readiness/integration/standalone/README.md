# Sailfish 5.3.0.26 空根与启动配置

[试验根的启动确认保护](../../../../../../../work/marble-mainline/confirmation-20261219/RESULT.md)加入真实的服务文件和启动链接。两轮手机副本均验证新装、升级文件替换和恢复旧文件。现用 A 槽早已标记成功，实际新槽确认和掉电回退仍未验。

[安装和真机对照](../../../../../../../work/marble-mainline/standalone-20261219/RESULT.md) · [四仓库包来源](../signatures/README.md) · [第三版整合根](../combined/README.md)

## 轻量检查

在仓库根运行以下命令。需要 Python 3.11 或更高版本、bsdtar、Bash 和本机私有证据。只会在临时目录生成测试文件，不需要虚拟机、设备连接或网络。

~~~sh
R=platforms/xiaomi/marble-sailfish/mainline/release-readiness
bash "$R/integration/replay-layout.sh"
~~~

- [receipts.py](receipts.py)核对各阶段真实 RPM 数据库、两次安装脚本的输出、公钥记录、设备配置替代、文件差异和安卓镜像提取记录。只读取证据，不重新解包镜像。
- [rpmfiles.py](rpmfiles.py)检查本机原包的主头、摘要和身份，读取 44,637 条 RPM 文件记录。这里只使用已核对的私有输入清单。头部摘要用于识别包，不能代替软件来源验签。
- [layout.py](layout.py)核对[服务清单](units.sh)、[实机挂载](live-layout.sh)与[生效路径](boot-sources.sh)，按固定白名单生成测试配置。/etc 和 /usr/lib 下的请求链接分别计数，不能等同于服务实例数。新配置采用手机的 LVM 名称和 home 配额，保留桌面目标。模板不含主机密钥、账户或无线配置。关机充电目标也不能默认开放 SSH。
- [stage.py](stage.py)只接受固定摘要的配置和独立的临时目录。执行前检查关键文件、链接及父目录，拒绝已配置的根或运行中的系统。[测试](test-layout.py)从 RPM 中读取实际文件，构造小型测试目录并逐步注入异常。测试不包含时间戳、文件能力、扩展属性或断电后的回退。
- [wake-path.sh](wake-path.sh)只读取现有 MCE、Goodix 和唤醒统计。[verify-wake.py](verify-wake.py)核对两个息屏样本、8 个运行文件和配置的摘要及错误样本。手指双击、口袋误触和从深睡恢复仍须单独实测。

## 原始安装流程

以下步骤对应已有的 Linux ARM64 隔离构建记录。当前 Mac 的构建实例保持关闭。命令行入口不是设备安装器。

1. [inventory.py](inventory.py)验证每个输入，默认只输出清单。传入 --pack 时生成仅供内部使用的 private-inputs.tar，拒绝覆盖旧产物。[groups.py](groups.py)按固定基线生成三个安装列表。
2. 在 Linux 的私有构建工作目录创建空的 standalone 子目录，放入已验证归档内容、列表及脚本。相邻目录依赖 revision3 的 radio.sh 和带固定摘要的 vpu20_4v.mbn。目录结构和哈希由 [install.sh](install.sh)核查。
3. [bootstrap.sh](bootstrap.sh) 使用 bootstrap3 名称准备独立 RPM 工具根。[安装器](install.sh)接受全新编号 root 加数字，进入私有的挂载、网络、PID 和 IPC 命名空间，先建立有 xargs 的小系统，再安装 oneshot 提供者与其余包，保留各阶段报告。机器编号仅通过临时挂载提供。
4. [unpack.sh](unpack.sh)只从校验过的本地 system、vendor、odm 镜像只读提取资料。[compare-trees.py](compare-trees.py)比较类型、所有者、链接、硬链接和扩展属性。需要原有私有镜像，不能将它们或完整包归档放入公开发布。
5. 目前解包树和 RPM 根仍分离。后续须在独立 Linux 试验根合并，验证 vpu20_4v.mbn 原有摘要、挂载目标、首次启动任务、文件能力、私有身份和 Android 只读挂载。试验配置阻止自动确认槽位，不能直接用于手机。现有手机启动、备用槽位和 SSH 均保持不变。

## 仅用于既有 root3 的审计

[设备文件检查](check-defaults.sh)和[运行元数据](runtime-metadata.sh)仅比较包管理的文件摘要和能力状态。[逐项核对器](verify-defaults.py)独立重建两个预期文件的摘要，分类 RPM 返回的 40 行，保留尚未核对的差异。

[inspect-view.sh](inspect-view.sh)只接受已记录的 Linux ARM64 构建工作区。该目录要求上次保留的 root3、root3-report 和 private 树，以及固定版本的 [stage.py](stage.py)、[layout.json](../../../../../../../work/marble-mainline/standalone-20261219/layout.json) 和 [defaults.json](../../../../../../../work/marble-mainline/standalone-20261219/defaults.json)。显式 --inspect 在隔离的挂载、进程、网络和 IPC 命名空间中，用临时内存上层挂载测试根，核对原有 VPU 文件再只读叠加厂商目录。它只在临时层校正构建目录继承的权限，核对配置、能力、身份和回退，不执行目标程序或生成安装镜像。当前只做了本机脚本检查，完整 Linux 合并试验待执行。
