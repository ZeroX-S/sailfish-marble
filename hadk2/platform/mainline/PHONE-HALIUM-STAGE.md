# Marble 7.2.8 的 Sailfish 5.3.0.26 RAM 载荷

## 从真机 UFS 启动已暂存的用户态

R29 从实机 `userdata` 读取了 SHA-256 为 `900cb4d3e961d0f2326e7784760b2834f1eb8da421c260a1ea1139347b9caa01` 的 5.3.0.26 用户态归档。归档由 [stage-userland-on-v9.sh](stage-userland-on-v9.sh) 校验后发布在 `/var/lib/marble-halium-stage/5.3.0.26/`，文件名为 `<sha256>.cpio.gz`。要重建对应的临时启动镜像，在相同输入上向 [build-phone-halium-initramfs.sh](build-phone-halium-initramfs.sh) 加 `--staged-archive`。启动器读到该模式时会直接观察 USB 控制会话，归档由手机 UFS 提供。

早期根以 `ro,noload` 挂载 `userdata`，校验归档长度和哈希，再解包到 tmpfs。切根前卸载 `userdata`。真机随后通过原厂 Android API 32、AArch32 执行和 BinderFS 检查。相同存储路径在 QEMU Cortex‑A72 TCG 中也完成了 Android 启动和清理核验。该方案使用临时 Fastboot/FIT 内核启动，Sailfish 运行根和会话数据位于 RAM。[真机启动](../../../../work/marble-mainline/strict-halium/r29-physical-20261211T071915-launch.log) · [归档服务状态](../../../../work/marble-mainline/strict-halium/r29-physical-20261211T071915/archive-server.log) · [QEMU 验证](../../../../work/marble-mainline/strict-halium/staged-storage-qemu/tcg-halium.log)

对已经从 UFS 启动的开发会话，`phone-core-storage.sh BOOT_ID --write-staged-marker` 向该独立目录的 `probe-state/` 写入本次试验标记，随后卸载并只读重新挂载核验。默认入口用同一个脚本执行只读挂载及 v9 根识别。[真机写入和复读](../../../../work/marble-mainline/strict-halium/r29-physical-20261211T071915/ufs-staged-state.log)

## 独立可写根文件系统

`build-sidecar-root.sh ARCHIVE NEW_OUTPUT` 在 ARM64 Linux 上用同一归档创建独立的 ext4 根映像，核对三个 Android 镜像并生成初始文件哈希和文件系统 UUID。构建启动包时传入 `--staged-sidecar NEW_OUTPUT`。启动器在 `userdata` 的 `/var/lib/marble-halium-stage/5.3.0.26/` 查找 `sidecar-<uuid>.ext4`，确认属主、文件长度、UUID 和内部 Android 清单之后切换到可写根。外层 `userdata` 从运行会话的挂载命名空间分离，loop 设备继续持有映像。开发 SSH 密钥和运行期服务配置放在 tmpfs。退出时 systemd 切到 `/run/initramfs`，释放独立根的 loop 设备和外层 `userdata`。[映像和启动清单](../../../../work/marble-mainline/strict-halium/persistent-root-qemu/SOURCE-exitrd-v2) · [systemd exitrd](https://www.freedesktop.org/software/systemd/man/latest/bootup.html)

2026-12-11，在带独立 GPT `userdata` 测试盘的 QEMU Cortex‑A72 TCG 中，该根映像连续两次冷启动 Sailfish OS 5.3.0.26 与原厂 Android API 32。第二次启动核对首次写入 `/var/lib` 的标记哈希。退出先核对 System、Vendor、ODM 和 Halium 清理，再卸载内外两层 ext4。缺少 sidecar 时会在切根前报 `sidecar-path`，卸载外层文件系统并重启。Android 容器的 `/data` 使用单独的 tmpfs，本轮覆盖 Sailfish 根的持久写入。[首次关机](../../../../work/marble-mainline/strict-halium/persistent-root-qemu/exitrd-v2-1-shutdown.log) · [冷启动读回](../../../../work/marble-mainline/strict-halium/persistent-root-qemu/exitrd-v2-2-marker.log) · [第二次关机](../../../../work/marble-mainline/strict-halium/persistent-root-qemu/exitrd-v2-2-shutdown.log) · [缺少映像的对照](../../../../work/marble-mainline/strict-halium/persistent-root-qemu/exitrd-absent-sidecar.log)

R31 可写根候选复用 R29 实测的内核和设备树。临时 FIT、传输镜像和启动包已核对哈希，独立根映像仍在构建机。真机存储验收待 USB 重连后进行。[R31 构建记录](../../../../work/marble-mainline/strict-halium/ram31-sidecar-exitrd/build.log)

首次部署由 `stage-userland-on-v9.sh RUN SHA256 BYTES --sidecar UUID` 在已核对的 V9 B 槽上接收完整映像，通过 SHA‑256 后发布到独立目录。主机用 `serve-netboot-root.py RUN ABSOLUTE_VM_IMAGE --lima-instance marble-hadk` 直接读取构建虚拟机上的映像。R31 源文件保存在构建机的 `/var/lib/marble-hadk/persistent-roots/`。测试接收端校验了完整的 6 GiB 文件、传输中断后的重试，以及运行编号和 USB 对端的限制。[传输回归](../../../../work/marble-mainline/strict-halium/ram31-sidecar-exitrd/sidecar-transfer-fixture.log)

第二次试启前，`stage-userland-on-v9.sh --check-sidecar UUID BYTES` 只读检查已有映像的属主、模式、大小和 ext4 身份，以保留首次运行写入的数据。两次启动中的状态证据由 `phone-sidecar-state.sh BOOT_ID --write` 与 `phone-sidecar-state.sh NEW_BOOT_ID --check BOOT_ID SHA256` 采集。QEMU 回归验证了冷启动读回，并拒绝相同的启动 ID 和错误哈希。[V9 侧暂存与复用测试](../../../../work/marble-mainline/strict-halium/ram31-sidecar-exitrd/v9-staging-fixture.log) · [跨启动状态探针](../../../../work/marble-mainline/strict-halium/ram31-sidecar-exitrd/sidecar-state-fixture.log)

设备已经持有独立根时，主机调用 `run-post-usb-halium.py` 可以省略 `--archive`。启动器继续核对 FIT 与启动清单，设备在切根时检查独立卷和 Android 镜像。USB 下载及暂存归档模式仍需提供通过校验的配套归档。[主机启动器](run-post-usb-halium.py)

为复用已部署的独立根进行真机诊断，可用 `--staged-sidecar SIDECAR_BUNDLE --ram-copy` 构建临时启动包。早期引导将 `userdata` 块设备设为只读，以 `ro,noload` 挂载并直接读取独立根映像。复制完成后卸载外层卷，再从 tmpfs 中的映像挂载根与家目录。启动时需要为映像及服务预留内存，6 GiB 映像的最低可用内存为 8 GiB。运行期的修改随关机丢弃，存储检查通过 `marble_sidecar_storage` 区分这个会话。Linux 夹具通过比对整卷 SHA‑256 验证了原始映像字节保持一致。[引导实现](../halium/phone/stage.sh) · [存储隔离测试](../../../../work/marble-mainline/strict-halium/r47-ram-sidecar-dma/kernel-ram-sidecar-fixture.log)

### 原版设备锁使用的家目录卷

R33 沿用 R32 的 7.2.8 内核和已校验的独立根。家目录准备脚本在尚未启动用户会话的开发根内运行，参数为卷大小（MiB）。准备程序在当前 sidecar 内创建专用 ext4 文件、复制初始家目录并检查文件系统。在下次 R33 启动中，早期引导核对该卷的格式、大小和 UUID，在切根前挂载为 `/home`，并将 `/dev/sailfish/home` 指向实际挂载的块设备。当前测试卷使用未加密的 ext4。[家目录准备脚本](prepare-sidecar-home.sh)

在同一个写时复制磁盘上，QEMU 先准备专用卷，再分别在两个不同的 boot ID 中写入和冷启动读回标记。系统启动时公开的块设备与 `/home` 的挂载源一致。两次卸载均先释放 home 卷，再通过 exitrd 释放独立根和外层 `userdata`，Android 镜像的回退核验通过。[卷初始化](../../../../work/marble-mainline/strict-halium/r32-native-home/provision-result.log) · [跨冷启动读回与卸载](../../../../work/marble-mainline/strict-halium/r32-native-home/cold-readback-resumed.log)

R33 的实体 FIT 与启动器 `--check 33` 已通过离线检查，仍待真机试启。[启动器预检](../../../../work/marble-mainline/strict-halium/r32-native-home/physical-launcher-check.log)

### 在独立根安装显示、WLAN 与 USB 组件

在主机构建载荷时，依次给 [build-sidecar-core-payload.sh](build-sidecar-core-payload.sh) 传入 HWC2 构建目录、WLAN 构建目录、MTP 构建目录和新的输出目录。构建器先核对三组输入的 SHA‑256，生成五个 RPM、两组硬件文件和对应清单，最后输出整包 `SHA256SUMS` 的哈希。

设备先用对应的临时 FIT 进入独立 ext4 根。从已固定主机密钥的开发 SSH 会话把载荷解到 `/run` 的专用目录，再传入该会话的运行编号、boot ID 和主机记录的清单哈希。准备新的 `/home` 时，在首次图形登录前执行第二条命令。下次从同一独立根启动时，早期引导挂载此家目录，图形准备单元在 Android 容器前运行。WLAN 转发和限时 USB MTP 交接各自由现有服务入口启动。

```sh
sh "$PAYLOAD/install-sidecar-core.sh" "$RUN_ID" "$BOOT_ID" "$PAYLOAD" "$MANIFEST_SHA256"
sh "$PAYLOAD/prepare-sidecar-home.sh" 192
```

安装器限定运行目标为当前启动的独立根，先检查 RPM 事务和资产哈希，再发布两组硬件文件。R34 的 QEMU 对照拒绝了错误 boot ID、错误清单哈希和受损资产清单，并验证三个适配包可以安装到独立根。[安装器](install-sidecar-core.sh) · [拒绝与安装记录](../../../../work/marble-mainline/strict-halium/r34-hwc2/test-core-v2/boot-1-core.log)

R39 采用相同的 6 GiB UFS 独立根，配套载荷锁定 HWC2 0.1-5、WLAN 0.1-3 和 MTP 0.1-7。当前真机的冷启动已核对三包、根标记和带配额的 `/home` 标记。关机见证按图形会话、Android 容器和独立根的依赖顺序退出，随后核对原 V9 和 B 槽。[R39 配套载荷清单](../../../../work/marble-mainline/strict-halium/r39-panel-backlight/core-payload/SHA256SUMS) · [R39 上机记录](HALIUM-VALIDATION.md#r39-内屏亮度命令与启动包)

真机载荷可以在输出目录之后传入实体准备包和 WLAN 连接服务的构建目录。R40 新增两组 RPM，实体准备包在独立根冷启动时自动装载 Type‑C 和 WLAN 的依赖。连接服务从已核对的独立根显式启动，使用经过授权的 V9 Wi‑Fi 配置建立连接。退出时按依赖顺序释放租约、网卡及 Wi‑Fi 电源请求。[R40 整合载荷清单](../../../../work/marble-mainline/strict-halium/r40-dsi-readback/core-payload-with-station/SHA256SUMS) · [R40 真机验收](HALIUM-VALIDATION.md#r40-冷启动准备与受管-wlan)

### 临时 FIT 的内屏选型

`build-fit-ram-boot.py --panel-0d-0b` 适用于经 V9 只读查询确认使用 M16T `36 0d 0b` 的设备。生成器核对内核包含该驱动，修改已核实的 DSI 面板节点，并将面板的 `pm8350b_l1` 设为最接近原厂 1.250 V 的主线档位 1.248 V。R36 的主机启动器再次读回 FIT 内的选型和电压，核对当前 V9 启动的面板型号与 B 槽后才临时启动。内屏可见性以实体观察为准。[R35 对照与选型确认](HALIUM-VALIDATION.md#2026-12-11-r35-真机启动存储与-wlan) · [原厂面板设备树](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-devicetrees/blob/71accbf6ec3c0b99dc6616db2bfb8db609e4b20c/qcom/display/display/dsi-panel-m16t-36-0d-0b-dsc-vid.dtsi)

R51 的临时引导清单固定 7.2.8 Image、原厂面板选型和 `--ram-copy`。该 Image 包含 SDE alpha 修复，并带有 R42 实验保留的 R20 垂直时序。重新用同一独立根试启时，核对当前 V9 的型号和三个 B 槽分区，再用同一 FIT 载入地址启动临时镜像。开机回归应核对原厂 Android API 32、活动平面的 8 位 alpha 范围、非黑硬件 CRC、面板亮度和 TE。`userdata` 有已复现的 ext4 位图错误，本轮用只读卷复制独立根到 RAM。[R51 启动清单](../../../../work/marble-mainline/strict-halium/r51-sde-alpha-stock-panel/boot-physical/SOURCE) · [内核与模块 ABI](../../../../work/marble-mainline/strict-halium/r50-sde-alpha/kernel-build.log) · [显示实测](HALIUM-VALIDATION.md#原厂-composer-的透明度范围) · [SDE alpha 修复](dpu-sde-7.2.8/0012-marble-match-the-sde-plane-alpha-range.patch) · [R20 时序补丁](diagnostics/0010-marble-test-r20-vertical-timing-on-m16t-36-0d-0b.patch)

R52 使用标准构建入口和 V9 面板时序作为当前临时试启基线。完整清单一起固定了启动镜像与 R52 对应的 Type‑C 和 WLAN 包。旧独立根的 RAM 副本可使用同一个构建的 RPM，模块校验通过后再启动适配服务。四项联测通过后，持久部署仍需先处理只读检查发现的 `userdata` 位图错误。[R52 构建及配套清单](../../../../work/marble-mainline/strict-halium/r52-sde-alpha-stock-timing/CORE-SHA256SUMS) · [R52 真机联测](HALIUM-VALIDATION.md#r52-标准构建与原厂面板时序)

### R53 可写试启候选

R53 复用 R52 的 Linux 7.2.8 Image、FIT 设备树和配套 Type‑C/WLAN RPM。用 `--staged-sidecar` 构建启动归档时，R53 直接挂载独立 ext4 根，运行期写入留在该映像。主机已经回读并核对临时 FIT、Android v4 传输文件和配套 RPM。[主机预检](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/packaging.log) · [发布清单](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/CORE-SHA256SUMS)

QEMU 使用与 R53 真机候选逐字节相同的内核，在项目生成的 GPT 测试盘上完成两次冷启动。原厂 Android API 32、BinderFS 和 Sailfish `/home` 配额均正常。第二次启动读回首次写入根目录和 `/home` 的标记及哈希，配套 RPM 归档哈希一致。两次关机均完成 Android 镜像回退。关机后的 `e2fsck -fn` 检查确认测试 `userdata`、独立根和 `/home` 三层 ext4 均为干净状态，外层 V9 模拟标记和原始根映像校验一致。[冷启动回归](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/qemu-standard-persistence-verdict.log) · [离线检查](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/qemu-standard-filesystem-audit.log)

用户随后选择直接离线修复。真机修复后的 V9 超级块为 `clean`，R53 已从真机可写独立根启动，第二次冷启动读回了此前写入的根目录和 `/home` 标记。[修复与真机冷启动记录](HALIUM-VALIDATION.md#修复后-r53-真机可写冷启动)

R53 与 R40 的 Type‑C/WLAN 适配包都标作 `0.1-2`，内核模块清单不同。私有根升级器先核对 RPM 哈希、包身份和两组模块清单，再按 RPM 文件摘要识别需要替换的构建。再次运行时核对已安装的文件。已有独立根的真机试启入口是 `--boot-staged 53`，启动器会读取同一次 V9 启动的 `userdata` 超级块，并要求状态为 `clean`。实机首次 R53 会话用配套升级脚本替换包，下次冷启动用 `--check` 读回。[升级器](upgrade-sidecar-radio.sh) · [真机升级脚本](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/upgrade-radio-on-writable.sh) · [启动器预检](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/launcher-check.log)

真机用 `--boot-staged 53-edge` 选择已验收的 Goodix 下降沿。独立 `/home` 中的首次启动标记使测试环境直接进入桌面。Lipstick 的用户单元配置将内屏物理尺寸固定为实测的 70×154 mm，桌面按实际毫米换算手势阈值。[实际触控和屏幕尺寸](HALIUM-VALIDATION.md#触控与屏幕物理尺寸)

2026-12-12 的 `53-baseband-only` 启动配置在保留独立根、面板、触控及蓝牙修复的基础上，为 Android 添加 `androidboot.baseband=msm`。临时启动前核对 FIT 摘要、真机面板和 V9 B 槽，启动后核对实际 API 32、AArch32 和新 boot ID。显示、UFS、WLAN 与 USB 在同一 boot ID 上通过，结束后可以用受控关机流程返回 V9。[验收与日志](HALIUM-VALIDATION.md#r53-无线电身份对照与相机接口) · [R53 启动清单](../../../../work/marble-mainline/strict-halium/r53-modem-halium/baseband-only-transport/SHA256SUMS)

独立根已安装 `adaptation-marble-halium-audio-0.1-2`。在同一启动配置下冷启动，普通用户 PulseAudio 自动使用已验收的 Halium 扬声器、麦克风路由。音频适配随独立根保存，手机仍由临时 Fastboot/FIT 启动。已在装有该包的同一启动复验显示、UFS、WLAN 和 USB。[音频构建与验收](HALIUM-VALIDATION.md#r53-原厂-audio-hal-主设备)

`--boot-staged 53-camera` 选用含 CAMSS 的组合内核，默认将相机节点留在禁用状态。验收脚本核对启动 ID 和载荷哈希，在 RAM 中启用实体后置超广角。已验证 Android Camera3 的 NV12、JPEG 和原厂 CameraProvider 的 HwBinder 接口。使用组合内核的同一次冷启动也通过显示、UFS、WLAN 和 USB 联测。[组合内核和真机验收](HALIUM-VALIDATION.md#r53-android-camera3-后置超广角)

### `userdata` 压缩备份的容量核验

第二次 R51 启动从未挂载的只读 `userdata` 顺序读取了全部 240734154752 字节。手机端的 Zstandard 一级压缩计数得到 45705695461 字节，约 42.57 GiB。此次只输出统计，主机工作区当时有 113.11 GiB 可用。以同一次启动的 USB SSH 合成数据测得的 39.44 MiB/s 估算，传输约 18 分钟，实际还要完成归档校验。[整卷计数](../../../../work/marble-mainline/strict-halium/userdata-compression.6JahxFiH/full-zstd-count.log) · [USB 速率](../../../../work/marble-mainline/strict-halium/userdata-compression.6JahxFiH/usb-ssh-rate.log) · [只读探针](diagnostics/measure-userdata-backup-size.sh)

备份接收器先用解压流的原始大小和 SHA‑256 核对手机端的同一数据，再发布归档。合成测试拒绝了截断流。在独立的 ext4 测试卷加入 inode 位图校验错误后，只读检查返回 4，备份还原出的副本用 `e2fsck -fp` 修复后通过全盘检查，测试文件和原始备份输入的哈希均通过校验。正式备份与原卷离线修复等待授权。[接收器测试](../../../../work/marble-mainline/strict-halium/userdata-compression.6JahxFiH/archive-receiver-fixture.log) · [ext4 修复测试](../../../../work/marble-mainline/strict-halium/userdata-compression.6JahxFiH/recovery-preen-fixture.log)

离线修复入口使用同一个 RAM 维护会话的已发布备份。主机重验压缩文件和解压后的字节数及 SHA‑256。维护服务在修改前从未挂载的只读 `userdata` 重新计算整卷 SHA‑256，与备份相符才用 `e2fsck -fn` 检查并按结果执行 `e2fsck -fp`。写入阶段暂停原有返回计时，成功后恢复设备只读，确认离线复查干净，再安排有序返回。遇到需要人工判断的错误时保留只读维护会话。[修复入口](../../../../work/marble-mainline/strict-halium/userdata-compression.6JahxFiH/repair-userdata-from-backup.sh) · [维护计时器回归](../../../../work/marble-mainline/strict-halium/userdata-compression.6JahxFiH/repair-service-lease-fixture.log) · [e2fsck 手册](https://man7.org/linux/man-pages/man8/e2fsck.8.html)

同一测试卷同时加入块位图和 inode 位图校验错误。Sailfish 自带的 `e2fsck 1.47.2` 完成自动修复，复查干净且测试文件内容一致。另一组重复分配块的测试触发停止，设备恢复只读。接收器和修复入口之间也验证了启动 ID、归档截断和源卷哈希不匹配的拒绝路径。[接收器回归](../../../../work/marble-mainline/strict-halium/userdata-compression.6JahxFiH/repair-receiver-contract.log) · [两类位图复验](../../../../work/marble-mainline/strict-halium/userdata-compression.6JahxFiH/offline-repair-integration.log) · [人工修复条件对照](../../../../work/marble-mainline/strict-halium/userdata-compression.6JahxFiH/automatic-repair-refusal-fixture.log)

## USB 传输版载荷

物理载荷为 `work/marble-mainline/phone-halium-5326-r5/physical-r2/rootfs.cpio.gz`，约 7.9 MiB。它与 `kernel-halium-binderfs` 的 ARM64 Image 和 Marble DTB 配对。用本目录的 FIT 构建器打包时，内核地址取该次 U-Boot 实测值。从现有 `.26` R2 小型根保留官方 systemd 和静态 BusyBox，内核模块全部重新从同一次 7.2.8 `halium-build` 的校验过的 `lib/modules` 解析。载荷包含 `overlay`、`erofs` 及物理 USB-C 依赖，共 22 个模块。`loop`、configfs 和 USB ECM 为该内核的内建功能。ECM 使用主线 Marble 设备树中集成 DWC3 对应的 `a600000.usb` UDC。

已为之前实测的 `0xa76400000` 构建 FIT 和 Android v4 传输文件。该 FIT 在 DTB 中加入 `systemd.unified_cgroup_hierarchy=1`。传输文件从 `0x1000` 起包含完整的 FIT，已经回读核对。若实测内核地址变化，按新地址重建。[FIT 布局](../../../../work/marble-mainline/phone-halium-5326-r5/physical-r2-fit/layout.log) · [传输封装校验](../../../../work/marble-mainline/phone-halium-5326-r5/physical-r2-fit-transport/layout.log)

完整 Sailfish R5/API 32 归档为 `work/marble-halium/release-5.3.0.26/qemu-initramfs.gz`，1,764,783,569 字节，SHA-256 为 `9b5e08f41d2bc2ca79c8560ef65a7ec6f20e53c457ff0cccb82c51884ee49db9`。归档经 USB ECM 下载，启动器在 RAM 中核对长度和哈希，再解包到独立 tmpfs。实际切根使用现有 `halium/phone/stage.sh`，交给生产 `halium/phone/runtime-init.sh` 和 `.26` 的 systemd。最少需要 5,114 MiB `MemAvailable`，其间需要同时容纳压缩归档与展开后的根。Android System 和 Vendor 从 RAM 载荷以只读 loop 挂载，Android 写入放在 tmpfs。短时见证结束后重启，早期总看门狗为 420 秒。

## 重建和使用

在 ARM64 Linux 上，用配对内核包、已验证的 R2 早期根和原始 R5 归档构建。内核包需在区分大小写的 Linux 文件系统中解包，保留 `.config`、`SHA256SUMS`、`Image`、DTB 和整个模块树。

```bash
marble=platforms/xiaomi/marble-sailfish
archive=work/marble-halium/release-5.3.0.26/qemu-initramfs.gz
run=7b02612010000003
bash "$marble/mainline/build-phone-halium-initramfs.sh" \
  "$KERNEL_HALIUM_BUILD" work/marble-mainline/phone-smoke-5326-r2 \
  "$archive" "$NEW_BOOTSTRAP_OUTPUT" "$run"
```

主机在 USB ECM 接口使用 `192.168.231.2/30`。在临时启动前启动现有归档服务器，服务端会等待 ECM 地址出现。启动器进入 `xiaomi,marble` 设备树后配置设备端 `192.168.231.1/30`。

```bash
python3 "$marble/serve-netboot-root.py" "$run" "$archive"
```

从 `http://192.168.231.1:8080/status` 读取启动编号和新 boot ID，随后从 `/halium.log` 读取同一 boot ID 的见证。通过条件包括 `board=marble`、`kernel=7.2.8`、PID 1 为 Sailfish systemd、原厂只读 Vendor、实际 Android API 32 查询、BinderFS 中三个设备、Binder 服务查询以及停服务后的挂载/sysctl/镜像哈希回退。`marble_halium_sailfish_systemd=ready|vendor=real|rollback=verified` 是终态标记。默认 profile 拒绝其他设备树。`--qemu-virtio` 供本机测试，要求非 Marble 设备树，并复用同一下载、校验、切根、真实 systemd 和 Halium 见证。

无磁盘 QEMU `virt` 使用同一 7.2.8 BinderFS 内核，经 virtio 下载约 1.64 GiB 的原始 R5 归档并核对 SHA-256。生产切根与 runtime init 启动了 Sailfish 5.3.0.26 的 systemd。见证确认只读原厂 Vendor、实际 Android API 32 查询、BinderFS 返回 10 项服务，最后通过清理与 Android 镜像的哈希回读并重启。 [切根与重启日志](../../../../work/marble-mainline/phone-halium-5326-r5/qemu-boot.log) · [运行见证](../../../../work/marble-mainline/phone-halium-5326-r5/qemu-runtime-witness.log)

真机 R2 已通过主线内核交接、USB-C gadget 枚举、ECM 归档传输、SHA-256 校验和生产 `switch_root`。启动 ID 为 `146d4301-3c08-4858-ad45-0be476072d08`，Sailfish 5.3.0.26 的 systemd 成为 7.2.8 内核上的 PID 1。`mount-android.service` 成功，LXC 创建 Android 进程并执行 `/init`，随后 `droid-hal-init.service` 退出。实际 API 32 和 BinderFS 事务仍待手机端验收。内核日志还记录了 MSM DRM minor 1、Goodix Berlin 输入设备和缺少 `qcom/a730_sqe.fw`。[物理载荷来源](../../../../work/marble-mainline/phone-halium-5326-r5/physical-r2/SOURCE) · [切根与日志](../../../../work/marble-halium/parity-v9/phone-mainline-halium-marked-r2/trial.log) · [Halium 服务见证](../../../../work/marble-halium/parity-v9/phone-mainline-halium-marked-r2/halium.log)

开发用 RAM 载荷支持从已核对的本次启动 HTTP 报告固定临时 SSH 主机密钥。SSH 可在 Android 服务失败时继续读取 `/marble-net/www/` 的启动诊断。QEMU 的开发载荷复现了 `lxc-wait` 的 `container-start-timeout`，但捕获到 Android 创建了宿主侧 property socket。设备上的同类错误仍需开发会话确认。主机脚本 `watch-marble-usb.py` 被动跟踪已知原厂 Fastboot、U-Boot、RAM HTTP 和已固定主机密钥的 v9 SSH。`run-post-usb-halium.py` 校验外层镜像长度、FIT、R5 归档和原厂 Fastboot 槽位，再发送 `stage`/`continue`。[QEMU Android 启动诊断](../../../../work/marble-mainline/phone-halium-5326-dev/qemu-droid-hal-init.log) · [QEMU property socket 采样](../../../../work/marble-mainline/phone-halium-5326-dev/qemu-android-init.log)

用独立的 RAM 文件捕获 Android `/dev/kmsg` 后，HVF 复现明确显示 `apexd-bootstrap` 成功，之后 `execve("/system/bin/boringssl_self_test32", …)` 返回 `ENOEXEC`。Android 按原有自检失败路径退出，因此 LXC 没有可用的控制连接。相同内核已启用 `CONFIG_COMPAT`，同一份 ARM32 ELF 在 TCG Cortex-A72 确实执行并返回预期值 42，在 HVF 则返回 `ENOEXEC`。该手机旧 v9 的真机启动参数已包含 `allow_mismatched_32bit_el0`，内核亦记录在 CPU 4 检测到异构 32 位 EL0。真机开发 FIT 补回这个参数并保留原厂自检，物理运行仍需读取 `aarch32_el0`、自检日志和 API 32 结果复验。[Android 退出与 execve](../../../../work/marble-mainline/lxc-monitor-diagnostic/qemu-kmsg-retry.log) · [TCG 的 ARM32 执行见证](../../../../work/marble-mainline/lxc-monitor-diagnostic/arm32-qemu/boot.log) · [v9 的实机 CPU 日志](../../../../work/marble/resident-5322-native-472af77b3fe56a50/device-apm-stage-kmsg.log) · [内核异构 AArch32 规范](https://docs.kernel.org/arch/arm64/asymmetric-32bit.html) · [含 RAM Android 日志的兼容 FIT](../../../../work/marble-mainline/phone-halium-5326-dev/dev-physical-compat-kmsg-transport/stage2-fit-transport-v4.img)

相同 R5 归档在 TCG Cortex-A72 开发会话中通过了实际 Android API 32、BinderFS、临时 SSH 固定和原版 `boringssl_self_test32`。容器属性显示原版启动自检已运行，通过 LXC 再次执行同一原厂自检也返回 0。首次 Binder 查询得到 10 个服务，随后得到 13 个。[开发会话](../../../../work/marble-mainline/phone-halium-5326-dev/tcg-a72-halium.log) · [原版自检](../../../../work/marble-mainline/phone-halium-5326-dev/tcg-a72-ssh-aarch32.log)

较长的开发会话另发现原厂 `vndservicemanager` 持续重启。给该服务只读挂载 Halium 随包自带的 init 配置后，在同一次 QEMU 启动的 A/B 对照中，同一个厂商管理器进程连续运行了 30 秒，`/vendor/bin/vndservice list` 完成实际事务并返回 3 项服务，原厂 32 位自检再次返回 0。修正后的挂载脚本在没有 ODM 镜像的 R5 也使用这份单服务配置。它已装入新的物理开发包 `7b0261201000000d`，在 RAM 中启用并使用原样的已校验 R5 归档。[连续采样与实际 Binder 查询](../../../../work/marble-mainline/phone-halium-5326-dev/compat-candidate-audit/vndservicemanager-overlay-ab.log) · [新版物理开发镜像](../../../../work/marble-mainline/phone-halium-5326-dev/dev-physical-compat-kmsg-vnd-transport/stage2-fit-transport-v4.img)

使用相同构建器的无磁盘 Cortex-A72 QEMU 会话从完整 R5 归档启动，按 SHA‑256 核对已装入 RAM 的挂载脚本。厂商镜像是只读 EROFS，单服务配置也是嵌套只读挂载。原始启动日志记录系统和厂商 ARM32 BoringSSL 自检均以 0 退出，SSH 探针确认 API 32 和两类 Binder 查询。相同厂商服务 PID 保持 35 秒，同一 boot ID 的受控回退复核两份 Android 镜像 SHA‑256 后重启。[整包启动及挂载证据](../../../../work/marble-mainline/phone-halium-5326-dev/packaged-vnd-qemu/runtime-integration.log) · [SSH 探针](../../../../work/marble-mainline/phone-halium-5326-dev/packaged-vnd-qemu/ssh-probe.log) · [回退记录](../../../../work/marble-mainline/phone-halium-5326-dev/packaged-vnd-qemu/rollback.log)

2026-12-10 在 Redmi 真机用原厂 Fastboot 启动 `7b0261201000000d`，得到新 boot ID `032350a7-48c6-45fa-a40a-ea2042a2f600`。AArch64 Sailfish systemd 和 Android init 都是 ELF64。内核允许 CPU 4–6 执行 AArch32，两项原厂 BoringSSL 启动自检均返回 0，实机再执行系统自检也返回 0。Android 回读 API 32，三个管理器运行，系统与厂商 Binder 查询成功。Framework 的 `sys.boot_completed` 未置位。精简根用自带 BusyBox 限时只读计算 B 槽的 `boot_b`、`vendor_boot_b` 和 `dtbo_b`，三份 SHA-256 与原 v9 记录一致。[实机 Android 日志](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/development-ssh-probe.log) · [ABI 回读](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/halium-abi.log) · [v9 分区比对](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/v9-boot-fingerprints-compare.log)

真机启动日志记录 Android 根重挂载只读后，原先作为 OverlayFS 普通目录的 `/data` 无法创建条目，`tombstoned` 随后退出。新候选在同一 RAM 根下单独挂载 512 MiB 上限的 `/data` tmpfs。Cortex-A72 QEMU 整包试验内，Android 根和 Vendor 仍只读，`/data` 可写，Android shell 完成创建、写入、重新打开回读和清理，`tombstoned` 进入运行态，原版 32 位自检和两种 Binder 查询仍通过。后段采样在 305 至 315 秒记录了 35 至 36 个 `crash_dump32/64` 进程条目。两份 Android 镜像的回退哈希复验通过。新版真机 FIT 运行编号 `7b0261201000000e`，主机已验证外层长度、FIT 各子镜像以及内嵌 initramfs。真机后段失去调试连接的原因仍需独立定位。 [QEMU Android 挂载](../../../../work/marble-mainline/phone-halium-5326-dev/packaged-userdata-qemu/namespace-and-services.log) · [容器读写证据](../../../../work/marble-mainline/phone-halium-5326-dev/packaged-userdata-qemu/development-probe.log) · [后段采样](../../../../work/marble-mainline/phone-halium-5326-dev/packaged-userdata-qemu/runtime-health-2.log) · [QEMU 回退](../../../../work/marble-mainline/phone-halium-5326-dev/packaged-userdata-qemu/rollback.log) · [新版 RAM 传输镜像](../../../../work/marble-mainline/phone-halium-5326-dev/writable-data-physical/transport/stage2-fit-transport-v4.img)

同一可写 `/data` 候选在第二次 Cortex-A72 会话的两次采样中各有 35 个 `crash_dump32/64` 进程，两次共有 10 个相同 PID。多数在等待读取套接字，两个样本均无僵尸或不可中断睡眠进程，容器进程数为 242 至 243。TracerPid 将多个进程对应到停止在调试状态的相机、NFC、eSE 和传感器等厂商服务。QEMU 确认多个厂商进程分别崩溃，真机失去调试连接的触发条件仍需实机取证。 [进程和关联目标](../../../../work/marble-mainline/phone-halium-5326-dev/packaged-userdata-qemu-census/census-summary.log)

上一轮真机的 Android init 在读取 `/odm/etc/init` 时报告 ELOOP。在 QEMU 中复现了系统路径 `/odm/etc → /vendor/odm/etc` 和厂商路径 `/vendor/odm → /odm` 构成的循环。挂载已核对哈希的原厂 ODM 后，Android 能读取 `manifest_marble.xml`。用原厂记录中的硬件 SKU `marble` 及 SM7475 的厂商 SKU `ukee` 启动 Android，再显式请求 allocator，标准 graphics allocator 和 QTI allocator 均在 HIDL 注册，四次采样保持同一 PID。独立的整包冷启再次验证只读 ODM、两类 Binder、可写 RAM `/data`，并在显式请求后取得稳定的 allocator 注册。Composer 在对照中报告无法获取 DRM master，随后在 `HWCSession::Init` 发生空指针崩溃。新真机 RAM 包 `7b0261201000000f` 包含只读 ODM、这些启动参数和配套内核的 `socinfo` 模块，待实体复验。[实机 Android init](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/android-kmsg.log) · [归档差异与 ODM 哈希](../../../../work/marble-halium/release-5.3.0.26-stock-odm/archive-audit.log) · [HIDL 注册对照](../../../../work/marble-mainline/phone-halium-5326-dev/vendor-composer-ab-qemu/variant-f-manual-allocator.log) · [整包冷启](../../../../work/marble-mainline/phone-halium-5326-dev/stock-odm-qemu-clean/development-probe.log) · [Composer 崩溃记录](../../../../work/marble-mainline/phone-halium-5326-dev/vendor-composer-ab-qemu/variant-f-manual-composer.log) · [RAM 包校验](../../../../work/marble-mainline/phone-halium-5326-dev/stock-odm-candidate/transport-validation.log)

使用同一个 v9 `hwc2-probe` 复查两个 QEMU 条件。基线已有真实 HIDL allocator 注册，64×64 RGBA 缓冲区分配仍失败。让临时 Android 容器以厂商请求的名称使用主线非安全 DMA heap 后，同一个真实 allocator 完成分配，原探针在 CPU 映射中写入并读回 `114477ff`。受控退出核对了 System、Vendor、ODM 的哈希。这个结果覆盖 CPU 缓冲区，Adreno 渲染、Composer 和真机测试仍待单独验收。 [基线事务](../../../../work/marble-mainline/phone-halium-5326-dev/stock-odm-gralloc-qemu/baseline-transaction-retry.log) · [缓冲区读回](../../../../work/marble-mainline/phone-halium-5326-dev/stock-odm-gralloc-qemu/heap-alias-transaction.log) · [回退](../../../../work/marble-mainline/phone-halium-5326-dev/stock-odm-gralloc-qemu/rollback.log)

带根目录权限修正的候选已在 Cortex-A72 QEMU 冷启。输入归档保留原来的 `0700` 记录，切根后的 RAM 根目录为 `0755`，UID 100000 可正常执行程序。对照还复现了 v9 已有而 R5 缺少的 `audio` 组关系。只在开发 RAM 根给已存在的 `defaultuser` 加回该组，新进程继承了该组并保留原有组，重复调用无需再次修改。若在测试时才创建账户，由座席准备器在启动用户服务前执行同一检查。运行编号 `7b02612010000012` 的候选已加入这一改动，普通座席通过声卡播放仍待实体复测。 [QEMU 冷启普通用户](../../../../work/marble-mainline/phone-halium-5326-dev/rootmode-qemu-clean/ordinary-execution-test.log) · [QEMU 音频组](../../../../work/marble-mainline/phone-halium-5326-dev/rootmode-qemu-clean/ordinary-audio-membership.log) · [下一轮候选校验](../../../../work/marble-mainline/phone-halium-5326-dev/audio-policy-candidate/transport-validation.log)

RAM 10 的真机内核日志记录了切根后的固件安装被拒绝。原版 BusyBox 不支持 SHA-256 校验选项 `--quiet`。运行时改用 `-c` 后，ARM64 夹具验证了复制、重复执行和拒绝哈希不符的内容。真机 `7b02612010000013` 切根后读回三个 Adreno 固件的正确哈希，普通用户可从权限为 `0755` 的 RAM 根执行程序，原厂 ARM32 自检、API 32 和两类 Binder 查询通过。B 槽三份启动分区的 SHA-256 与原 v9 一致。 [原版工具夹具](../../../../work/marble-mainline/physical-runtime-watch-validation/stock-firmware-install-fixtures.log) · [实机固件](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/physical-runtime-branches.log) · [实机 Android 探针](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/development-ssh-probe.log) · [B 槽核对](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/v9-boot-fingerprints-compare.log)

## 真机功能验收准备

图形检查脚本会从已连接的 DSI 选择 DRM 主节点，读取匹配的渲染节点与 Goodix event 节点，并仅在独立的短时 systemd 单元里启动原版 Lipstick。图形开发根包含三个经来源校验的 Adreno 固件，开发会话中可使用匹配的 7.2.8 `evdev.ko`。真机已用这条路径验证 Turnip、KMS 翻页和可见的 Settings 子页；独立的实体手指用例待验证。[图形检查脚本](phone-graphics-smoke.sh) · [Adreno 固件](../../../../work/marble-mainline/adreno-firmware/marble-mainline-adreno-firmware.tar.gz) · [同机结果](../halium/parity/README.md#2026-12-10-1923-新版-ram-实测)

主线 WLAN 与音频固件已从固定版本的 Git 对象校验打包。上一次主线内核日志中 Wi‑Fi 的 PCIe0 在初始化时缺少时钟。加载匹配的 7.2.8 PHY 后先核对 PCIe 端点 `17cb:1103`，再验证 `ath11k_pci` 和联网。主线音频先核对 ADSP 运行以及 `SM8475-Xiaomi-Marble` 声卡注册，再进入扬声器、麦克风及 UCM 路由测试。[WLAN 与音频固件](../../../../work/marble-mainline/native-wlan-audio/mainline-wlan-audio-firmware.tar.gz) · [ALSA UCM 配置](../../../../work/marble-mainline/native-wlan-audio/mainline-marble-alsa-ucm.tar.gz)

Goodix 回归被动读取当前图形会话选中的真实 evdev 节点。触控启动应用的验收还要求同一 Lipstick 实例把新的 `jolla-settings` 进程置于前台。WLAN 和音频探针按当前 boot ID 记录端点、驱动、接口、ADSP 和 ALSA 声卡，按需将已校验的固件和 UCM 展开到私有 RAM 目录。[实体触控验收](phone-graphics-touch.md) · [WLAN 与音频盘点](NATIVE-WLAN-AUDIO.md)

打包的 R5 图形脚本为原厂组件建立私有 dconf 默认库，运行实际的 dconf 与 homescreen 服务，并在试验单元中提供启动完成标记。无头 QEMU 对照复现了强制 `shm` 客户端集成时的上下文创建失败。使用 `wayland-egl` 和私有 Mesa softpipe 后，原版 Settings 创建了 Wayland 窗口，并附上实际的 600×800 缓冲区。实体 DRM 翻页、屏幕内容和触控仍需核验。WLAN 和音频的驱动激活另有显式入口，每次推进前都复核现有 USB ECM，固件写入限于 RAM 根。[图形验收包](../../../../work/marble-mainline/phone-graphics-support/marble-r5-phone-graphics-capsule-r2.tar.gz) · [Settings 出帧日志](../../../../work/marble-mainline/phone-graphics-support/r5-settings-wayland-lean-qemu.log) · [RAM 外设激活](phone-native-wlan-audio-run.sh)

基带盘点读取 MPSS、IPA 和 QRTR 状态。可选 QRTR 查询在基带已运行时从宿主网络命名空间执行。当前主线内核的 Android LXC 使用独立网络命名空间，需分别验证宿主 QRTR/QMI 和电话服务。相机盘点核对 CAMSS、CCI 和传感器连线，以及厂商 Camera3 的请求管理器设备。当前内核配置和设备树缺少原生相机拓扑，厂商 CamX 路径也依赖下游 Spectra 设备。后置超广角 IMX355 已对应到原机的实体 slot 2、CCI0 和 CSIPHY0。上游 SM8450 CAMSS 补丁的独立 CSI2 PHY 前置依赖尚未回移。设备枚举、实际帧、SIM 注册和通话仍需实机验收。 [基带盘点](NATIVE-MODEM.md) · [相机盘点](probe-phone-camera-readiness.sh) · [IMX355 映射与回移审计](NATIVE-CAMERA.md) · [v9 功能对照表](../halium/parity/README.md#功能验收)

2026-12-10 的真机会话 `032350a7-48c6-45fa-a40a-ea2042a2f600` 从已验证的 pmaports 固件归档向 RAM 根提供了签名 VPU 固件，并加载同一内核构建的 `videocc-sm8450` 和 `qcom-iris`。Iris 在 `/dev/video0` 接受 8 帧 320×240 H.264 测试流并输出 8 帧 NV12，读取亮度采样确认两种棋盘格相位各 4 帧。HEVC、VP9 和编码节点已枚举，仍待实际视频输入输出验收。 [固件与驱动启动](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-iris/activation.log) · [硬件解码日志](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-iris/v4l2-decode-retry.log)

### 开发会话操作

给构建器追加 `--development DROPBEARMULTI PUBLIC_KEY`，使用单个 Ed25519 公钥和同次构建的完整 7.2.8 模块树。Dropbear 仅监听 USB ECM 地址 `192.168.231.1:2222`，服务端在每次启动的 `/run` 生成 Ed25519 密钥。可用 `--firmware FIRMWARE_TAR_GZ` 在初始 ramfs 和切根后的临时根目录放入三个 SHA-256 已核对的 Adreno 文件。带固件和 cgroup 诊断的物理候选运行编号为 `7b02612010000007`，FIT 使用此前实测地址 `0xa76400000`。[开发载荷来源](../../../../work/marble-mainline/phone-halium-5326-dev/dev-physical-cgroup/SOURCE) · [开发传输镜像校验](../../../../work/marble-mainline/phone-halium-5326-dev/dev-physical-cgroup-transport/SHA256SUMS)

等 `/ssh-session` 返回 `ssh-ready`，再核对 boot ID 和服务端密钥摘要并启用严格主机密钥验证。

```bash
python3 "$marble/mainline/pin-phone-halium-development.py" "$run" "$V9_BOOT_ID" "$NEW_KNOWN_HOSTS"
ssh -i "$SESSION_PRIVATE_KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
  -o "UserKnownHostsFile=$NEW_KNOWN_HOSTS" -p 2222 root@192.168.231.1
```

主机可用 `run-post-usb-halium.py --await-stock N` 在当前会话内等待已知原厂序列号。脚本把下一阶段限制到同一 USB 端口，并核对 FIT 内的 initramfs 与所选启动清单。开发模式追加 `--observe-halium N --identity "$SESSION_PRIVATE_KEY" --arm32-fixture "$ARM32_FIXTURE"` 后，会在固定 SSH 主机密钥后继续采集启动结果，并通过同一 RAM boot ID 的 SSH 核对实际 ARM32 执行、原厂 BoringSSL 自检和 Binder 事务。诊断日志保存在本次主机输出目录。[主机启动器](run-post-usb-halium.py) · [真机 Android 验收探针](probe-phone-halium-development.sh)

可给同一开发 SSH 探针追加 `--v9-fingerprints V9_READBACK_LOG`。它在已验证的主线 RAM boot ID 中按内核报告的 GPT 分区名只读查找 `boot_b`、`vendor_boot_b` 和 `dtbo_b`，再由主机逐项比对原 v9 的 SHA‑256。重启后可以在已核对的 v9 boot ID 内使用同一只读脚本的 `installed-v9` 模式复核。分区匹配与当前 Sailfish/Lipstick 状态分别验收。[分区只读检查](phone-v9-boot-fingerprints.sh) · [原 v9 三分区基线](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/v9-after-stage2-r2-pstore.log)

`--collect-inventory` 在同一固定身份的 RAM SSH 会话内追加只读盘点，记录通用 v9 对照项、原生 WLAN 和音频、DRM 与 Goodix 节点、基带及相机拓扑。盘点与 Android 自检互相独立，Android 启动失败时仍可保存驱动线索。虚拟只读 GPT 夹具验证了三份启动分区的筛选和预期哈希，可用于复核主机证据收集逻辑。[分区读回夹具](../../../../work/marble-mainline/boot-fingerprint-fixture/boot.log)

USB HTTP 提供 `droid-hal-init.log`、`mount-android.log`、`halium-lxc.log`、`android-init.log` 和 `diagnostic-kernel.log`。切根后的前三分钟内，采样记录 LXC payload cgroup、`NSpid`、宿主和容器属性服务 socket，以及 LXC Unix socket。实际 BinderFS 服务查询成功后保留 Halium 容器供交互测试，启动失败仍保留 SSH。用 `systemctl start --no-block marble-halium-development-stop.service` 停掉 Halium、检查 sysctl 和镜像哈希，然后重启。切根后约 25 分钟自动启动同一回退服务，初始 RAM 启动后 30 分钟为强制重启上限。[QEMU 严格固定密钥登录](../../../../work/marble-mainline/phone-halium-5326-dev/live-qemu-ssh.log) · [独立进程和 socket 采样](../../../../work/marble-mainline/phone-halium-5326-dev/live-qemu-android-init.log)

主机保存这一轮的 `status.log` 后，可以在外设测试的同时运行 `watch-marble-usb.py --runtime-trial "$TRIAL_OUTPUT" --seconds 1500`。它分别记录 USB 枚举、ECM 路由、ICMP、带有相同启动标识的 HTTP 回执以及 SSH banner。每次保存日志时都再次确认启动标识，连接中断会保留上一次有效采样。结果在对应试验目录下的 `runtime-watch-*/timeline.log` 和诊断日志中。[运行观察器](watch-marble-usb.py)

外设测试结束后可运行 `observe-phone-halium-return.py --run-dir "$TRIAL_OUTPUT" --v9-known-hosts "$V9_KNOWN_HOSTS"`，收集同一 RAM boot ID 的停止和回退记录。观察器按启动归档 SHA-256 核对该归档所含的全部 Android 镜像。显式加入 `--request-stop "$SESSION_PRIVATE_KEY"` 才会通过已固定密钥的 RAM SSH 请求受控停止。请求未得到确认时仍继续观察 USB，保留后续独立的恢复证据。重启后，原 v9 的 SSH 主机密钥只证明传输身份。原 v9 可无密码登录时，再提供 `--v9-identity "$V9_PRIVATE_KEY" --prior-v9-boot-id "$V9_BOOT_ID"`，核对新的启动 ID、5.3.0.22 v9、B 槽和 Lipstick 进程。安装分区的哈希由独立只读探针核对。[回退观察器](observe-phone-halium-return.py) · [只读分区检查](phone-v9-boot-fingerprints.sh)

如果上一轮已经保存了完整的 RAM 停止记录，再次运行观察器时会按归档、run ID 和 boot ID 重新核对这份记录，然后从等待 v9 USB 接入继续。识别到有效的既有停止记录时会跳过停止请求。RAM 的回退结果和重启后 v9 的验证结果分别记录。 [续接验证](../../../../work/marble-mainline/physical-runtime-watch-validation/return-resume-fixtures.log)

RAM 10 和 RAM 13 受控重启后，Mac 都在同一 Hub 端口记录 USB 地址分配失败。RAM 13 的 MTP 临时切换实验提供了独立对照：在两个 gadget 的绑定之间留出 4 秒后，Mac 能重新枚举，原 ECM 也恢复到同一启动 ID。RAM 14（`7b02612010000014`）在三份镜像哈希核对通过并保留 12 秒供主机读取回退报告后，校验 gadget 序列号与 `a600000.usb`，解除绑定，等待 5 秒后重启。解绑结果写入内核日志和 `pmsg`。QEMU、失败回退和身份不匹配的 gadget 均不执行解绑。ARM64 BusyBox 夹具覆盖正常、QEMU、错误序列号、错误控制器和解绑失败五条路径。 [RAM 13 端口记录](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/mac-usb-early-return.log) · [MTP 到 ECM 的对照](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/usb-mtp-cable-cleanup.log) · [RAM 14 构建及回读](../../../../work/marble-mainline/phone-halium-5326-dev/usb-release-candidate/build.log) · [解绑夹具](../../../../work/marble-mainline/phone-halium-5326-dev/usb-release-candidate/usb-release-fixture.log)

同版本见证在无磁盘 Cortex-A72 QEMU 冷启动，通过下载、哈希校验、切根、Halium 启动、三份镜像回退和重启。该虚拟配置保持 virtio 网络直到重启，物理 DWC3 解绑由实体运行单独验证。 [QEMU 启动及回退核对](../../../../work/marble-mainline/phone-halium-5326-dev/usb-release-candidate/qemu-validation.log)

真机 RAM 14 受控停止后，Mac 记录的「RAM gadget 离线到首次地址分配失败」间隔从 RAM 13 的约 1.13 秒增至约 6.22 秒。同一 Hub 端口依然无法给设备分配地址。用户确认 v9 已出现并重插数据线，Mac 重新枚举 Redmi、匹配原 v9 SSH 主机密钥。默认见证恢复至 RAM 13 的文件哈希，带延时的见证保留在已验证的 RAM 14 归档中，供以后复查。 [RAM 13 主机时间线](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/mac-usb-early-return.log) · [RAM 14 主机时间线](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/r14-mac-usb-return.log) · [v9 重插核验](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/v9-replug-verification.log)

从已真机使用的 RAM 15 FIT 回读到，Marble 的 SNPS eUSB2 PHY 以 RPMh 控制器的 CXO 为 `ref`，DWC3 运行在 peripheral/high-speed。上游 `0645645582ee` 修复的是另一条使用 GCC `gcc_eusb3_0_clkref_en` 路径的 0 Hz 问题。Marble 的 FIT 取用已匹配的 RPMh phandle，现有的上游时钟修复覆盖了不同的引用路径。 [RAM 15 FIT 回读](../../../../work/marble-mainline/camera-readiness-audit/camss-728-backport/ram15-usb-reference-clock.log) · [上游修复说明](https://lore.landau.one/lkml/179416929446.628393.886593094682122369.b4-ty%40b4/T/)

若内核启用的 pstore 后端为 `ramoops`，实体 RAM 启动会把早期阶段和后期崩溃进程状态的小标记写入保留内存。回到 v9 后，观察器只读取与本轮 run ID 和 boot ID 匹配的标记。离线夹具已验证 EFI 后端和非实体配置不写阶段标记，并排除其他启动的记录。另一个使用同一主线内核和相同内存分区大小的无磁盘 QEMU 试验，从实际 `/dev/pmsg0` 写入测试标记并在热重启后读回。真机候选 `7b02612010000010` 的 FIT 已核对指定 `pstore.backend=ramoops`，归档与 `0f` 相同。实体复位后能否读回仍待实测。[写入和读回夹具](../../../../work/marble-mainline/physical-runtime-watch-validation/ramoops-fixtures.log) · [QEMU 热重启](../../../../work/marble-mainline/physical-runtime-watch-validation/ramoops-qemu/serial.log) · [试启包校验](../../../../work/marble-mainline/phone-halium-5326-dev/ramoops-candidate/transport-validation.log)

需要 Android init 原始日志时，给开发构建追加 `--android-kmsg`。临时容器的 `/dev/kmsg` 绑定到单独 2 MiB tmpfs 内的普通文件，USB `/android-kmsg.log` 发布最近 128 KiB。带这个选项及 Adreno 固件的物理 CPIO 运行编号为 `7b02612010000009`。[Android 日志载荷来源](../../../../work/marble-mainline/phone-halium-5326-dev/dev-physical-kmsg/SOURCE)

TCG Cortex-A72 使用同一 7.2.8 内核进入开发会话，固定主机密钥后通过 SSH 验证容器已保留。Android 回读 API 32、`armeabi-v7a,armeabi` 和初始 BoringSSL 自测的启动时间。重新执行安装的 `boringssl_self_test32` 返回 0，Binder 查询返回 13 项服务。原 v9 实机的启动参数包含 `allow_mismatched_32bit_el0`，用于启用支持 AArch32 的 CPU 核心。[TCG 交互验收](../../../../work/marble-mainline/phone-halium-5326-dev/tcg-a72-ssh-aarch32.log) · [原 v9 实机启动参数](../../../../work/marble-halium/parity-v9/phone-dev-run/display-bootargs.log) · [Linux ARM64 异构 AArch32 文档](https://kernel.org/doc/html/v7.2/arch/arm64/asymmetric-32bit.html)

### 区分 AArch32、Android 与驱动故障

在运行编号 `7b02612010000009` 的开发 SSH 会话中运行独立探针。以下命令将经 SHA-256 核对的静态 ARM32 ELF 放在本次启动的 `/run`。`DEV_BOOT_ID` 使用本次 `/ssh-session` 的 UUID。ELF 只执行 `exit(42)`，无需 Android linker 或 Binder。用 `--rerun-self-test` 可以在已启动的容器中复跑原版自测，启动时的原版测试和 `reboot_on_failure` 配置保持原样。

```bash
fixture=work/marble-mainline/phone-halium-5326-dev/compat-candidate-audit/arm32-elf
fixture_sha=$(shasum -a 256 "$fixture" | cut -d ' ' -f 1)
ssh_args=(-T -i "$SESSION_PRIVATE_KEY" -o BatchMode=yes -o IdentitiesOnly=yes
          -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=$NEW_KNOWN_HOSTS" -p 2222 root@192.168.231.1)
remote_fixture=$(ssh "${ssh_args[@]}" 'set -eu; umask 077; p=$(mktemp -d /run/marble-probe.XXXXXXXX); cat > "$p/arm32"; chmod 0700 "$p/arm32"; printf "%s\n" "$p/arm32"' < "$fixture")
ssh "${ssh_args[@]}" sh -s -- 7b02612010000009 "$DEV_BOOT_ID" "$remote_fixture" "$fixture_sha" --rerun-self-test \
  < "$marble/mainline/probe-phone-halium-development.sh"
```

- 静态 ELF 未返回 42 时，读 `aarch32_el0`、兼容启动参数和 SSH CPU affinity，先确定内核与 CPU 的 AArch32 执行条件。
- 静态 ELF 成功后，`android-init`、自测或 Binder 类失败从 Android 启动证据定位。读取 `android-kmsg.log` 的原始失败行，核对 Android init 的 CPU affinity、只读 Vendor、API 32 和三个 BinderFS 设备。`android_self_test32_boottime` 记录启动动作，显式复跑另外验证执行结果。
- Android 通过后仍可能需要实机显示或外围设备验证。探针输出相关 DRM、Adreno、DSI、Goodix 内核行，显示和输入验收使用各自的功能探针。
- 执行受控停止后，保留同一 boot ID 的 `/halium.log` 和最终 `rollback=verified` 标记。该标记覆盖容器、挂载、sysctl 和镜像哈希回退。设备重启后用全新的设备 boot ID、v9 身份和 BSP 回读确认回到已安装系统。

使用 `phone-aarch32-probe.S` 可重新构建这个 ELF。原始 R5 镜像中的两个 ARM32 自测触发条件及其重启策略已直接回读，原始目标程序为 ARM EABI5 ELF，解释器为 `/system/bin/linker`。[原始自测配置与 ELF 检查](../../../../work/marble-mainline/phone-halium-5326-dev/compat-candidate-audit/android-self-test-audit.log) · [兼容 FIT 审计](../../../../work/marble-mainline/phone-halium-5326-dev/compat-candidate-audit/fit-audit.log)

在同一次 TCG 启动中，原厂 VND init 配置使 `vndservicemanager` 连续六次采样为 `restarting`，而宿主与容器的 `/dev/vndbinder` 均为正确的 BinderFS 设备。将 R5 自带的配置只读绑定到原厂 init 文件后，唯一内容变化是该服务的 `LD_PRELOAD=libselinux_stubs.so`。进程在 30 秒内保持同一 PID，实际 vendor Binder 查询返回三个服务，完整 AArch32、API 32、自测及三管理器探针通过。[同次启动 A/B 结果](../../../../work/marble-mainline/phone-halium-5326-dev/compat-candidate-audit/vndservicemanager-overlay-ab.log) · [进程库映射](../../../../work/marble-mainline/phone-halium-5326-dev/compat-candidate-audit/vndservicemanager-overlay-process.log) · [完整 SSH 探针](../../../../work/marble-mainline/phone-halium-5326-dev/compat-candidate-audit/runtime-probe-overlay.log)
