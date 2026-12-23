# Marble 主线衍生内核

[12 月 19 日整合验证](../../../../work/marble-mainline/integration-20261219/RESULT.md) · [最新 25 项与 80 项逐行结果](../../../../work/marble-mainline/integration-20261219/MATRIX.md) · [内存和温度实测](../../../../work/marble-mainline/integration-20261219/monitor/RESULT.md)

手机仍运行 7.2.8 和音频候选 11。生产根仅增量升级内存插件 0.1-2，待正常激活。hadk2 与 47 包组合通过离线脚本事务、真机临时根文件事务及 QEMU 的 LVM2 交接，未完成整机发布验收。下方原有记录保留各自历史口径。

[HADK 与 libhybris 实机核查](../../../../work/marble-mainline/hadk-after11-20261218/RESULT.md) · [25 项官方清单与 80 项功能明细](../../../../work/marble-mainline/hadk-after11-20261218/ACCEPTANCE.md)

[日常功能更新](../../../../work/marble-mainline/daily-after11-20261218/RESULT.md) · [候选 11 分声道对照](../../../../work/marble-mainline/audio-reopen-20261218/manual-2027/RESULT.md) · [18 类、80 项功能清单](../../../../docs/marble-v9-parity-plan.md)

当前组合为 Sailfish 5.3.0.26、Linux 7.2.8、Halium 12.1 和官方 LVM2。音频保持候选 11。相机基础包 56.5.1、相机 HAL 15、拼音兼容包 2 和启动记录 1 已安装。后台相机仍使用 HAL 14，重载后再验证实际对焦。本轮没有重启手机。GPU 错误清理补丁仅离线验证。

[持久启动摘要](startup/boot-history/README.md) · [拼音输入框切换](pinyin-compat/field-transition/README.md) · [相机基础包](camera-integrity/README.md) · [数据线与时隙](audio/tdm-channel-audit/README.md) · [PCM 描述修正](audio/v9-shmem/README.md) · [音量控制](volume-keys/README.md) · [时钟与功放](audio/v9-tdm/README.md) · [主摄对焦](camera-autofocus/README.md) · [GPU 就绪检查](startup/kgsl-ready/README.md) · [UFS 启动入口](UFS-BOOT.md)

[旧版组合验收](../../../../work/marble-mainline/release-official-lvm2-v5/FINAL-VERIFICATION-REPORT.md)保留三镜头、拍照、视频、镜像、0.6×–4× 缩放及待机历史。此前测得的 1.14 秒为主摄回切到首帧的等待时间，不代表对焦速度。

## 通用构建配方与早期路线记录

这个目录提供 Redmi Note 12 Turbo / POCO F5（`marble`）的原生 Linux 内核构建入口。配方固定在 `iLtanaka/pmaports` 的 `c8dafb0aedb685b61387c879c246fc46bc49b98c`，使用 Linux 7.2.8、60 个板级补丁和同一提交的 aarch64 配置。该树以 `sm8475` 命名设备树文件，并在 `/compatible` 声明 `xiaomi,marble`、`qcom,sm7475`。[内核配方](https://github.com/iLtanaka/pmaports/blob/c8dafb0aedb685b61387c879c246fc46bc49b98c/device/testing/linux-xiaomi-marble/APKBUILD)

ALT Mobile 的维护者在同型号上报告了 DRM 显示、Freedreno、Goodix 触摸、UFS 启动、音频、Wi-Fi、蓝牙、LTE 数据及短信的实机结果。Sailfish 的 Qt/Lipstick 与这些主线驱动之间还需要独立验证。Halium 仍使用与 Android `vendor`、`vendor_boot`、`vendor_dlkm` 配套的 GKI 路线，不能把这个原生内核包作为直接替换件。[ALT Mobile 实机记录](https://github.com/iLtanaka/alt-mobile-marble/blob/9c5315d38445283ba0677d6bfd3012c9b028574e/README.md) · [Sailfish Halium 指南](https://github.com/sailfishos-open/droid-config-halium/blob/89c2d46e8cd13fb06aac827de5621916baec36c0/README.md)

## 构建与验证

在仓库根目录准备上游源码。脚本从固定 Git 提交读取配方，并按配方中的 SHA-512 校验内核归档、补丁和配置。

```bash
mkdir -p work/marble-mainline/inputs
git init work/marble-mainline/inputs/pmaports
git -C work/marble-mainline/inputs/pmaports fetch --depth=1 \
  https://github.com/iLtanaka/pmaports.git c8dafb0aedb685b61387c879c246fc46bc49b98c
curl -fL https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.2.8.tar.xz \
  -o work/marble-mainline/inputs/linux-7.2.8.tar.xz
```

只编译设备树时，使用 macOS 或 Linux 上的 Clang、`dtc`、`fdtget`、Python 3 和 SHA-2 工具。输出包含 `sm8475-xiaomi-marble.dtb`、`SOURCE`、`SHA256SUMS`。此模式验证补丁应用、DTS 编译及设备型号。

```bash
platforms/xiaomi/marble-sailfish/mainline/build-kernel.sh dtb \
  work/marble-mainline/inputs/pmaports \
  work/marble-mainline/inputs/linux-7.2.8.tar.xz work/marble-mainline/dtb
```

完整构建在 Linux 本地文件系统下执行。下面以 Ubuntu 24.04 的 LLVM 19 为例。输出包含 ARM64 `Image`、同一次构建产生的板级 DTB、`kernel.release`、`lib/modules/<release>`、来源记录和摘要。

```bash
sudo apt-get install --no-install-recommends build-essential bc bison flex \
  clang-19 llvm-19 lld-19 libssl-dev libelf-dev pkg-config \
  device-tree-compiler zstd kmod git xz-utils perl python3
export PATH="/usr/lib/llvm-19/bin:/usr/sbin:$PATH"
platforms/xiaomi/marble-sailfish/mainline/build-kernel.sh build \
  work/marble-mainline/inputs/pmaports \
  work/marble-mainline/inputs/linux-7.2.8.tar.xz work/marble-mainline/kernel 2
(cd work/marble-mainline/kernel && sha256sum -c SHA256SUMS)
```

完整包保留 `xt_TCPMSS.ko.zst` 和 `xt_tcpmss.ko.zst` 两个模块文件。跨主机传输时先在 Linux 上归档，并在区分大小写的文件系统中解包。

可以用本仓库已有的 Sailfish 5.3.0.22 初始用户空间归档，在 QEMU `virt` 上验证内核能将启动流程交给 systemd。

```bash
python3 platforms/xiaomi/marble-sailfish/verify-ramdisk-qemu.py \
  --kernel work/marble-mainline/kernel/Image \
  --ramdisk work/marble/sfos-5.3.0.22-inputs/sailfish-early-userspace.cpio.gz \
  --log work/marble-mainline/qemu-sailfish-5.3.0.22.log \
  --expect 'sailfish_early_userspace=ready|release=5.3.0.22|pid1=systemd'
```

## Sailfish 5.3.0.26 真机启动见证

在 ARM64 Linux 构建机执行。`KERNEL_BUILD` 是包含 `Image`、`kernel.release` 和完整模块目录的同次构建；`SAILFISH_ROOT` 是已安装 5.3.0.26 的候选根。输出的精简归档包含官方 systemd 和当前内核的 USB‑C、Goodix 所需模块。启动后通过 USB ECM 的 `192.168.231.1:8080/status` 和设备侧 kernel log 报告实际 Sailfish 版本、内核、设备树身份、新 boot ID 和 PID 1。设备支持 pstore 时也写入同一标记。根文件系统全程在内存中，启动时安排 85 秒后的重启。

```sh
sudo bash build-phone-smoke-initramfs.sh "$SAILFISH_ROOT" "$KERNEL_BUILD" \
    "$OUTPUT_DIR" "$(openssl rand -hex 8)"
```

真机见证归档已在 QEMU `virt` 中使用实际 7.2.8 Image 启动 Sailfish 5.3.0.26 的 systemd。R2 增加了进入 init 和交给 systemd 的阶段标记，两项均在 QEMU 通过。实体结果要求标记中的 `board=marble`，QEMU 标记为 `board=other`。[R2 归档验收](../../../../work/marble-mainline/phone-smoke-5326-r2/qemu-smoke.log)

## 实机内存启动边界

**ABL 第一阶段已在真机通过。** 2026-12-10，原厂 Fastboot 用 `fastboot boot` 加载了基于 `4e1c8502` 的 U-Boot 2026.10 自动 Fastboot 镜像，重新枚举后由 `getvar version-bootloader` 确认。镜像使用 Android v4、gzip U-Boot 和独立的 U-Boot 板级 DTB。[实机见证](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/stage1-uboot-detect.log) · [U-Boot USB gadget 修复](https://github.com/iLtanaka/u-boot-marble/commit/4e1c8502a39213eca383b11bdb716749c2953d76)

**U-Boot 第二阶段具备源码支持。** U-Boot 的 Fastboot `boot` 路径从运行时分配的 RAM 缓冲区调用 `bootm`。Android v2 格式允许在同一内存镜像中携带内核、initrd 和板级 DTB。ARM 启动代码会把运行时内存布局和 initrd 地址写回传给内核的 DTB。验收需要先识别到临时运行的 U-Boot，确认缓冲区和内核加载地址，再从 Linux 读取板级 compatible、新 boot ID 和初始用户空间标记。之后验证 UFS、DRM、触摸和 Sailfish 的 Wayland 会话。[Fastboot 内存启动实现](https://github.com/iLtanaka/u-boot-marble/blob/4e1c8502a39213eca383b11bdb716749c2953d76/drivers/fastboot/fb_common.c#L132-L165) · [内存地址分配](https://github.com/iLtanaka/u-boot-marble/blob/4e1c8502a39213eca383b11bdb716749c2953d76/arch/arm/mach-snapdragon/board.c#L369-L409) · [Android RAM 镜像和 DTB 选择](https://github.com/iLtanaka/u-boot-marble/blob/4e1c8502a39213eca383b11bdb716749c2953d76/boot/bootm.c#L488-L524) · [DTB 的 ARM 修正](https://github.com/iLtanaka/u-boot-marble/blob/4e1c8502a39213eca383b11bdb716749c2953d76/boot/image-fdt.c#L587-L660)

### 两阶段镜像复现

第一阶段使用固定的 Marble U-Boot 源码。在 ARM64 Linux 上安装 U-Boot 构建依赖，提供含 `gki` 模块的 AOSP `mkbootimg.py`。构建器生成 ABL 使用的 v4 镜像，验证 gzip 末尾紧跟 U-Boot 板级设备树，并在编译的默认环境中校验自动进入 Fastboot 的命令。Fastboot 的刷写和擦除后端已禁用。该镜像在实机从原厂 ABL 临时启动后返回了 `U-Boot 2026.10`。

```bash
curl -fL https://codeload.github.com/iLtanaka/u-boot-marble/tar.gz/4e1c8502a39213eca383b11bdb716749c2953d76 \
  -o u-boot-marble-4e1c8502.tar.gz
platforms/xiaomi/marble-sailfish/mainline/build-abl-fastboot.sh \
  u-boot-marble-4e1c8502.tar.gz "$MKBOOTIMG" stage1
python3 platforms/xiaomi/marble-sailfish/mainline/build-ram-boot.py \
  work/marble-mainline/kernel "$INITRAMFS_CPIO_GZ" "$MKBOOTIMG" stage2
```

第二阶段的 v2 镜像包含 gzip 压缩的 7.2.8 Image、独立 initramfs 和主线 Marble DTB。三段文件偏移及哈希写入 `layout.log`。加载地址由 U-Boot 根据实机 RAM 计算。验证应在第一阶段重新枚举、`fastboot getvar version-bootloader` 显示 U-Boot 后进行。两阶段均使用 `fastboot boot`。从已枚举的 U-Boot 执行 `fastboot reboot` 可退出临时会话。USB 无法枚举时，长按电源键复位并松开，让 ABL 继续原有启动槽。

为复核镜像解析，给第一阶段构建器传入 `--diagnose`。收到第二阶段镜像后，这一变体执行 `bootm start`，记录镜像解析状态，再重新枚举 Fastboot。`fastboot oem console` 可读取 `marble_uboot_diag=bootm-start-ok` 或相应失败标记。随后用 `fastboot reboot` 退出。诊断覆盖内核和设备树查找以及 initramfs 识别。解压、交接到 Linux、USB 会话和 Sailfish systemd 各需实际见证。

首次真机试验中，U-Boot 已确认收取第二段的 Android v2 镜像，随后 USB 离线。该次没有观察到 `board=marble` 的 Linux/Sailfish 标记。U-Boot 在运行 `bootm` 前就向主机回复 Fastboot OKAY，所以该回执只证明镜像接收。手动重启后确认回到原 v9，`boot_b`、`vendor_boot_b` 和 `dtbo_b` 的哈希与试启前一致，pstore 未留下这次主线启动记录。[第二段回执](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/stage2-fastboot-boot.log) · [启动见证日志](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/stage2-mainline-witness.log) · [v9 回退](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/v9-after-stage2-return.log) · [哈希和 pstore 回读](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/v9-after-stage2-pstore.log)

`build-abl-fastboot.sh --diagnose` 在 `bootm start` 后返回 USB Fastboot，`--diagnose-load` 还会解压和重定位，再完成 `bootm prep`。两个诊断模式均已在真机通过。后者把内核解压到 `0xa76400000`，把 initramfs 移到 `0xa6216d000`，并在最终设备树中读回一致的起止地址。最终设备树位于 `0xe87df000`。后续启动镜像带入上游 Marble 的时钟、供电、固件设备链接和 PCIe 参数，内核 panic 设为 10 秒后重启。[真机解析报告](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/stage1-no-jump-summary.log) · [真机解压与重定位报告](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/stage1-no-jump-load-console.log) · [带板级参数的第二段](../../../../work/marble-mainline/ram-boot/stage2-phone-5326-board-cmdline/stage2-uboot-boot-mainline.img)

第二次完整跳转使用显式的 Android 镜像缓冲地址和板级启动参数。手机仍未回传 Linux 启动见证。手动重启后的 USB SSH 验证表明手机恢复到 B 槽 v9，Lipstick 与 SSH 在线，三个启动分区的 SHA-256 与首轮前一致。原 v9 回读的 pstore 文件数为 0。[第二次试启日志](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/stage2-r2-run.log) · [回到 v9](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/v9-after-stage2-r2-return.log) · [哈希与 pstore](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/v9-after-stage2-r2-pstore.log)

FIT 变体在镜像头中显式声明 ARM64，内核加载和入口地址均为 `0xa76400000`。专用 U-Boot 只有在运行时为内核分配相同地址时才执行启动。FIT 内嵌精确的 7.2.8 Image、主线 Marble DTB 和 `.26` R2 见证归档，每个子镜像都有 SHA-256。启动参数写入 FIT 内的设备树，U-Boot 在交接前清理自身的 `bootargs` 变量。主机 `fastboot boot` 会自动转换裸 FIT，因此试验发送预先封装的 Android v4 传输镜像，U-Boot 从 `0x1000` 字节处读取内嵌 FIT。[FIT 引导器](../../../../work/marble-mainline/ram-boot/stage1-fit-r1/stage1-abl-fit.img) · [FIT 内核与 Sailfish 归档](../../../../work/marble-mainline/ram-boot/stage2-fit-phone-5326-r2/stage2-uboot-fit-mainline.itb) · [FIT 传输镜像](../../../../work/marble-mainline/ram-boot/stage2-fit-transport-v4-r2/stage2-fit-transport-v4.img)

真机收取了校验过的 FIT 传输镜像，主机没有二次封装。随后 U-Boot USB 设备消失，104 秒内没有回传主线内核、Sailfish 用户空间或 U-Boot 错误见证。本轮用户确认手机已手动回到 v9。Mac 在这次回退后尚未重新枚举 Redmi，因此最后一次 pstore 和分区哈希回读待完成。[FIT 真机试启](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/stage2-fit-transport-live.log)

### USB 注销后的交接对照

原 U-Boot Fastboot `boot` 在 USB 发送完成回调中调用 `bootm`。实测使用的 Qualcomm DWC3 gadget 驱动具备普通卸载函数，但未标记为 `bootm_final()` 会卸载的设备。`--post-usb` 使用同一份 Android v4 FIT 传输镜像，先执行 `fastboot stage`，再执行 `fastboot continue`。收到 `continue` 的完成回调后，U-Boot 让 USB 命令返回，释放 UDC 并注销 gadget，随后在外层命令里执行 `bootm`。临时环境中的完成标记、镜像长度 `0x1bec000` 和内核缓冲地址均满足时才进入交接。[Fastboot 完成回调](https://github.com/iLtanaka/u-boot-marble/blob/4e1c8502a39213eca383b11bdb716749c2953d76/drivers/usb/gadget/f_fastboot.c#L488-L497) · [USB 注销路径](https://github.com/iLtanaka/u-boot-marble/blob/4e1c8502a39213eca383b11bdb716749c2953d76/cmd/fastboot.c#L103-L126) · [ARM64 交接规范](https://docs.kernel.org/arch/arm64/booting.html)

专用第一阶段只在最终设备树确认 Marble 的 `0xb8000000` 简易帧缓冲和精确几何参数时显示标记。屏幕底部从左往右分别为橙色进入 `boot_jump_linux`、青色通过 `bootm_final`、紫红色通过 `cleanup_before_linux`、绿色将执行 ARM64 入口跳转。实际 `stage` 和 `continue` 都已得到 Fastboot OKAY。试机者观察到了底部色块，随后屏幕转黑，尚无最后一块颜色或 Linux 启动的证据。[专用 U-Boot 镜像](../../../../work/marble-mainline/ram-boot/stage1-post-usb-r1/stage1-abl-post-usb.img) · [真机对照记录](../../../../work/marble-halium/parity-v9/phone-mainline-post-usb-r1/trial.log)

随后用同一 U-Boot、同一 `stage`/`continue` 路径和相同物理入口地址运行 512 字节的 ARM64 探针。试机者观察到屏幕顶部三条彩带和约 20 秒后的自动重启。由此确认退出 USB 后，CPU 能执行到 U-Boot 传入的 ARM64 入口。这份探针没有执行 Linux 的初始化。QEMU 也验证了探针在 EL2h 时写入的像素、边界保护与 PSCI 重启。[入口试机记录](../../../../work/marble-halium/parity-v9/phone-mainline-entry-probe-r1/trial.log) · [屏幕与复位观察](../../../../work/marble-halium/parity-v9/phone-mainline-entry-probe-r1/physical-observation.log) · [探针 QEMU 核验](../../../../work/marble-mainline/handoff-witness/qemu-witness.log)

完整 Halium RAM 载荷使用实测候选的 7.2.8 BinderFS 内核，并把 USB 设备名从 v9 的 `a600000.dwc3` 修正到主线集成 DWC3 的 `a600000.usb`。诊断镜像在原 ARM64 `Image` 的有效内存范围之后加了一个不会改写启动参数寄存器的入口标记，顶端两条窄绿白色带出现后跳回原始 `primary_entry`。标记版内核已在 QEMU 使用 `.26` R2 小型 initramfs 到达 systemd PID 1。真机完整 R5 会经 ECM 下载 1,764,783,569 字节的校验归档，并在 RAM 中切根。[R5 运行说明](PHONE-HALIUM-STAGE.md) · [入口标记 QEMU 日志](../../../../work/marble-mainline/kernel-halium-binderfs-marked/qemu-smoke.log) · [完整试启镜像](../../../../work/marble-mainline/ram-boot/stage2-halium-marked-transport-r2/stage2-fit-transport-v4.img)

上述组合已在 Redmi 真机进入 Linux 7.2.8。USB ECM 重新枚举后读取到了内核日志，归档 SHA-256 核对通过，Sailfish 5.3.0.26 的 systemd 成为 PID 1。成功配置同时改变了 U-Boot 注销 USB 的时序、Linux initramfs 的 UDC 名称和内核入口见证。早期黑屏试次缺少独立的内核证据，现有对照确认 ARM64 入口可达，以及组合修正能恢复日志和启动。补回异构 AArch32 启动参数与只读原厂 ODM 后，真机 RAM 13 继续通过原厂 32 位自检、Android API 32 和两类 Binder 查询。完整 Android Framework 的 `sys.boot_completed` 仍未置位。 [真机交接日志](../../../../work/marble-halium/parity-v9/phone-mainline-halium-marked-r2/trial.log) · [真机内核日志](../../../../work/marble-halium/parity-v9/phone-mainline-halium-marked-r2/kernel.log) · [RAM 13 Android 探针](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/development-ssh-probe.log) · [功能对照](../halium/parity/README.md#主线-728-的实机验收状态)

## 主线 Halium 在 QEMU 的边界

同一 7.2.8 Image 在 QEMU 中启动了 Sailfish 5.3.0.26 的 systemd、Halium LXC 和配套 Android API 32 vendor 环境。容器内 `getprop` 回读 API 32，三个 Android 服务管理器在运行，`service list` 完成实际 Binder 事务并返回 10 项服务。独立 memfd 探针验证了跨进程共享映射和 `F_SEAL_FUTURE_WRITE`。当前 Image 缺少 v9 旧显示适配使用的 `/dev/ashmem`、Qualcomm KGSL 和 DMA heap，设备端图形路径需要独立验证。[Halium 真 vendor 与 Binder 日志](../../../../work/marble-halium/mainline-r5-qemu/mainline-7.2.8-halium-5.3.0.26-virtio-tcg-binder.log) · [内核设备与 memfd 探针](../../../../work/marble-halium/mainline-r5-qemu/kernel-only/boot.log)

独立构建的 BinderFS 候选启用了标准 system DMA-BUF heap，在 QEMU 中完成实际分配、映射与 CPU 同步。使用同一 `.26` Halium 磁盘内容复测时，静态 Binder 和 BinderFS 在等待服务启动后各列出相同的 13 项 Android 服务。[候选配置和验收记录](HALIUM-VALIDATION.md)

可另用 `halium-config` 解析 BinderFS 和标准 system DMA-BUF heap 的候选配置。[配置命令和验证范围](HALIUM-VALIDATION.md)
