# Marble 主线内核与 Halium 验证

[12 月 19 日整合验证](../../../../work/marble-mainline/integration-20261219/RESULT.md) · [最新 25 项与 80 项逐行结果](../../../../work/marble-mainline/integration-20261219/MATRIX.md) · [内存和温度实测](../../../../work/marble-mainline/integration-20261219/monitor/RESULT.md)

手机仍运行 7.2.8 和音频候选 11。生产根仅增量升级内存插件 0.1-2，待正常激活。hadk2 与 47 包组合通过离线脚本事务、真机临时根文件事务及 QEMU 的 LVM2 交接，未完成整机发布验收。下方原有记录保留各自历史口径。

[最新实机核查](../../../../work/marble-mainline/hadk-after11-20261218/RESULT.md)记录候选 11 上的内核差异、libhybris 依赖及未通过项。下方各轮记录保留当时的版本和验证范围。

当前为 std19 / viewfinder56.9.7 / GNSS56.10.1 / Camera.marble4 /
native-focus2 / native-camera-hal13 / battery56.2，运行 Linux7.2.8、Sailfish5.3.0.26、
Halium12.1 和 official LVM2。主摄连续/选点对焦、1×/4× 位置读回、原生电量/插电图标、
三镜头拍照、音视频及后台恢复已通过。有限待机把主摄回切的新流首帧等待从
1.758 秒降至 1.141 秒；退出应用后 CMOS 与马达均能休眠。
后摄额外 180° 预览修正、前摄镜像及原生 12 GB 保持。
[当前实测与已知边界](../../../../work/marble-mainline/release-official-lvm2-v5/FINAL-VERIFICATION-REPORT.md)。
最新组合未新增整机冷启凭证；实体深睡手指唤醒、卫星定位和红外仍以报告边界为准。

以下为早期 QEMU 与各 R 轮次记录，其历史内核哈希和当时的阻塞项不代表当前版本。

后置预览方向已按用户反馈追加 180°；当前版修正记录见最新验证入口。此前 std18 的两次整机重启证据保留为上一基线，本轮采用相机重新启动验证。

## 早期验证记录（历史）

验证对象为已打包的 Linux 7.2.8 Marble 内核、Sailfish OS 5.3.0.26 AArch64，以及原厂 MIUI API32 Vendor 和 Droidian Halium 12.1 系统镜像。在无真机、无物理磁盘的 QEMU `virt` 中运行。内核 `Image` 的 SHA-256 为 `6f437370676472a3f5d49188ab04618915d6d0d03338e84a91e1a43105d61452`。

## 内核与用户空间结果

- 小型独立 initramfs 在该内核上读到了 `/dev/binder`、`/dev/hwbinder` 和 `/dev/vndbinder` 三个静态字符设备。`/dev/ashmem` 不存在。`memfd-fmq-probe.c` 验证了两个进程共享同一 memfd 的读写和 `F_SEAL_FUTURE_WRITE`。这项测试针对 FMQ 的共享内存前置条件。
- 原 R5 的 5.3.0.26 测试根加入同一内核的 `overlay.ko` 和 `erofs.ko`。QEMU TCG 使用该根的 virtio 磁盘副本，验证了 Sailfish systemd PID 1、只读挂载原厂 Vendor、LXC Android init 和 `getprop ro.build.version.sdk=32`。三个 Android 服务管理器已运行，`service list` 通过实际 Binder 事务返回 10 项服务。[Binder 事务日志](../../../../work/marble-halium/mainline-r5-qemu/mainline-7.2.8-halium-5.3.0.26-virtio-tcg-binder.log)
- 当前内核内建 Binder IPC，但关闭了 BinderFS。默认名称配置创建三个静态节点，这些节点可供单一专用 Android 容器使用。若要按容器单独分配 Binder 上下文，可启用 `CONFIG_ANDROID_BINDERFS=y`，并让启动脚本挂载 BinderFS、使用该挂载中的设备节点。已打包的 `overlay` 与 `erofs` 为模块，需要在 Halium 服务启动前加载，或在专用内核配置中改为内建。

## 可选内核配置

在 Linux 构建机上运行以下命令，读取已固定的 pmaports 配方，核对源文件与补丁的哈希，并执行 `olddefconfig`。结果目录包含解析后的 `.config`、来源记录和 SHA-256 校验清单。`halium-build` 使用同一配置生成独立候选内核，常规 `build` 仍使用原配方。

```bash
platforms/xiaomi/marble-sailfish/mainline/build-kernel.sh halium-config \
  work/marble-mainline/inputs/pmaports \
  work/marble-mainline/inputs/linux-7.2.8.tar.xz work/marble-mainline/halium-config
```

同一套 Linux 7.2.8 源码与板级补丁已通过 `olddefconfig`，并构建出新的 AArch64 `Image` 和 1,355 个配套模块。结果保留 `CONFIG_ANDROID_BINDER_IPC=y` 和 `binder,hwbinder,vndbinder`，启用 `CONFIG_ANDROID_BINDERFS=y`、`CONFIG_DMABUF_HEAPS=y` 和 `CONFIG_DMABUF_HEAPS_SYSTEM=y`。新内核在 QEMU 中实际挂载 BinderFS、核对四个字符设备，并通过 `/dev/dma_heap/system` 分配 4 KiB、映射缓冲区、同步 CPU 访问与读回数据。原厂图形库接入仍待实机验证。[配置解析日志](../../../../work/marble-halium/mainline-r5-qemu/halium-kconfig-olddefconfig.log) · [候选内核和模块归档](../../../../work/marble-mainline/kernel-halium-binderfs/marble-mainline-7.2.8-halium-binderfs-aarch64.tar.zst) · [QEMU 内核接口验证](../../../../work/marble-mainline/halium-kernel-runtime-probe/candidate-config.log)

原配方已内建 TEE 和 OP-TEE。打开 DMA-BUF heaps 后，Kconfig 自动启用 `TEE_DMABUF_HEAPS` 和 `OPTEE_STATIC_PROTMEM_POOL`。这些上游选项没有独立的配置开关，也没有提供 Qualcomm 厂商 heap 接口。

使用各自内核的 `overlay` 和 `erofs` 模块，对同一 `.26` Halium 磁盘内容比较了静态 Binder 和 BinderFS。两次均验证真实 API 32 容器的 `service list`，并在首次查询后三秒再次取样。第二次查询列出的 13 项服务名称完全一致。初次查询的计数受服务启动时序影响，此处以稳定样本中的服务名称为证据。[静态 Binder 样本](../../../../work/marble-mainline/halium-kernel-runtime-probe/static-container/boot-with-names.log) · [BinderFS 样本](../../../../work/marble-mainline/halium-kernel-runtime-probe/binderfs-container/boot-with-names.log)

## API32 厂商接口的边界

Android 12.1 的 `libcutils` 会在一套条件满足时选择 memfd，包括数字 VNDK 版本不低于 29、启动进程读取到 `sys.use_memfd=true`、内核支持 `memfd_create()` 与 `F_SEAL_FUTURE_WRITE`。探测结果会被进程缓存，因此需要在相关进程启动前设置属性。直接对旧 ashmem 文件描述符发 ioctl 的闭源程序仍需要单独验证。 [Android 12.1 libcutils](https://github.com/aosp-mirror/platform_system_core/blob/android-12.1.0_r27/libcutils/ashmem-dev.cpp) · [主线移除 ashmem](https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/commit/?id=721412ed3d819e767cac2b06646bf03aa158aaec)

最初的主线 Image 内建 `DRM_MSM`。后续 Halium 候选加入 BinderFS 和非安全 system DMA heap。原厂 HWC2、Gralloc 和 Adreno 库还需要 `/dev/kgsl-3d0`、厂商 heap 名称以及 Qualcomm 显示属性。经 ABI 校验的 v9 5.10 内核模块继续服务于该版内核。

## 2026-12-11 真机 R21 与 R22

设备为 Redmi Note 12 Turbo（`marble`）。R22 以 Linux 7.2.8 和 Sailfish OS 5.3.0.26 从 RAM 启动，运行 Halium 12.1 / Android API 32 和原厂 Vendor、ODM。原版 ARM32 自检与系统及厂商 Binder 查询通过。实体试验采用同一启动 ID `4b7eb04b-f998-4c97-9bcd-495a83ebd82f`。[启动和 B 槽读回](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729-launch.log)

| 范围 | 真机结果 | 待验收 |
| --- | --- | --- |
| 显示 | KGSL 打开设备后通过 ioctl 回读 `0x07030002`、MMU 和 2 MiB GMEM。厂商 EGL 的 pbuffer 返回 `255,64,128,255`，Gralloc 分配的 64×64 RGBA 缓冲回读 `114477ff`。 | 将厂商库查询的 DRM 名称临时对应到 `msm-kms` 后，Composer 进入实际 KMS 资源和属性枚举。它随后在 `DRMPlane::GetTypeInfo` 因缺少厂商 `capabilities` 属性崩溃，实测八个 plane 均提供上游 `IN_FORMATS`，均缺少厂商属性。内屏出帧和触控闭环待验收。 [KGSL](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/gpu-live.log) · [EGL 和崩溃栈](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/graphics-live.log) · [DRM 属性](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/drm-plane-properties.log) |
| Wi‑Fi | 原厂 `IWifi` 启停成功，返回一个芯片。按芯片声明选择 STA 模式 3 后成功建立 `wlan0`。内核兼容入口将原厂 `/dev/wlan` 的 ON/OFF 请求交给同一命名空间里的实体 ath11k 网卡。 | 原厂 supplicant 尚未提供可用的扫描控制套接字，GSCAN、DFS 和日志扩展也有错误。实际扫描、关联、DHCP、DNS、数据往返及重连待验收。 [厂商 HIDL 和 STA](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/wlan-hal-sta-verified.log) · [扫描诊断](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/wlan-hal-live.log) |
| USB | 原厂 USB 1.2 HAL 通过 HIDL 回调读取物理 `port0`，角色为设备和受电端。ADSP 的 charger PD 服务使主线 UCSI 提供端口，试验期间 ECM 控制会话保持可用。 | USB 模式切换、MTP/ADB、接拔重连待验收。 [Type‑C 驱动证据](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/typec-adsp-modules-live.log) · [USB HIDL](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/usb-live.log) |
| 存储 | 通过物理 UFS 只读挂载 ext4 userdata，识别原 v9 根和容量后卸载。 | 持久安装及跨重启读写待验收。 [UFS 探针](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/ufs-read.log) |

KGSL 使用 Qualcomm 源码的固定提交 `9ae39989ab1fe8e2bbcbd5245a0dc1e353e72473`。用同一次 7.2.8 Kbuild 的源码和输出运行 `kgsl-7.2.8/build-module.sh`。用 `kgsl-7.2.8/prepare-dtb.sh` 从已验收的 Marble DTB 生成设备树，再将 `msm.skip_gpu=1 msm.separate_gpu_kms=1` 加到 RAM FIT 的启动参数。设备树保留原厂七个 GPU 频点及对应带宽，使用原厂签名 ZAP 固件。R21 在同一次启动中换装已探测过硬件的 KGSL 时触发内核错误，正常重启被设备探测阻塞。该轮停止 Android、核对镜像和 B 槽哈希后执行紧急重启。R22 冷启动后单次插入模块。[KGSL 重建日志](../../../../work/marble-mainline/strict-halium/kgsl-rebuild-validation.log) · [R21 内核错误](../../../../work/marble-mainline/strict-halium/r21-physical-20261211T042735/kgsl-zap-fault.log) · [回到 v9 的读回](../../../../work/marble-mainline/strict-halium/r21-physical-20261211T042735/v9-post-r21-verified.log)

USB 试验在 RAM 中给原厂服务使用独立的 init 名称，避免完整 Halium GSI 中跨 Treble 边界的同名占位项。厂商服务通过原 HIDL 实例注册。QEMU 用同一探针收到了零端口回调，物理角色结果以真机记录为准。[QEMU 回调和清理](../../../../work/marble-mainline/strict-halium/usb-hal-qemu/usb-trial-v2.log)

R22 停止 Android 后校验了三份 Android 镜像，重启前后读取的三份 B 槽分区哈希一致。新启动 ID `9bc33692-0528-4dbe-96f1-e4465f738e22` 对应原 v9 的 Sailfish OS 5.3.0.22，Lipstick 在线。随后对原 v9 做只读 DRM 属性查询，16 个 plane 都返回厂商 `capabilities` blob。R22 的八个物理 plane 均缺该属性，厂商二进制的崩溃指令对应这一属性查找后的空指针读取。[原 v9 核验](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/v9-post-r22-verified.log) · [v9 属性](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/v9-drm-capabilities.log) · [崩溃符号](../../../../work/marble-mainline/strict-halium/r22-physical-20261211T044729/composer-msm-kms-symbols.log) · [Qualcomm 平面能力属性实现](https://android.googlesource.com/kernel/msm/+/b2bdf7dc770c6ba56ade139450ee61912f241b5f/drivers/gpu/drm/msm/sde/sde_plane.c)

Wi‑Fi 的厂商 Binder 探针为 `halium/peripherals/probe-hidl-wifi.c`，支持以 `--sta` 验证芯片模式和接口建立。USB 的内核准备和厂商查询分别由 `mainline/phone-core-typec.sh` 和 `halium/peripherals/probe-phone-usb-hidl.sh` 执行。前者在已核验的 RAM boot 中加载签名 ADSP 固件和主线模块，后者通过原厂服务回调读取角色。

## R23 原厂 Composer 诊断

R23 的独立 RAM 启动保留原厂 Composer 和显示库。内核用 `msm.marble_sde_compat=1` 启用 Marble 的 SDE 兼容路径，使用 `msm_drm` 名称，并从主线 DPU 的实际格式、修饰符和管线限制生成八个 plane 的只读 `capabilities` 属性。同一 7.2.8 构建的 15,736 个内核导出符号与 R22 的比较结果一致。[内核编译](../../../../work/marble-mainline/strict-halium/r23-kernel-build.log) · [导出符号核验](../../../../work/marble-mainline/strict-halium/r23-exported-symbols.log) · [控制接口和 Android 启动](../../../../work/marble-mainline/strict-halium/r23-physical-20261211T052319-launch.log)

真机回读八个属性，原厂 Composer 枚举到这些显示平面，原厂 EGL 与 Gralloc 再次通过。随后厂商显示库把混合级数、带宽和显示时钟读成零，资源分配器初始化失败。Composer 在尝试创建主屏时解引用了空的显示核心接口。对同一主线 KMS 直接枚举确认两个 CRTC 均缺厂商 `capabilities`，DSI 连接器也缺厂商属性。后续 CRTC 兼容层需要复验具体字段和原厂显示分配器行为。[真机图形日志](../../../../work/marble-mainline/strict-halium/r23-physical-20261211T052319/graphics-live.log) · [CRTC 和连接器属性](../../../../work/marble-mainline/strict-halium/r23-physical-20261211T052319/drm-mode-properties.log) · [厂商 CRTC 属性解析参考](https://android.googlesource.com/platform/hardware/qcom/sm7250/display/+/refs/heads/android11-qpr1-c-release/sde-drm/drm_crtc.cpp)

R23 再次验证了厂商 USB HAL 回报物理端口角色、UFS ext4 只读挂载和 Wi‑Fi 厂商 HAL 建立 `wlan0`。扫描控制套接字和联网仍待验收。受控停止核对了三份 Android 镜像和重启前的 B 槽哈希。[USB](../../../../work/marble-mainline/strict-halium/r23-physical-20261211T052319/usb-live.log) · [UFS](../../../../work/marble-mainline/strict-halium/r23-physical-20261211T052319/ufs-read.log) · [Wi‑Fi](../../../../work/marble-mainline/strict-halium/r23-physical-20261211T052319/wlan-hal-live.log) · [受控退出](../../../../work/marble-mainline/strict-halium/r23-physical-20261211T052319/ram-return.log)

R23 重启后恢复 USB 连接，回读原 v9 的新启动 ID `b6650ccf-0719-4b47-b7ce-d2356fe0200c`、Lipstick 和 B 槽哈希。两个 CRTC 都暴露厂商属性，硬件版本为无符号十进制 `2147811328`，混合级数为 11，带宽以字节每秒呈现，原厂内屏连接器还提供显示角色和各刷新率的模式属性。[v9 回读和 CRTC](../../../../work/marble-mainline/strict-halium/r23-physical-20261211T052319/v9-post-r23-and-drm.log) · [内屏模式字段](../../../../work/marble-mainline/strict-halium/r23-physical-20261211T052319/v9-drm-display-detail.log)

R24 加入 CRTC 的只读 `capabilities` blob，输出主线实际读取的硬件版本和内核驱动使用的混合级数、带宽及时钟，按真机 v9 的格式生成无符号版本及 QSEED3 Lite 字段。新版内核、模块符号和 48 MiB 临时启动包已在主机校验。普通 QEMU `virt` 设备关闭 Marble 专用属性，并能读取三个 BinderFS 节点和 system DMA heap。[R24 FIT 校验](../../../../work/marble-mainline/strict-halium/ram24v2-build.log) · [QEMU 启动](../../../../work/marble-mainline/strict-halium/r24-qemu/v2-boot.log)

R24 真机确认两个 CRTC 的属性被厂商 Composer 读取，报告 11 级混合、13.6/18.2 GB/s 带宽和 500 MHz 时钟。原厂 EGL、Gralloc、Wi‑Fi STA、USB 端口角色和 UFS 只读检查再次通过。Composer 仍在选择管线分配器时失败，然后未能创建显示核心。受控退出后，用新的 v9 启动 ID `2de76560-6f65-46ab-83ef-b4850aa9ee01` 读回原系统和 B 槽三份哈希。[厂商显示日志](../../../../work/marble-mainline/strict-halium/r24-physical-20261211T054510/graphics-live.log) · [USB](../../../../work/marble-mainline/strict-halium/r24-physical-20261211T054510/usb-live.log) · [Wi‑Fi](../../../../work/marble-mainline/strict-halium/r24-physical-20261211T054510/wlan-hal-live.log) · [UFS](../../../../work/marble-mainline/strict-halium/r24-physical-20261211T054510/ufs-read.log) · [v9 回退核验](../../../../work/marble-mainline/strict-halium/r24-physical-20261211T054510/v9-after-return.log)

R25 在实际检测到支持 Smart DMA 的 Marble 管线和显示核心版本 `0x80050000` 时，向原厂分配器提供与 v9 相同的 `smart_dma_v2p5` 字段。属性保留现有物理 plane 和主线原子检查。新内核、符号和 RAM 启动包已通过主机校验。[R25 内核编译](../../../../work/marble-mainline/strict-halium/r25-kernel-build.log) · [厂商分配器选择条件](../../../../work/marble-mainline/strict-halium/vendor-pipealloc-dispatch.log) · [QEMU 非 Marble 配置](../../../../work/marble-mainline/strict-halium/ram25/qemu-negative-profile.log)

R25 真机上的原厂管线分配器启用了 Smart DMA，注册了六条可用管线，并成功创建显示核心。随后 Composer 报告主屏类型无效并中止。主线 DRM 实测 DSI 连接器已经连接，提供一项 1080×2400、120 Hz 模式，但连接器属性中缺少原厂用于选定主屏的 `display type=primary`。R26 给真实 DSI 连接器发布主屏角色和实际 video/command 模式。[厂商资源分配和主屏错误](../../../../work/marble-mainline/strict-halium/r25-physical-20261211T055839/graphics-live.log) · [主线 DSI 状态和模式](../../../../work/marble-mainline/strict-halium/r25-physical-20261211T055839/drm-mode-detail.log) · [厂商内屏属性解析](https://android.googlesource.com/platform/hardware/qcom/sm7250/display/+/887bed41/sde-drm/drm_connector.cpp)

R26 真机确认原厂 Composer 将 DSI 连接器识别为主屏，创建 `DisplayBase` 并启动提交线程。原厂 EGL 和 Gralloc 回读再次通过。Composer 随后在 `HWDeviceDRM::InitializeConfigs()` 访问空的模式属性数组，故障指令位于原厂 `libsdmcore.so` 的 `0xabda8`。原 v9 在对应 DSI 连接器上随 DRM 模式发布独立的 `mode_properties`。R26 受控退出后，从新启动的 v9 回读 Lipstick 状态及 B 槽三份启动分区的原始哈希。[原厂 Composer 日志](../../../../work/marble-mainline/strict-halium/r26-physical-20261211T060645/graphics-live.log) · [故障符号与指令](../../../../work/marble-mainline/strict-halium/r26-physical-20261211T060645/composer-initialize-configs-symbol.log) · [原 v9 回读](../../../../work/marble-mainline/strict-halium/r26-physical-20261211T060645/v9-after-return.log) · [厂商模式属性实现](https://android.googlesource.com/kernel/msm-extra/display-drivers/+/e7ab2aa8bd2f6f27b311ccada3722d20dee4bcef/msm/sde/sde_connector.c#2181)

## R27 原厂 Halium 真机出帧

Linux 7.2.8、Sailfish OS 5.3.0.26、Halium 12.1 和 Android API 32 在真机 RAM 启动 `9c2b12e4-674d-474d-8d06-a848938c757e` 上运行。Marble DSI 的 `mode_properties` 来自主线实际导出的单一 1080×2400、120 Hz 时序和一条开启 DSC 的 DSI 链路。原厂 Composer 2.4 注册，HWC2 回调报告主屏，刷新周期为 8,333,333 ns。Adreno EGL pbuffer 和 Gralloc 回读通过。[内核和启动](../../../../work/marble-mainline/strict-halium/r27-physical-20261211T062021-launch.log) · [模式属性补丁](dpu-sde-7.2.8/0005-marble-describe-the-fixed-dsi-mode-to-sde.patch) · [原厂 HWC2 回调](../../../../work/marble-mainline/strict-halium/r27-physical-20261211T062021/graphics-hwc-proven.log)

内屏首帧受阻于原厂 SDE 库。它在可选 DPPS 后处理属性缺失时得到 `EINVAL`，错误路径一直重试同一条目。对经过哈希核验的 RAM 私有 `libsdedrm.so` 复制件修正错误分支后，原厂 Composer 持续提交成功的 DRM 原子事务。DSI 从启动缓冲 `109/XR24` 切换到厂商合成的 `110/AB24`。原版 Lipstick 截图显示 1080×2400 的首次安全码设置界面。启动脚本使用实际 Goodix 节点、`sys.use_memfd` 和可用的 VT7。普通桌面操作、真实手指触控及可选后处理仍待复测。[错误路径指令](../../../../work/marble-mainline/strict-halium/vendor-dpps-commit-assembly.log) · [私有库复制件构建器](../halium/graphics/prepare-marble-sde-dpps-loop-fix.py) · [真机提交和退出](../../../../work/marble-mainline/strict-halium/r27-physical-20261211T062021/graphics-live.log) · [Lipstick 截图](../../../../work/marble-mainline/strict-halium/r27-physical-20261211T062021/halium-lipstick-screen.png)

同一启动 ID 的原厂 `IWifi` 创建 STA，Android `wifinl80211` Binder 服务收到真实扫描回调并返回 11 个 BSS。原厂 USB 1.2 HAL 通过 HIDL 回调将物理 `port0` 报为设备和受电端，ECM 继续承载控制会话。UFS ext4 `userdata` 只读挂载识别原 v9 后成功卸载。[无线扫描](../../../../work/marble-mainline/strict-halium/r27-physical-20261211T062021/wlan-hal-scan-proven.log) · [USB HAL](../../../../work/marble-mainline/strict-halium/r27-physical-20261211T062021/usb-live.log) · [UFS 回读](../../../../work/marble-mainline/strict-halium/r27-physical-20261211T062021/ufs-read.log)

获用户授权后，探针在手机 RAM 内向原厂 supplicant 1.4 加载 v9 已保存的 WPA 配置。真机完成关联，取得 DHCP 租约并收到 DNS 应答。该次 HTTPS 验证失败，公网传输待复验。R27 看门狗结束会话后，Mac 重新枚举了原 v9。新启动 ID 为 `5917fc02-1c4e-4e05-8f88-e07108d1fcf6`，Lipstick 正常运行，B 槽启动分区哈希再次一致。[关联、DHCP 与 DNS](../../../../work/marble-mainline/strict-halium/r27-physical-20261211T062021/wlan-hal-live.log) · [原 v9 回读](../../../../work/marble-mainline/strict-halium/r27-physical-20261211T062021/v9-after-return.log)

## R28 联网和 R29 持久启动源

R28 用同一主线 Image 冷启动。原厂 Wi‑Fi HAL 和 supplicant 完成关联、DHCP、DNS、网关回包和公网 HTTP 200。初始系统时间落后导致证书校验失败。用 Mac 校准本次 RAM 系统时钟后，标准 curl 在 `wlan0` 上完成证书校验并收到 HTTPS 200、577 字节。回归退出时把物理 Wi‑Fi 的 wiphy 按数字索引归还宿主命名空间，复核接口和 USB ECM，清理退出为 0。R28 控制退出后读回 v9，B 槽启动分区哈希一致。[HTTPS 和网络清理](../../../../work/marble-mainline/strict-halium/r28-physical-20261211T065042/wlan-hal-live.log) · [时钟验证](../../../../work/marble-mainline/strict-halium/r28-physical-20261211T065042/halium-clock-and-wlan-recovery.log) · [v9 回读](../../../../work/marble-mainline/strict-halium/r28-physical-20261211T065042/v9-after-return.log)

原版 Qt evdevtouch 插件与同版本 mtdev 补齐后，Lipstick 打开实体 `/dev/input/event2`，识别 Goodix Berlin 的多点触控协议和坐标范围。R28 在安全码设置屏幕上注入的触控未产生可见变化。R29 的实体手指观察窗口内未采到按下事件，触控闭环仍待实测。[原版 Qt 输入日志](../../../../work/marble-mainline/strict-halium/r28-physical-20261211T065042/halium-touch-qt-event-diagnostic.log) · [R29 显示和输入观察](../../../../work/marble-mainline/strict-halium/r29-physical-20261211T071915/graphics-touch-live.log)

`build-kernel.sh halium-sde-build` 从已固定的 pmaports 和 Linux 7.2.8 重建 DPU/SDE 补丁、Image、DTB 和模块，输出可校验清单。`build-phone-halium-initramfs.sh --staged-archive` 使用预先校验的 `/var/lib/marble-halium-stage/5.3.0.26/` 归档。R29 在启动时以 `ro,noload` 挂载物理 `userdata`，回读 2,080,683,864 字节的完整归档，校验 SHA-256，卸载 UFS 后切根到 RAM 用户态。主机关闭归档服务器，实机仍启动 Sailfish PID 1，并通过原厂 Android API 32、AArch32 执行和 BinderFS。B 槽三份分区哈希一致。[干净内核构建](../../../../work/marble-mainline/strict-halium/clean-sde-full-build.log) · [归档写入核验](../../../../work/marble-mainline/strict-halium/r28-physical-20261211T065042/v9-staged-userland.log) · [真机从 UFS 启动](../../../../work/marble-mainline/strict-halium/r29-physical-20261211T071915-launch.log) · [归档服务状态](../../../../work/marble-mainline/strict-halium/r29-physical-20261211T071915/archive-server.log)

QEMU Cortex‑A72 TCG 从同样的只读 ext4 `userdata` 布局启动 Android API 32，并完成镜像哈希和挂载回退。R29 同一真机 Linux 在已保留的 UFS 目录内写入独立测试标记，再卸载和只读重新挂载核验。此阶段通过临时 FIT 启动，用户会话运行在 RAM 根中。[QEMU staged 回退见证](../../../../work/marble-mainline/strict-halium/staged-storage-qemu/tcg-halium.log) · [真机 UFS 写入和复读](../../../../work/marble-mainline/strict-halium/r29-physical-20261211T071915/ufs-staged-state.log)

R29 的原厂 Audio HAL 在 Android 的同名占位服务冲突解决后注册了 `android.hardware.audio@7.0::IDevicesFactory/default`。服务在首次试验中退出，后一次查询期间可访问。主线 ALSA 尚未注册声卡，延迟探测指向 `WCD Capture: codec dai not found`，播音和录音待验收。R29 已通过 Android 三份镜像的退出校验并重启，v9 下的标记读回仍待 Mac 重新识别手机 USB。[原厂 Audio HAL 和 WCD 诊断](../../../../work/marble-mainline/strict-halium/r29-physical-20261211T071915/halium-audio-detail.log) · [R29 退出校验](../../../../work/marble-mainline/strict-halium/r29-physical-20261211T071915/ram-return.log)

## R31 可写根候选

QEMU Cortex‑A72 TCG 连续两次从独立 ext4 根启动 Sailfish OS 5.3.0.26，均通过原厂 Android API 32 和 BinderFS。第二次冷启动读回第一次的文件及 SHA‑256。关机流程在验证 Android 镜像后切到 RAM，卸载独立根及其外层 `userdata`。离线读取两个 ext4 超级块均为干净状态，外层测试文件内容保持一致。缺少根映像时，启动器在切根前卸载外层文件系统和重启。[持久化读回](../../../../work/marble-mainline/strict-halium/persistent-root-qemu/exitrd-v2-2-marker.log) · [关机日志](../../../../work/marble-mainline/strict-halium/persistent-root-qemu/exitrd-v2-2-shutdown.log) · [磁盘检查](../../../../work/marble-mainline/strict-halium/persistent-root-qemu/filesystem-clean.log) · [缺少映像的对照](../../../../work/marble-mainline/strict-halium/persistent-root-qemu/exitrd-absent-sidecar.log)

R31 临时 FIT 使用 R29 真机验证过的 Linux 7.2.8 Image 和 DTB，传输包与启动包的哈希检查均通过。独立根映像保存在构建机，真机尚待 USB 重连后试启。[可写根构建和验证](PHONE-HALIUM-STAGE.md#独立可写根文件系统) · [R31 归档核对](../../../../work/marble-mainline/strict-halium/ram31-sidecar-exitrd/build.log)

### R31 Halium 图形会话入口

R31 根带有原版 Lipstick、libhybris 和 Qt HWComposer。补齐的官方 evdev 与 mtdev RPM 和 R29 真机验证过的插件字节一致。图形会话包使用当前启动的 Android PID 核对 Gralloc 回读、Adreno EGL 与 HWC2 模式，并为发现的实体 Goodix 节点配置 stock Qt。会话覆盖配置位于 `/run`，正常登录由 Sailfish 的用户服务启动。[Qt 和 mtdev 校验](../../../../work/marble-mainline/strict-halium/r31-hwc2-session/qt-input-rpm-closure.log) · [会话包依赖](../../../../work/marble-mainline/strict-halium/r31-hwc2-session/session-package-overlay.log)

QEMU 在独立根的写时复制测试映像上安装了 `adaptation-marble-halium-hwc2-session-0.1-1.aarch64`。第二次冷启动自动调度图形单位，虚拟设备触发 Marble 硬件检查，原厂 Android API 32 服务仍处于活动状态。两次退出均干净卸载独立根和外层 `userdata`。KGSL 和 ADSP 的实体准备脚本现可识别 R31 的独立 ext4 根，固件写入限于该根的对应挂载。完整驱动准备、桌面出帧及实体触控仍待 R31 真机验收。[会话包冷启动](../../../../work/marble-mainline/strict-halium/r31-hwc2-session/hwc2-session-cold-boot.log)

### R31 厂商图形准备

0.1-2 会话包增加了开机准备单元。R31 独立根中的本机资产目录为 `/var/lib/marble-halium/hwc2/assets/`。准备单元在 Android 容器启动前校验 R29 已验证的 KGSL 模块、签名固件、evdev 和 `libsdedrm.so` 复制件，按实体 DSI、KGSL 和 DMA heap 建立本次启动的 LXC 设备映射。它用临时挂载交给 Android 启动器，并保留底层配置文件的内容。硬件准备完成后，图形会话单元设置并读回 memfd，再验证原厂分配器和 Composer。

隔离挂载回归验证了配置覆盖拒绝与回退。释放程序只卸载本次建立的配置层，保留原有运行时绑定和独立根中的原文件。受损的模块在资产校验阶段被拒绝，构建目录未发布。[资产与 RPM 校验](../../../../work/marble-mainline/strict-halium/r31-hwc2-hardware/build-and-assets.log) · [配置回退](../../../../work/marble-mainline/strict-halium/r31-hwc2-hardware/lxc-config-release-fixture.log) · [资产拒绝回归](../../../../work/marble-mainline/strict-halium/r31-hwc2-hardware/hardware-assets-negative.log)

QEMU 在独立根的写时复制映像中安装 0.1-2 和完整资产。第二次冷启动的 systemd 时间戳确认准备单元先于 Android 容器启动。虚拟设备触发 Marble 实体硬件检查，Android API 32 仍正常启动，原配置保持可用。该回归覆盖启动次序和硬件检查，R31 内屏出帧与实体触控留待真机。[安装与两次冷启动](../../../../work/marble-mainline/strict-halium/r31-hwc2-hardware/hwc2-prepare-cold-boot.log)

## R34 同次构建的 KGSL 和实体显示启动包

R34 在同一 Linux 7.2.8 构建树中生成 Image、KGSL 和 evdev，核对原厂显示资产，再把 Adreno 730 的设备树节点装入真机 FIT。严格预检从传输镜像回读内核与设备树，核对内核哈希、GPU `0x07030002`、签名固件名 `a730_zap.mdt` 和七档频率。六个 WLAN 模块与已验证的 R32 模块逐字节相同。[内核构建](../../../../work/marble-mainline/strict-halium/r34-hwc2/kernel-and-kgsl-build.log) · [启动包校验](../../../../work/marble-mainline/strict-halium/r34-hwc2/package-host.log)

QEMU 第一次冷启动安装 `0.1-3` HWC2 和 Qt 输入插件，成功加载配套 KGSL 与 evdev。第二次冷启动核对图形准备先于 LXC，虚拟硬件检查拒绝开启实体图形和 Goodix 观察。两次均启动原厂 Android API 32，核对关机回退并干净卸载独立根和外层 `userdata`。实体启动包和 6 GiB 根映像的预检已通过，内屏显示与物理触控仍待真机。[两次冷启动结果](../../../../work/marble-mainline/strict-halium/r34-hwc2/test-cold/cold-boot.log) · [真机预检](../../../../work/marble-mainline/strict-halium/r34-hwc2/physical-launcher-check.log)

R34 整包安装首次通过后，冷启动揭示了两项问题。原版 `quota@home` 使用 `vfsv0`，R34 未编入对应的内核格式。另一次启动中 API 32 已回读，Binder 管理器仍未完成启动，旧见证过早退出。R35 构建纳入 `CONFIG_QFMT_V2=y`，见证在固定期限内轮询三个管理器与实际 Binder 查询。[家目录配额诊断](../../../../work/marble-mainline/strict-halium/r34-hwc2/test-core-v2/boot-1-core.log) · [慢启动见证](../../../../work/marble-mainline/strict-halium/r34-hwc2/test-core-v2/boot-2-halium-sample.log)

## R35 独立根冷启动和原版家目录配额

R35 保留同一主线和 Halium 用户态。配额格式和选中的配额树是内核配置的两处差异。完整内核及模块树已归档，KGSL 使用同次构建，六个 WLAN 模块与 R32 校验值一致。真机预检核对 FIT、设备树和 6 GiB 独立根，随后回读初始根内嵌的 Binder 见证并核对 SHA‑256。[完整内核归档](../../../../work/marble-mainline/strict-halium/r35-home-quota/marble-mainline-7.2.8-sde-kgsl-quota-aarch64.tar.zst.sha256) · [真机包预检](../../../../work/marble-mainline/strict-halium/r35-home-quota/physical-launcher-check.log) · [见证回读](../../../../work/marble-mainline/strict-halium/r35-home-quota/physical-embedded-witness.log)

同一 QEMU 独立根的两次冷启动都通过原厂 Android API 32 和实际 BinderFS 服务查询。第一次创建 `/home` 卷、写入根和家目录标记并安装显示、WLAN、MTP 组件。第二次回读同一卷和两个标记，`quota@home` 退出状态为 0，`quotaon` 确认实际挂载的 `/home` 启用用户配额。两次运行均完成 Android 回退核对，卸载独立根和外层 `userdata`。写时复制镜像结构检查通过。[两次冷启动](../../../../work/marble-mainline/strict-halium/r35-home-quota/test-core/cold-boot.log) · [磁盘镜像检查](../../../../work/marble-mainline/strict-halium/r35-home-quota/test-core/disk-image-check.log)

第三次 QEMU 启动使用同一套已安装组件和带配额的家目录。原版 `usb-moded` 和 Buteo 完成 MTP 上传、下载、SHA‑256 比对及删除。窗口到期和模拟 daemon 启动失败后均重连 ECM 并读回同一 boot ID。原版 ConnMan 随后通过虚拟链路完成实际 DHCP、续租、DNS 切换、释放与重绑，验证 Android 命名空间中的 NAT 计数和 Sailfish 应用 HTTP 请求，保留调试路由。第三次退出也核对了 Android 镜像并卸载家目录、独立根和外层 `userdata`。[USB 回归](../../../../work/marble-mainline/strict-halium/r35-home-quota/test-usb-wlan/stock-mtp-lifecycle.log) · [ConnMan 回归](../../../../work/marble-mainline/strict-halium/r35-home-quota/test-usb-wlan/wlan-lifecycle.log) · [关机见证](../../../../work/marble-mainline/strict-halium/r35-home-quota/test-usb-wlan/combined.log)

### 2026-12-11 R35 真机启动、存储与 WLAN

Redmi 重新接入后，V9 5.3.0.22 的新启动 ID、Lipstick 和三个 B 槽分区哈希均已核对。R29 写下的 UFS 标记跨重启读回，6 GiB 独立根经过整包 SHA‑256 验证。R35 两次用同一独立根启动。实体 AArch32 自检、原厂 Android API 32 和 BinderFS 通过。第一次写入的根标记与 `/home` 标记在第二次读回，原版 `quota@home` 已启用实际 `/home` 上的用户配额。只支持 tmpfs 的 B 槽验证脚本现也核对独立 ext4 根和本次启动的卷身份。[V9 与 R29 标记](../../../../work/marble-mainline/strict-halium/r35-physical-20261211T131353.uyhyVY/r29-marker.log) · [第二次启动](../../../../work/marble-mainline/strict-halium/r35-physical-20261211T132132.Tt9Yc0/boot-launch.log) · [独立根状态](../../../../work/marble-mainline/strict-halium/r35-physical-20261211T132132.Tt9Yc0/root-state-readback.log) · [家目录配额](../../../../work/marble-mainline/strict-halium/r35-physical-20261211T132132.Tt9Yc0/home-state-readback.log)

同一次启动验证了实体 Type‑C 的 USB 设备角色和 ECM 连接。原厂 Wi‑Fi HAL 和 supplicant 在现有 Android 容器中完成关联。校准这次启动的系统时钟后，Sailfish 经 `halium0` 取得 IPv4 地址并完成实际 HTTPS 请求。原厂 HAL 退出后恢复物理网卡，ECM 与 Android 容器保持可用。[Type‑C 角色](../../../../work/marble-mainline/strict-halium/r35-physical-20261211T132132.Tt9Yc0/typec-live.log) · [实体 Wi‑Fi 和 HTTPS](../../../../work/marble-mainline/strict-halium/r35-physical-20261211T132132.Tt9Yc0/wlan-vendor-live-retry.log)

R35 获得原厂 HWC2 的活动缓冲区、1080×2400 compositor 截图和非零面板亮度回读，用户确认实体屏仍黑。停止 HWC2 后，主线 DRM 用线性 XR24 设置纯色缓冲区，用户再次确认实体屏黑。回到 V9 后用户确认同一块屏可显示，V9 实测选择的是 M16T `36 0d 0b`，R35 设备树选择的是 `36 02 0a`。R36 按实际选择的型号加入对应初始化包、复位顺序和 VDDD 参数。[R35 HWC2](../../../../work/marble-mainline/strict-halium/r35-physical-20261211T132132.Tt9Yc0/display-halium.log) · [线性测试帧](../../../../work/marble-mainline/strict-halium/r35-physical-20261211T132132.Tt9Yc0/dsi-color-test-panel-state.log) · [V9 面板选型与 B 槽回读](../../../../work/marble-mainline/strict-halium/r35-physical-20261211T132132.Tt9Yc0/v9-physical-panel-confirmed.log) · [原厂面板参数](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-devicetrees/blob/71accbf6ec3c0b99dc6616db2bfb8db609e4b20c/qcom/display/display/dsi-panel-m16t-36-0d-0b-dsc-vid.dtsi)

R36 首次试启核对了正确内屏节点和独立根既有标记。主线 RPMh 驱动拒绝将 VDDD 的最小和最大值都设为精确的 1.250 V，日志给出的相邻档位为 1.248 V 和 1.256 V。本次 DSI 因供电设备未注册而延后探测。FIT 已复用同一内核并选择最接近标称值的 1.248 V，重新核对了嵌入的面板和电压。[供电探测诊断](../../../../work/marble-mainline/strict-halium/r36-physical-20261211T140821.mv53Sn/panel-probe-failure.log) · [1.248 V 启动预检](../../../../work/marble-mainline/strict-halium/r36-panel-0d/physical-launcher-check-1248.log)

### R36 真机 USB、WLAN 与显示链路

1.248 V 的 R36 真机启动回读了 1.248 V、原厂 Android API 32、BinderFS、同一独立根及三个 B 槽哈希。M16T `36 0d 0b` 的 DSI 面板完成注册，原厂 Composer 更新了实体 DSI 平面的 AB24 帧缓冲区。实体亮屏和手指输入仍待现场确认。原厂 Wi‑Fi HAL 在设置本次系统时钟后再次完成同一 Sailfish 链路的实际 HTTPS 请求。[面板与电压](../../../../work/marble-mainline/strict-halium/r36-physical-20261211T141920.l9sQGv/panel-boot-identity.log) · [显示链路](../../../../work/marble-mainline/strict-halium/r36-physical-20261211T141920.l9sQGv/display-halium.log) · [Wi‑Fi 和 HTTPS](../../../../work/marble-mainline/strict-halium/r36-physical-20261211T141920.l9sQGv/wlan-physical.log)

同次真机试启用原版 `usb-moded`、Buteo 和普通用户的模式选择，通过 USB 线缆完成上传、下载、SHA‑256 比对与删除，随后恢复同一启动的 ECM。此次从 0.1-3 加载临时 udev 规则，在 UDC 已由 Mac 配置时把 UCSI 的 `C` 分类转换成原版守护进程识别的 USB 数据连接。0.1-5 已观察到物理主机配置，但仍被原版守护进程拒绝。0.1-6 在交接前重载规则，并在启动窗口报告就绪前回读实际 udev 分类。R36 退出后重新识别到原 V9 5.3.0.22 和 Lipstick，三个 B 槽哈希一致。[实际 MTP 往返与 ECM 回连](../../../../work/marble-mainline/strict-halium/r36-physical-20261211T141920.l9sQGv/mtp-physical-cable-roundtrip.log) · [0.1-5 拒绝日志](../../../../work/marble-mainline/strict-halium/r36-physical-20261211T141920.l9sQGv/mtp-physical-packaged-partner.log) · [V9 回读](../../../../work/marble-mainline/strict-halium/r36-physical-20261211T141920.l9sQGv/v9-after-watchdog.log) · [usb-moded 的分类逻辑](https://github.com/sailfishos/usb-moded/blob/master/src/usb_moded-udev.c)

### R37 设备端 MTP 包和跨版本存储

R37 按原厂 M16T 配置在面板初始化后发送主机 DSC PPS，并使用相同的 NT37703 速率控制表。真机启动后确认 1.248 V 供电、原厂 HWC2 的 1080×2400 模式、Adreno EGL 和活动 DSI 帧缓冲区。R35 的独立根及家目录标记在 R37 上按原 SHA‑256 读回，原版 `quota@home` 仍有效。存储探针现从标记验证写入它的启动包 ID，再核对标记的 UUID、写入时 boot ID 和内容摘要，允许新启动包核验同一个卷。[原厂 DSC PPS 调用](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/eeab9528c72c99a6d54e8b5831f66f9f5bb329a7/qcom/opensource/display-drivers/msm/dsi/dsi_display.c#L8916) · [R37 内核和 FIT](../../../../work/marble-mainline/strict-halium/r37-panel-pps/package-host.log) · [显示链路](../../../../work/marble-mainline/strict-halium/r37-physical-20261211T145511.smTpo3/display-halium.log) · [跨版本读回](../../../../work/marble-mainline/strict-halium/r37-physical-20261211T145511.smTpo3/home-state-readback.log)

R37 的 `udevadm test` 确认 Sailfish 5.3.0.26 的 udev 238 从 `/lib/udev/rules.d/` 读取厂商规则。0.1-7 将规则安装到该目录。真机从 RPM 安装后，原版 `usb-moded` 进入 `ask`，当前普通用户按原版策略选中 MTP。Mac 完成文件上传、下载、校验与删除，同一个 boot ID 的 ECM 随后恢复。[udev 加载路径](../../../../work/marble-mainline/strict-halium/r37-physical-20261211T145511.smTpo3/mtp-6-udev-rules-audit.log) · [0.1-7 安装核对](../../../../work/marble-mainline/strict-halium/r37-physical-20261211T145511.smTpo3/mtp-7-upgrade.log) · [实际线缆往返](../../../../work/marble-mainline/strict-halium/r37-physical-20261211T145511.smTpo3/mtp-7-physical-roundtrip.log)

### R38 冷启动联网、MTP 持久化与关闭顺序

R38 从同一个 UFS 独立根启动，读回 R35 的根及家目录标记和已安装的 MTP 0.1-7。启用只读 RTC 供诊断后，实机确认 PMK8350 计数器使用与 Unix 时间不同的起点。Sailfish 经原厂 Wi‑Fi HAL 取得地址，原版 ConnMan 报告已自动同步时间，应用随后完成 HTTPS 200。该次启动没有从 Mac 设时。未重装 MTP RPM，设备再次通过实际线缆完成文件往返、SHA‑256 校验及删除，并恢复同一启动的 ECM。[RTC 回读](../../../../work/marble-mainline/strict-halium/r38-physical-20261211T150815.W3uEhw/runtime-clock-read.log) · [冷启动 WLAN](../../../../work/marble-mainline/strict-halium/r38-physical-20261211T150815.W3uEhw/wlan-physical.log) · [冷启动后 MTP](../../../../work/marble-mainline/strict-halium/r38-physical-20261211T150815.W3uEhw/mtp-7-cold-boot.log)

R37 在关闭时出现原厂镜像挂载清理失败，随后仍恢复原 V9，三个 B 槽哈希一致。R38 的关闭见证先停止 Lipstick 所属的临时 Sailfish 会话和 MCE，再停止 Android 容器。此次回读到会话退出、原厂镜像的 SHA‑256 检查和 `rollback=verified`。[R37 关闭诊断](../../../../work/marble-mainline/strict-halium/r37-physical-20261211T145511.smTpo3/ram-return.log) · [R37 回 V9 校验](../../../../work/marble-mainline/strict-halium/r37-physical-20261211T145511.smTpo3/v9-after-port-cycle.log) · [R38 清理结果](../../../../work/marble-mainline/strict-halium/r38-physical-20261211T150815.W3uEhw/ram-return.log)

### R39 内屏亮度命令与启动包

R39 为实际的 M16T `36 0d 0b` 恢复原厂 SWire 亮度切换。真机通过系统背光接口将亮度从 2661 降到 256，再恢复到 2661，两次 DSI 命令提交都完成。原厂 HWC2 继续向活动的 1080×2400 DSI 平面提交图像。面板的 DCS 亮度回读仍返回 `ENODATA`，实体画面与手指触控待现场观察。[原厂 SWire 门槛和命令](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/eeab9528c72c99a6d54e8b5831f66f9f5bb329a7/qcom/opensource/display-drivers/msm/dsi/dsi_panel.c#L657) · [真机亮度切换](../../../../work/marble-mainline/strict-halium/r39-physical-20261211T151640.UKZv9A/physical-backlight-sync.log) · [物理 DSI 状态](../../../../work/marble-mainline/strict-halium/r39-physical-20261211T151640.UKZv9A/panel-electrical-state.log)

R39 的 FIT 已验证嵌入内核、设备树、独立根和关机见证。配套独立根安装载荷锁定 HWC2 0.1-5、WLAN 0.1-3 和 MTP 0.1-7，并核对包内硬件清单。同次真机冷启动继续读回旧根与家目录标记，原厂 Wi‑Fi HAL 和 ConnMan 再次完成自动对时与 HTTPS 200。已安装的 MTP 0.1-7 完成线缆文件往返及删除，原来的 ECM 和 boot ID 在该窗口关闭后恢复。[启动检查](../../../../work/marble-mainline/strict-halium/r39-panel-backlight/launcher-preflight.log) · [独立根安装载荷](../../../../work/marble-mainline/strict-halium/r39-panel-backlight/core-payload/SHA256SUMS) · [R39 Wi‑Fi](../../../../work/marble-mainline/strict-halium/r39-physical-20261211T151640.UKZv9A/wlan-physical.log) · [R39 实体 MTP 与 ECM](../../../../work/marble-mainline/strict-halium/r39-physical-20261211T151640.UKZv9A/mtp-7-cold-boot.log)

R39 重复通过图形会话关闭、原厂镜像校验与回退流程。回退后的 V9 5.3.0.22 已从 B 槽启动，Lipstick 在线，三个启动相关分区哈希一致。[R39 关闭并回到 V9](../../../../work/marble-mainline/strict-halium/r39-physical-20261211T151640.UKZv9A/physical-return.log)

### R40 冷启动准备与受管 WLAN

实体独立根安装的 `adaptation-marble-halium-physical-radio-0.1-2` 会核对引导提供的内核模块和配套固件。R40 冷启动时，两个 systemd 单元自行带起 Type‑C 端口和 Wi‑Fi 网卡。该次启动随后通过 MTP 线缆往返、文件校验与删除，并恢复同一启动的 ECM。[启动单元回读](../../../../work/marble-mainline/strict-halium/r40-physical-20261211T153735.6tHkKz/physical-radio-check.log) · [实体 MTP 与 ECM](../../../../work/marble-mainline/strict-halium/r40-physical-20261211T153735.6tHkKz/mtp-7-autostart.log)

R40 首次关联失败时，ConnMan 的 Wi‑Fi 电源属性为关闭，网卡的 RFKill 软件位为 1。连接入口通过原版 ConnMan API 启用 Wi‑Fi，随后将网卡交给同一次启动的原厂 Android HAL 与 supplicant。设备侧服务 `marble-halium-wlan-station.service` 在独立的 SSH 会话里报告同一 PID，两次通过实际 HTTPS 200。停止后确认网卡返回宿主、转发接口及临时驱动已释放，Wi‑Fi 电源恢复到启动服务前的关闭状态。该服务随包提供，当前通过显式请求启动。[RFKill 定位](../../../../work/marble-mainline/strict-halium/r40-physical-20261211T153735.6tHkKz/wlan-first-association-diagnostic.log) · [受管 WLAN 真机记录](../../../../work/marble-mainline/strict-halium/r40-physical-20261211T153735.6tHkKz/wlan-station-run.log) · [整合载荷清单](../../../../work/marble-mainline/strict-halium/r40-dsi-readback/core-payload-with-station/SHA256SUMS)

在无线服务运行时发起回退，临时会话完成退出，三份原厂 Android 镜像重新通过校验。手机随后以新的启动 ID 进入 V9 5.3.0.22，Lipstick 在线，B 槽启动分区哈希一致。[关机和回退](../../../../work/marble-mainline/strict-halium/r40-physical-20261211T153735.6tHkKz/physical-return.log)

R40 的 DSI 诊断试启分别在面板初始化及亮度调整后读取低功耗 DCS 响应。电源模式和亮度读命令均未得到有效回包，控制器读回寄存器为零。原厂 HWC2 继续提交 DSI 帧。实体亮屏和手指触控仍待现场观察。[低功耗读回实验](diagnostics/0009-marble-read-m16t-36-0d-0b-in-lp-mode.patch) · [真机读回寄存器](../../../../work/marble-mainline/strict-halium/r40-physical-20261211T153735.6tHkKz/dsi-readback-registers.log) · [同次 DSI 出帧](../../../../work/marble-mainline/strict-halium/r40-physical-20261211T153735.6tHkKz/display-halium.log)

### M16T 实体面板电气对照

同一台手机的 V9 实测三路面板电源均已启用。VDDIO 为 1.8 V、VCI 为 3.0 V、VDDD 为 1.250 V，对应负载请求为 60.7、15、200 mA。R39 在原厂 HWC2 出帧时测得 1.8、3.0、1.248 V，对应负载请求均为零。R39 在屏幕唤醒、背光请求值 2661 时采样 GPIO86 两秒，收到零个上升沿。旧实机 V9 记录中，同型号面板回报 DCS 电源状态 `0x9c`。[V9 供电实测](../../../../work/marble-mainline/strict-halium/m16t-physical-reference/v9-live-electrical.log) · [R39 供电和时钟](../../../../work/marble-mainline/strict-halium/r39-physical-20261211T160434.FzvOtb/mainline-panel-electrical.log) · [GPIO86 采样](../../../../work/marble-mainline/strict-halium/r39-physical-20261211T160434.FzvOtb/panel-gpio86-te.log) · [V9 历史 DCS 回读](../../../../work/marble/resident-5322-native-66cf18301c553ea7/power-dsi-panel-readback.log)

R41 实测负载请求已与 V9 的 60.7、15、200 mA 一致，复位 GPIO 按设备树设为 8 mA。首次 HWC2 出帧时亮度读取无数据，GPIO86 在两秒内仍为零个上升沿。停用合成器并由主线 KMS 完整关闭、重新启用 CRTC 后，DCS 回读与亮度请求同为 2661。重启原厂 HWC2 后，亮度回读保持正确，GPIO86 两秒采集到 241 个上升沿，平均间隔约 8.33 ms。关屏对照采集到一个上升沿。[R41 三路负载](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T162450.x2GwNC/panel-stock-load-check.log) · [直接 KMS 试验](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T162450.x2GwNC/direct-dsi-readback.log) · [恢复合成器后回读](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T162450.x2GwNC/display-halium.log) · [物理面板同步信号](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T162450.x2GwNC/panel-gpio86-te.log)

### R41 整合安装与内屏黑屏复现

整合安装器更新了真机的独立 UFS 根。R41 冷启动时，HWC2 0.1-7 在 Android 启动前重设活动 DSI CRTC，亮度回读由无数据恢复至 4095。原厂 HWC2 随后输出 1080×2400，面板 TE 在两秒内产生 240 个上升沿，熄屏时为零。现场确认实体屏仍黑。停止原厂合成器后，CPU 生成的色条也经 KMS 提交到了 DSI，现场结果仍是全黑。[整合安装](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T163443.Lf9yrt/install-core-cold-proof.log) · [开机 DSI 回读](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T164225.FdVJTq/hwc2-cold-cycle.log) · [TE 采样](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T164225.FdVJTq/panel-gpio86-te.log) · [直出色条](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T164225.FdVJTq/direct-dsi-visible-colorbars.log)

同一 R41 boot ID 读回了独立根及带配额的 `/home`。原厂 Wi‑Fi HAL 经设备端服务通过 HTTPS 200，停止服务时释放了转发链路。原版 MTP 通过实体线缆上传、下载、校验和删除文件，随后恢复同一次启动的 ECM。试验后回到 Sailfish V9 5.3.0.22，B 槽三份启动分区哈希一致。[独立根读回](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T164225.FdVJTq/root-state-readback.log) · [家目录读回](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T164225.FdVJTq/home-state-readback.log) · [设备侧 WLAN](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T164225.FdVJTq/wlan-station-aggregate-cold-boot.log) · [实体 MTP 与 ECM](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T164225.FdVJTq/mtp-7-aggregate-cold-boot.log) · [V9 回退](../../../../work/marble-mainline/strict-halium/r41-physical-20261211T164225.FdVJTq/physical-return.log)

### R20 实体亮屏对照与 R42 单项试验

早期 R20 的完整图形会话启动后，用户现场确认实体屏出现画面。亮屏时回读了显示控制器的状态。与 R41 比较，DSC 及 DSI 压缩寄存器相同，垂直前肩、同步和后肩为 20、2、10 行，R41 分别为 16、4、12 行。R42 保留原厂 Halium HWC2 和 `36 0d 0b` 面板初始化，仅恢复 R20 的垂直时序。硬件读回证实时序生效，现场仍为黑屏。[R20 亮屏读回](../../../../work/marble-mainline/strict-halium/r20-optical-reference-20261211T165624.LDUqy5/r20-user-confirmed-visible-display.log) · [R20 寄存器](../../../../work/marble-mainline/strict-halium/r20-optical-reference-20261211T165624.LDUqy5/r20-user-confirmed-visible-mmio.log) · [R42 试验补丁](diagnostics/0010-marble-test-r20-vertical-timing-on-m16t-36-0d-0b.patch) · [R42 寄存器](../../../../work/marble-mainline/strict-halium/r42-physical-20261211T171108.6XKRjr/dsi-dpu-mmio-readback.log)

### V9、R20 与主线 Halium 的显示接管

实机 V9 运行固定的 LOS 5.10.245 内核与配套 Qualcomm `msm_drm` 模块。内核命令行选中 `36 0d 0b`。驱动日志确认接管了原引导器保留的连续画面，跳过这次面板重新启用。Lipstick 实际加载 EGLFS/KMS 和 Mesa Turnip，持有 `/dev/dri/card0` 与 `/dev/kgsl-3d0`。[V9 实机进程与内核记录](../../../../work/marble-mainline/strict-halium/r43-physical-20261211T171639.dml4kv/v9-display-codepath.log) · [LOS 显示模块构建入口](../build-marble-display-kmods.sh) · [LOS 连续画面接管](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/eeab9528c72c99a6d54e8b5831f66f9f5bb329a7/qcom/opensource/display-drivers/msm/dsi/dsi_display.c)

R20 与 R43 使用同一份 U‑Boot 第一阶段。U‑Boot 的简易帧缓冲引用 ABL 留下的 `0xb8000000` 显示内存，并在 Fastboot 注销后把 FIT 的设备树交给内核。两版传入内核的设备树均含同一个简易帧缓冲，内核均启用 SimpleDRM 与 MSM DPU/DSI。R20 在 Linux 入口写入颜色标记，进入内核后把 DPU 和 Adreno 绑定在同一个 MSM DRM 设备，由原生 EGLFS/KMS 会话接管。R43 使用独立的 KMS 与 KGSL，向原厂 Android Composer 公开 SDE 兼容属性，由 Composer 提交画面。[第一阶段代码](build-abl-fastboot.sh) · [R20 入口标记](linux-entry-marker.S) · [SDE 兼容分支](dpu-sde-7.2.8/0001-marble-sde-drm-plane-capabilities.patch) · [Halium 图形会话入口](../halium/graphics/start-sidecar-hwc2-session.sh)

R43 在保留上述 Halium 路径时采用了 R20 的面板初始化方式与垂直时序。熄屏再唤醒后，读回亮度与请求值均为 2661，现场仍确认黑屏。在同一 R43 内核中，两张不同的 XRGB8888 测试帧先后通过 KMS 提交并由活动 CRTC 回读。接口编码器对两帧均报告 `0x1b1eb5ea`，层混合器均报告零。检查代码发现，SDE 兼容分支创建固定硬件平面，平面拆分、资源分配和 CRTC 提交仍按默认虚拟平面设置选择路径。修复让这四处使用同一个条件，并保留原厂 Composer 依赖的固定硬件通道描述。[帧 CRC 探针](diagnostics/probe-dpu-scanout-crc.sh) · [R43 CRC 记录](../../../../work/marble-mainline/strict-halium/r43-physical-20261211T172814.dryx77/dpu-crc-roundtrip-final.log) · [DPU 平面路径修复](dpu-sde-7.2.8/0010-marble-use-fixed-planes-throughout-sde-compat.patch)

R44 应用平面路径修复后，看到了新的固定平面分配。两帧同时保留在不同取帧地址，VIG0 仍给出相同的接口 CRC。R45 使用同一个内核和独立根，恢复 R20 的原生 DRM 接管。在相同格式、尺寸和取帧地址下，DMA0 对两帧分别得出接口 CRC `0xe514a2e8` 和 `0x87dc37e1`。R46 的补丁单独将 SDE 兼容模式的 DRM 主平面分配给无光标限制的 DMA 管线，以便在保留 Halium HWC2 时验证该差异。[R44 取帧与 CRC](../../../../work/marble-mainline/strict-halium/r44-physical-20261211T173551.pExRQy/dpu-paired-framebuffers.log) · [R45 原生 DRM 对照](../../../../work/marble-mainline/strict-halium/r45-physical-20261211T174654.ZU5A3j/native-dpu-paired-framebuffers.log) · [DMA 主平面补丁](dpu-sde-7.2.8/0011-marble-select-dma-primary-planes-for-sde.patch)

R46 通过了内核编译、模块 ABI 比较及 FIT 校验，实机完成切根。随后 Android 镜像挂载超时，原厂 HWC2 的实体显示验收停在服务启动之前。内核记录显示 `userdata` 的 ext4 块组 1399 位图校验失败，同一错误已出现在 R35 的记录中。手动重启恢复 V9 5.3.0.22 后，三个 B 槽引导分区哈希一致。V9 下只读检查确认 `/dev/sda33` 同时承载 `/` 和 `/home`，超级块标记为 `clean with errors`，累计记录 403 次文件系统错误。[R46 启动记录](../../../../work/marble-mainline/strict-halium/r46-physical-20261211T175032.FJgaI5/halium.log.latest) · [R35 内核记录](../../../../work/marble-mainline/strict-halium/r35-physical-20261211T131353.uyhyVY/boot/diagnostic-kernel.log) · [V9 只读存储核验](../../../../work/marble-mainline/strict-halium/r46-physical-20261211T175032.FJgaI5/v9-ufs-readonly-health.log)

R47 使用相同的主线显示补丁，从 UFS 只读复制独立根到 RAM，启动原厂 Android API 32 和 HWC2。随后在外层 `userdata` 未挂载且块设备为只读的状态下运行 `e2fsck -fn`，确认块与 inode 位图差异及校验错误。由主线 KMS 完整重启 DSI CRTC 后，亮度回读为 2661。两张测试帧使用 DMA0 的不同地址，接口 CRC 仍同为 `0x1b1eb5ea`，层混合器 CRC 仍为零。[R47 启动和 B 槽校验](../../../../work/marble-mainline/strict-halium/r47-physical-20261211T181519.mRZJT1/boot-launch.log) · [外层卷离线检查](../../../../work/marble-mainline/strict-halium/r47-physical-20261211T181519.mRZJT1/ufs-offline-readonly.log) · [DSI 重启后双帧比较](../../../../work/marble-mainline/strict-halium/r47-physical-20261211T181519.mRZJT1/dpu-paired-after-dsi-cycle.log)

同一 R47 启动首次启用 WLAN 时，原厂 HAL 的 STA 模式配置返回状态 9。停止后再次启动，原厂 supplicant 完成连接，Sailfish 主系统通过 HTTPS 返回 200。MTP 通过实体线缆上传、下载、校验和删除，并恢复同一 boot ID 的 ECM。结束试验后回到 V9，B 槽三个分区哈希一致。首启 WLAN 的时序和实体屏仍待验证。[WLAN 复测](../../../../work/marble-mainline/strict-halium/r47-physical-20261211T181519.mRZJT1/wlan-station-ram-copy-retry.log) · [MTP 与 ECM](../../../../work/marble-mainline/strict-halium/r47-physical-20261211T181519.mRZJT1/mtp-ram-copy-roundtrip.log) · [回到 V9](../../../../work/marble-mainline/strict-halium/r47-physical-20261211T181519.mRZJT1/return-control.log)

R48 复用 R47 的内核、KGSL 设备树和 RAM 根。在引导参数中仅关闭 SDE 兼容，保留独立 KMS 及原厂 Android API 32。两张测试帧在尚未加载 GPU 驱动时恢复了不同的层混合器和接口 CRC，接口值为 `0xe514a2e8`、`0x87dc37e1`。在同次启动加载与 R47 相同的 KGSL 模块后，用同一对测试帧复测，结果相同。该对照未启动原厂 Composer。返回 V9 时 Mac 的 USB 端口经重新枚举，三份 B 槽分区哈希一致。[设备树差异校验](../../../../work/marble-mainline/strict-halium/r48-kms-only-control/launcher-preflight.log) · [加载 KGSL 前后](../../../../work/marble-mainline/strict-halium/r48-physical-20261211T182607.XszEt0/kms-only-compare.log) · [V9 回读](../../../../work/marble-mainline/strict-halium/r48-physical-20261211T182607.XszEt0/v9-after-port-cycle.log)

R49 保留 SDE 兼容和 KGSL，在同一次启动中控制原厂 Composer 与 Sailfish 会话的启动顺序。Composer 首次运行前，两张测试帧通过 DMA0，并产生与 R48 相同的两组 CRC。原厂 HWC2 和 Lipstick 启动后，两个平面从同一个 ABGR8888 UBWC 缓冲区各取半屏，层混合器 CRC 恒为零，接口 CRC 恒为 `0x1b1eb5ea`。停止原厂会话和 Composer 后，再送入与启动前完全相同的两个线性缓冲区，硬件 CRC 仍固定。仅设置 `vendor.gralloc.disable_ubwc=1` 并重启会话时，实际提交仍带 Qualcomm 压缩修饰符，因此尚未完成线性 HWC2 的对照。[Composer 启动前](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T183133.IqD5Se/dpu-before-composer.log) · [原厂 HWC2 出帧](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T183133.IqD5Se/active-hwc2-crc.log) · [停止后的双帧比较](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T183133.IqD5Se/dpu-after-stock-session.log) · [Gralloc 属性复测](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T183133.IqD5Se/active-hwc2-linear-crc.log)

将 libhybris 全屏客户缓冲区的分配请求改为 CPU 可读后，原厂 Gralloc 接受了该请求，DRM 两个平面的修饰符均回读为 `0x0`，确认此次提交为线性缓冲区。该启动已经提交过 UBWC 帧，线性帧的层混合器 CRC 仍为零。[实际分配参数](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T183133.IqD5Se/linear-interop-hwc-session.log) · [线性 HWC2 的 DRM 状态和 CRC](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T183133.IqD5Se/active-hwc2-linear-interop-crc.log)

### 原厂 Composer 的透明度范围

R49 再次冷启动后，仅执行原厂 Adreno 离屏渲染，两张测试帧仍产生不同的硬件 CRC。随后让原厂 HWC2 从第一帧使用线性缓冲区，层混合器 CRC 再次归零。对其中仍在扫描输出的帧缓冲区做同步读取，2592000 个像素全部不透明，1303993 个像素的 RGB 非零。读回期间帧缓冲区和 Lipstick PID 均保持一致。[离屏 EGL 对照](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T184512.VRRCO8/dpu-after-offscreen-egl.log) · [首帧线性提交](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T184512.VRRCO8/active-hwc2-linear-interop-crc.log) · [缓冲区像素统计](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T184512.VRRCO8/linear-composer-buffer-cpu-readback.log)

V9 的 Qualcomm SDE 将平面 `alpha` 定义为 0–255，默认 255。R49 两个活动平面均收到 Composer 写入的 255，主线属性的最大值却是 65535。层混合器把两层的常量 alpha 都量化为 0。同一启动停止 Composer 后，保持原 alpha 的两张线性测试帧仍给出相同的接口 CRC。只恢复两个平面的不透明值后，接口 CRC 变为 `0xe514a2e8` 与 `0x87dc37e1`。修复让 Marble SDE 模式公开 8 位属性，并在原子属性回调中与 DRM 的 16 位平面状态双向转换。[V9 SDE 属性定义](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/eeab9528c72c99a6d54e8b5831f66f9f5bb329a7/qcom/opensource/display-drivers/msm/sde/sde_plane.c#L3664-L3668) · [真机属性读回](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T184512.VRRCO8/dpu-composer-alpha.log) · [层混合器寄存器](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T184512.VRRCO8/linear-dpu-registers.log) · [同次启动的 alpha 对照](../../../../work/marble-mainline/strict-halium/r49-physical-20261211T184512.VRRCO8/dpu-forced-opaque-control.log) · [SDE alpha 修复](dpu-sde-7.2.8/0012-marble-match-the-sde-plane-alpha-range.patch)

R50 冷启动使用修正后的 7.2.8 内核及原厂 Android API 32。原厂 Composer 以正常的 UBWC 路径提交画面，两个活动平面均回读为 `255/255`，层混合器和输出编码器取到多组非黑 CRC。旧面板对照配置仍缺少亮度回读，GPIO86 两秒内无 TE 上升沿。同一次启动从只读 UFS 复制根到 RAM，原厂 WLAN 连接首次尝试成功，Sailfish 主系统两次 HTTPS 请求均返回 200。返回 V9 后三个 B 槽分区哈希一致。[冷启原厂 HWC2](../../../../work/marble-mainline/strict-halium/r50-physical-20261211T190552.dq7SNM/alpha-scanout-verdict.log) · [GPIO86](../../../../work/marble-mainline/strict-halium/r50-physical-20261211T190552.dq7SNM/panel-gpio86-te.log) · [UFS 隔离](../../../../work/marble-mainline/strict-halium/r50-physical-20261211T190552.dq7SNM/ram-sidecar-isolation.log) · [实体 WLAN](../../../../work/marble-mainline/strict-halium/r50-physical-20261211T190552.dq7SNM/stock-halium-wlan.log) · [回退到 V9](../../../../work/marble-mainline/strict-halium/r50-physical-20261211T190552.dq7SNM/return-control.log)

R51 沿用同一内核，按实机 V9 的识别结果选择 M16T `36 0d 0b`。开机的 DSI 接管先恢复 4095 亮度回读，原厂 HWC2 带起 Lipstick 后，实际亮度与请求均为 2661。原厂 UBWC 两层均为 `255/255`，层混合器和接口编码器都输出了非黑的 1080×2400 帧。面板同步 GPIO86 两秒采到 240 个上升沿，平均间隔 8334 μs。现场目视及触控待确认。[真实 HWC2 与亮度](../../../../work/marble-mainline/strict-halium/r51-physical-20261211T191110.EW5XwJ/alpha-scanout-verdict.log) · [面板 TE](../../../../work/marble-mainline/strict-halium/r51-physical-20261211T191110.EW5XwJ/panel-gpio86-te.log)

同一 R51 启动中，UFS 外层卷在切根后为未挂载、只读，6 GiB 独立根的写入留在 RAM。原厂 WLAN 首次启动即连通，同一服务进程两次 HTTPS 请求返回 200。原版 MTP 从实体线缆完成上传、下载、SHA‑256 校验和删除，并恢复同一启动的 ECM 控制连接。熄屏时 GPIO86 采到零个同步脉冲，唤醒后亮度回读恢复为 2661，编码器连续输出非黑 CRC `0xd5027d92`。[UFS 隔离](../../../../work/marble-mainline/strict-halium/r51-physical-20261211T191110.EW5XwJ/ram-sidecar-isolation.log) · [实体 WLAN](../../../../work/marble-mainline/strict-halium/r51-physical-20261211T191110.EW5XwJ/stock-halium-wlan.log) · [MTP 与 ECM](../../../../work/marble-mainline/strict-halium/r51-physical-20261211T191110.EW5XwJ/stock-mtp-roundtrip.log) · [唤醒后的 CRC](../../../../work/marble-mainline/strict-halium/r51-physical-20261211T191110.EW5XwJ/active-hwc2-after-display-cycle.log)

外层 `userdata` 原始大小为 240734154752 字节，约 224 GiB。只读超级块仍报告 `clean with errors`，先前的离线 `e2fsck -fn` 完成了五轮检查，退出码 4。该卷的可写固化与离线修复仍待备份安排。[卷大小与状态](../../../../work/marble-mainline/strict-halium/r51-physical-20261211T191110.EW5XwJ/userdata-backup-footprint.log) · [离线只读检查](../../../../work/marble-mainline/strict-halium/r47-physical-20261211T181519.mRZJT1/ufs-offline-readonly.log)

R51 按顺序停止图形会话和 Android 容器并核对了原厂镜像。随后回到 V9 5.3.0.22，Lipstick 运行，三个 B 槽引导分区哈希一致。[会话退出](../../../../work/marble-mainline/strict-halium/r51-physical-20261211T191110.EW5XwJ/ram-return.log) · [V9 恢复核验](../../../../work/marble-mainline/strict-halium/r51-physical-20261211T191110.EW5XwJ/v9-restoration-final.log)

### R52 标准构建与原厂面板时序

R52 通过 `build-kernel.sh halium-sde-kgsl-build` 从固定的 7.2.8 源码和 SDE 补丁清单全量重建。与 R51 的配置差异集中在调试信息，最终 FIT 的设备树与 R51 逐字节一致。真机的 DRM 模式与 DSI 寄存器均读回前肩 16 行、同步 4 行、后肩 12 行，匹配 V9 的原厂 120 Hz 面板配置。原厂 HWC2 的两个活动平面为 `255/255`，输出非黑帧，亮度实测 2661，面板两秒采到 240 个同步脉冲。[V9 面板时序](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-devicetrees/blob/71accbf6ec3c0b99dc6616db2bfb8db609e4b20c/qcom/display/display/dsi-panel-m16t-36-0d-0b-dsc-vid.dtsi#L39-L50) · [构建日志](../../../../work/marble-mainline/strict-halium/r52-sde-alpha-stock-timing/kernel-build.log) · [设备树校验](../../../../work/marble-mainline/strict-halium/r52-sde-alpha-stock-timing/fdt-comparison.log) · [DSI 寄存器](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T200642.jVSiGI/stock-panel-timing.log) · [出帧与亮度](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T200642.jVSiGI/alpha-scanout-verdict.log) · [面板同步](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T200642.jVSiGI/panel-gpio86-te.log)

干净重建改变了 Type‑C 和 WLAN 模块的哈希，旧适配包拒绝加载。适配包构建器现在从同次已校验的内核包中提取模块，并生成对应的校验清单。Type‑C ADSP 和 WLAN 固件及模块加载顺序经独立比较一致。真机只在 RAM 副本中换入 R52 配套 RPM，Type‑C 服务成功启动。[构建器](../halium/peripherals/build-physical-radio-rpm.sh) · [原厂固件对照](../../../../work/marble-mainline/strict-halium/r52-sde-alpha-stock-timing/physical-radio-firmware-comparison.log) · [RAM 安装验收](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T200642.jVSiGI/matched-radio-install.log)

同次启动的四项联测通过。UFS 外层保持只读和未挂载，6 GiB 独立根在 RAM 内运行。WLAN 两次 HTTPS 返回 200，USB 原厂 MTP 通过文件往返和 SHA‑256 校验，控制连接恢复到同一 boot ID。熄屏稳定后，GPIO86 两秒内无同步脉冲，探针接入时的一个边沿单独计数。唤醒后亮度回到 2661，输出非黑帧，DSI 时序仍为 16/4/12。[同次联测](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T200642.jVSiGI/core-evidence.log) · [Wi‑Fi](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T200642.jVSiGI/stock-halium-wlan.log) · [USB](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T200642.jVSiGI/stock-mtp-roundtrip.log) · [熄屏同步采样](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T200642.jVSiGI/panel-gpio86-te.log) · [唤醒输出](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T200642.jVSiGI/active-hwc2-after-display-cycle.log)

退出 R52 后恢复 V9 5.3.0.22，Lipstick 正常运行，三个 B 槽引导分区的 SHA‑256 全部匹配。当前联测记录和配套构建清单已归档，可写固化继续等待备份和离线修复授权。[R52 构建清单](../../../../work/marble-mainline/strict-halium/r52-sde-alpha-stock-timing/CORE-SHA256SUMS) · [V9 恢复核验](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T200642.jVSiGI/v9-restoration-final.log)

### R53 可写启动回归

R53 复用 R52 真机联测的 Image 和设备树。临时 FIT 与配套 RPM 已在主机核对。在相同 Image 上启动 QEMU Cortex‑A72 两次，两次均通过原厂 Android API 32 和 BinderFS 检查，并启用了 `vfsv0` 用户配额。第二次启动读回根目录及 `/home` 的写入，配套 RPM 哈希匹配。两次回退均核对 Android 镜像并卸载独立根和外层 `userdata`。[构建与预检](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/packaging.log) · [同内核回归](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/qemu-standard-persistence-verdict.log)

将测试盘转回 Linux 构建机后以只读 loop 挂载核对，三层 ext4 都通过了全部五轮离线检查。外层对照文件、根及 `/home` 持久标记和构建机原始根映像也通过了内容核验。真机继续运行 V9，R53 实机可写启动待 `userdata` 备份验证及离线修复。[三层文件系统核验](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/qemu-standard-filesystem-audit.log) · [备份容量与验证](PHONE-HALIUM-STAGE.md#userdata-压缩备份的容量核验)

使用同一 Image 的独立 QEMU 测试盘还验证了适配包升级。测试预置同为 `0.1-2` 但模块清单不匹配的软件包。升级器分别拒绝错误启动 ID、错误归档哈希、错误模块清单和同版本的旧文件内容。安装配套包后，重复运行确认无需重装。下一次启动通过 RPM 文件摘要、`rpm -V` 和当前内核的 Type‑C/WLAN 模块校验，systemd 也调度了两个适配单元。最终的实体硬件鉴别由适配单元完成。[升级与冷启动验证](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/radio-upgrade-qemu/verdict.log) · [虚拟机的设备识别](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/radio-upgrade-qemu/cold-2-hardware-gate.log)

R53 的真机启动器已通过 FIT、引导和配套 RPM 的完整核对。启动前的只读超级块检查通过了干净与带错误标志的对照。修复前 V9 超级块报告 `clean with errors`，当时保持 V9 启动等待维护。[启动前检查](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/launcher-ufs-health-fixture.log) · [修复前真机只读复核](../../../../work/marble-mainline/strict-halium/r53-sde-persistent-candidate/launcher-v9-health-readonly.log)

### 修复后 R53 真机可写冷启动

用户授权直接离线修复后，维护会话按已复现的孤立 inode 时间戳问题设置两条 e2fsck 规则。原卷自动修复退出码为 1，后续全卷只读复查干净。手机回到 V9 5.3.0.22，`userdata` 重新挂载后的 ext4 错误计数为 0，B 槽三个引导分区哈希与原版匹配。[V9 修复后核验](../../../../work/marble-mainline/strict-halium/r52-maintenance-physical-20261211T221226.tpqRTj/v9-repaired-ufs-health.log)

R53 的下降沿配置首次从物理 UFS 上的可写独立根启动 Sailfish 与原厂 Android API 32。首次启动写入根和 `/home` 标记并安装同内核 Type‑C/WLAN 包，原厂 HWC2 显示通过熄屏和唤醒，WLAN 两次 HTTPS 返回 200，实体 MTP 文件通过上传、下载校验与清理，ECM 随后在同一次启动恢复。回到 V9 后，外层文件系统仍干净。第二次 R53 冷启动读回首次写入的两组 SHA‑256、`/home` UUID 和配额。[首次四项联测](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T222418.zdpZh8/r53-core-verdict.log) · [第二次存储读回](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T223542.2xaeCC/r53-storage-cold-readback-before-panel.log)

### 触控与屏幕物理尺寸

用户在真机 R52 上确认亮屏，并确认低电平触发配置的滑动没有响应。下降沿版本在确认的手势窗口记录到 1,301 个 Goodix 中断、17 次按下与 17 次释放。关闭独立测试环境的首次开机向导后，用户实测桌面触控有响应。R53 将向导完成标记留在独立 `/home`，设备锁状态核验为关闭。[原始触控观察](../../../../work/marble-mainline/strict-halium/r52-physical-20261211T213305.8lL6Wq/live-goodix-observation.log) · [下降沿实测](../../../../work/marble-mainline/strict-halium/r52-maintenance-physical-20261211T221226.tpqRTj/live-goodix-observation.log) · [桌面会话](../../../../work/marble-mainline/strict-halium/r52-maintenance-physical-20261211T221226.tpqRTj/ram-direct-desktop.log)

真机 V9 和 R53 均输出 1080×2400。V9 的 Wayland 屏幕物理尺寸为 70×154 mm，初始 R53 上报 7×15 mm，导致 Lipstick 按毫米计算的手势阈值在像素上约为十倍。R53 通过 HWC2 Qt 平台支持的物理尺寸设置恢复到 70×154 mm，实际 Wayland 读回保持 1080×2400、120 Hz 和 scale 1。Goodix 坐标由 Qt 按设备报告的范围归一化。[V9 尺寸与轴范围](../../../../work/marble-mainline/strict-halium/r53-touch-mapping/v9-measured.log) · [R53 修正前后对照](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T223542.2xaeCC/r53-panel-geometry-install.log) · [HWC2 屏幕尺寸实现](https://github.com/mer-hybris/qt5-qpa-hwcomposer-plugin/blob/31f4f6506702bd872ac47305fc8f8d75f2bb047b/hwcomposer/hwcomposer_screeninfo.cpp#L249-L276)

### R53 应用启动与滑动闪烁

从独立 UFS 根启动后，Sailjail 适配单元准备已核验的 Firejail 与 Sailjail 路径，再启动原版沙箱服务。计算器由原版 Sailjail 在前台运行，进程回读 `NoNewPrivs=1`、`Seccomp=2`。用户也确认了设置能打开。[沙箱适配](../halium/graphics/prepare-sidecar-sailjail.sh) · [计算器前台进程](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T233152.d29vlA/stock-calculator-foreground.log)

在 R53 同一次真机启动中，滑动对照分别从编码器和混合器采集 1,138 帧，得到 9 帧与 20 帧黑场签名。显示保持开启，亮度读回 2661。原厂 Composer 的连续异步原子提交会收到 `EBUSY`，随后为释放 fence 请求清空两个活动显示平面。内核跟踪同时记录了厂商清空 `FB_ID` 的请求和显示平面关闭事件。[原厂日志](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T233152.d29vlA/r53-motion-composer-journal.log) · [驱动和扫描输出跟踪](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T233152.d29vlA/r53-motion-composer-trace.log) · [Linux DRM 提交约定](https://docs.kernel.org/gpu/drm-kms-helpers.html)

在同一次启动的私有 Android 挂载中，使用经哈希核对的厂商 `libdrm.so` 副本清除原子提交的 `NONBLOCK` 位。桌面与已在前台的设置分别完成滑动对照，合计 4,550 帧无黑场签名。1,183 次提交全部返回 0，期间没有活动平面关闭。HWC2 适配包 0.1-8 已安装到独立 UFS 根，冷启动时生成同一副本并以只读方式挂入 Android 容器。[设备端构建脚本](../halium/graphics/prepare-marble-sde-atomic-sync.sh) · [桌面复测](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T233152.d29vlA/r53-motion-sync-trace.log) · [设置复测](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T233152.d29vlA/r53-motion-settings-sync-trace.log) · [独立根安装核验](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T233152.d29vlA/r53-sync-rpm-install.log)

下一次冷启动确认原厂 Android Composer 加载了相同哈希的副本，独立 `/home` 配额和手势所用的 70×154 mm 尺寸也通过回读。以设置后台卡片为对照，四次开合和滚动应用抽屉的试验各记录 2,276 帧，黑场签名和原子提交失败均为零。开启 Qt HWC2 的 `QPA_HWC_SYNC_BEFORE_SET` 后，两次画面更新间隔的第 95 百分位均为 9 ms，对照为 17 ms 和 16 ms。0.1-9 将该设置限定于 Lipstick 的 HWC2 会话。用户报告的偶发短黑条仍需实体复验。[冷启动加载回读](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T235645.c9l5kk/r53-cold-display-payload.log) · [抽屉帧间隔对照](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261211T235645.c9l5kk/r53-drawer-fence-comparison.log) · [HWC2 会话配置](../halium/graphics/lipstick-hwc2.conf)

2026-12-12 的 0.1-9 真机冷启动确认 Lipstick 已加载 GPU 同步设置。设置卡片和抽屉的复测记录了 2,276 帧和 629 次成功提交，黑场签名、提交失败均为零。用户回报这次暂时没再看到黑条。随后内屏熄屏和唤醒、UFS 独立根与家目录读回、两次 WLAN HTTPS、USB 实体线缆 MTP 往返与同次启动 ECM 恢复通过。[冷启动配置](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T001333.ZQqzrn/r53-cold-display-payload.log) · [抽屉复测](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T001333.ZQqzrn/r53-motion-drawer-paced-cold.log) · [真机四项联测](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T001333.ZQqzrn/r53-paced-cold-core-verdict.log)

### R53 原厂 Audio HAL 主设备

同一次 R53 真机启动中，配套主线模块和已核验的板级固件注册了两路播放 PCM 和一路采集 PCM。向私有 Android 容器挂入该声卡的设备后，原厂 Audio HAL 在 `sys.use_memfd` 尚未设置的对照中反复收到 SIGABRT。提前设置该属性后，同一个原厂进程持续提供 Android Audio 7.0 Factory。[主线 ALSA](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T001333.ZQqzrn/r53-audio-prep-retry.log) · [原厂服务前后对照](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T001333.ZQqzrn/r53-audio-service-memfd-console.log)

实际通过 Binder 调用 `openDevice("primary")` 时，原厂 PAL 已能打开 ALSA 控制节点，仍以 `EINVAL` 退出。主线声卡名是 `SM8475-Xiaomi-Marble`，原厂 PAL 按芯片系列字符串查找声卡，实测 V9 兼容名是 `ukee-mtp-snd-card`。设备端只读枚举的 135 个主线控件，与原厂混音表的 189 个控件有 75 个同名。原厂 `speaker` 路径所列 12 个控件均需另行适配。扬声器及麦克风仍待 Halium 播放和采集验收。[Binder 主设备探针](../halium/peripherals/probe-hidl-audio.c) · [真机 PAL 错误](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T001333.ZQqzrn/r53-audio-hidl-primary-retry.log) · [控件清单对照](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T001333.ZQqzrn/r53-audio-mixer-control-compare.log) · [公开 PAL 声卡识别实现](https://github.com/tangalbert919/android_vendor_qcom_opensource_pal/blob/lineage-20.0/resource_manager/src/ResourceManager.cpp#L1088-L1139)

R53 的临时声卡名试验以 V9 名称启动同一内核，并加载同一份已核验的主线音频拓扑。PAL 通过声卡识别后开始等待 AGM。原厂 AGM 打开 `/sys/kernel/snd_card/card_state` 读取状态。临时内核模块从已注册的 ALSA 声卡读取就绪状态，让原厂 AGM 继续枚举。AGM 实际读到三个 `MultiMedia` 前端，均无法识别为它要求的硬件后端，最终返回 `EAGAIN`。Audio HAL 保留厂商进程启动、Binder 请求和 Android memfd 的证据，扬声器与麦克风路由仍处于适配阶段。[声卡名实机回读](../../../../work/marble-mainline/strict-halium/r53-audio-physical-20261212T002958.8kSuXq/r53-stock-card-cold-identity.log) · [状态接口](audio/marble_snd_card_state.c) · [原厂 AGM 日志](../../../../work/marble-mainline/strict-halium/r53-audio-physical-20261212T002958.8kSuXq/r53-agm-live-card-state.log) · [公开 AGM 初始化实现](https://github.com/LineageOS/android_vendor_qcom_opensource_agm/blob/9b860b3fcda5077be88d0b387f992b964ae8764d/service/src/device.c)

R53 在实体 boot ID `3dde881c-0b62-404c-ac61-ffc6a428a7c6` 上验证了原厂 Audio 7.0 工厂。Sailfish 的 libgbinder 客户端先后两次调用 `openDevice("usb")` 和 `initCheck`，均得到成功响应。同一次启动中，私有 Android 进程直接调用已安装的 `audio.usb.default.so`，把两个 48 kHz 播放音送到板载 PCM 0 的扬声器，再由板载 PCM 2 的实体麦克风收回。两段测试音按顺序出现，谱峰分别达到静音或邻频对照的 262.66 倍和 172.62 倍，播放回读 100,319 帧。恢复混音设置并清理临时工厂后，Lipstick 和 Android 容器保留本次试验前的进程。原厂 PAL primary、Sailfish 桌面默认路由、听筒和通话音频仍待验收。[探针](../halium/peripherals/probe-phone-stock-alsa-audio.sh) · [真机 Binder 与双频回环](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T055047.VtexCH/r53-stock-audio-hidl-and-acoustic-verdict.log)

后续冷启动在普通用户的 PulseAudio 17.0 中加载与本机发行版 ABI 匹配的 `module-droid-card`。libhybris 加载了已安装的原厂音频模块，同一部手机在 48 kHz 立体声下实际建立扬声器和麦克风流。静音与双频两个阶段中，播放、采集的硬件指针均向前推进。麦克风在 700 ms 和 1,200 ms 依次检出 1,103 Hz、1,571 Hz，谱峰与对照比为 505.86 和 38.24。测试用临时 PulseAudio 服务，结束后恢复本次混音设置。[PulseAudio 真机回环](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T062129.5Td61p/r53-pulse-droid-acoustic-verdict.log) · [Sailfish 音频架构](https://docs.sailfishos.org/Reference/Architecture/)

`adaptation-marble-halium-audio-0.1-2.aarch64` 已安装到独立 UFS 根。实机冷启动 `222a03ec-f72d-4b48-9403-0288b0e399de` 自动准备板载 PCM，普通用户的正常 PulseAudio 加载 `module-droid-card` 和原厂 Android 音频模块。udev 把板载设备交给这一条路由，PulseAudio 实际只列出 `droid_card.usb`。正常默认的扬声器、麦克风完成两段测试音的实体回环，两个硬件指针均持续推进。结束后正常音频服务继续运行，临时测试数据已清理。同一次启动再次通过内屏熄屏与唤醒、UFS 根和家目录读回、两次 HTTPS 200、实体 MTP 文件往返和 ECM 恢复。[冷启动路由](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T064110.L3ph8c/r53-production-audio-v2-cold-readback.log) · [默认服务的真机回环](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T064110.L3ph8c/r53-production-pulseaudio-v2-acoustic-cold-verdict.log) · [四项复验](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T064110.L3ph8c/r53-production-audio-v2-core-verdict.log)

首次 Audio 7.0 和实体回环之后，R53 的内屏熄屏与唤醒、UFS 独立根及家目录读回、原厂 WLAN 两次 HTTPS 200、USB MTP 往返及 ECM 恢复在同一启动复验通过。显示探针在 MCE 发出唤醒请求后等待实际 DPMS 状态，再读取内屏扫描输出。手机随后回到 V9，B 槽三个引导分区哈希匹配，`userdata` 状态为 clean。[四项复验](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T055047.VtexCH/r53-audio-session-core-recheck.log) · [V9 回读](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T055047.VtexCH/returned-v9-verdict.log)

### R53 原厂 Sensor HAL 与 QtSensors

标准 R53 独立根冷启动后，主线加载已核验的 SLPI 固件和同内核 FastRPC 模块。原厂传感器服务需要访问 QRTR。受限启动入口只为该服务使用主机的 QRTR 命名空间，进程仍使用 Android 文件系统、Binder 和原厂用户组，套接字地址族限制在 QRTR 与 Unix。私有 DSP 注册表服务就绪后，原厂 Sensor HAL 注册 2.0 和 2.1 接口。从 Sailfish 实际调用 HIDL 列出 52 个条目。[主线 SLPI 与 FastRPC](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T005506.jAYMsO/r53-sensor-firmware-lease-console.log) · [原厂 HAL 与 Binder 枚举](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T005506.jAYMsO/r53-vendor-sensor-clean-registry-qrtr.log) · [Sailfish 传感器调用链](https://docs.sailfishos.org/Reference/Architecture/)

独立根安装匹配发行版的 `hybris-libsensorfw-qt5-binder`，并设置标准 QtSensors 默认配置。普通应用用户通过原厂 Android Sensor HAL、Binder 和 SensorFW 收到加速度、陀螺仪、磁力、罗盘、原始光照与方向的递增时间戳读数。环境光等级与距离开关使用正常后端，静置试验等待事件超时。两项保留遮挡和光照变化的真机验收。[Binder 适配包](https://releases.jolla.com/releases/5.3.0.26/jolla-hw/adaptation-common/aarch64/aarch64/hybris-libsensorfw-qt5-binder-0.15.3-1.14.1.jolla.aarch64.rpm) · [QtSensors 真机读回](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T005506.jAYMsO/r53-vendor-sensor-qt-default-readback.log)

`adaptation-marble-halium-sensors-0.1-5.aarch64` 已写入 R53 独立 UFS 根。冷启动后，FastRPC、DSP 注册表、Android 传感器服务和 SensorFW 自动就绪。保留桌面运行时，普通用户的 Qt 应用收到 7 类实测读数，包含接近读数。环境光等级仍需要光照变化复验。同次启动完成 UFS 读回和配额验证、内屏熄屏唤醒、两次 WLAN HTTPS 200、MTP 文件往返与 ECM 恢复。[传感器适配包构建](../halium/peripherals/build-sensor-stack-rpm.sh) · [冷启动读数](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T013322.Erl0fE/r53-installed-sensor-cold-v5-readback.log) · [核心功能回归](../../../../work/marble-mainline/strict-halium/r53-edge-physical-20261212T013322.Erl0fE/r53-sensor-v5-cold-core-verdict.log)

NFC 版本的联合冷启动中，熄屏时 Qt 读回包含两类。通过 MCE 亮屏并解锁后保持同一次启动，重新读到加速度、陀螺仪、磁力、罗盘、接近和方向。两种光照读数未在第二轮静置测试中出现。光照变化和熄屏持续采样是独立验收项。[熄屏读回](../../../../work/marble-mainline/strict-halium/r53-nfc-physical-20261212T020054.q5u0a1/r53-nfc-v3-sensor-readback.log) · [亮屏读回](../../../../work/marble-mainline/strict-halium/r53-nfc-physical-20261212T020054.q5u0a1/r53-nfc-v3-sensors-screen-awake.log)

### R53 原厂 NFC HAL 与 Sailfish 设置

R53 NFC 启动配置使用相同的内核与 initramfs，在设备树启用 Marble 的 QUP9 I²C、地址 `0x28` 和原厂 1.8 V 供电。主线驱动读取到控制器 `0xa4`、ROM 1、固件 16.104。原厂 Android NFC HAL 通过 Binder 完成 NCI 2.0 的重置、初始化、NFC‑A 发现、停用和关闭。[设备树与传输构建](nfc/prepare-nfc-transport.py) · [真机控制器读回](../../../../work/marble-mainline/strict-halium/r53-nfc-physical-20261212T014127.LlWInP/r53-nci-transport-readback.log) · [原厂 HAL 回归](../../../../work/marble-mainline/strict-halium/r53-nfc-physical-20261212T014127.LlWInP/r53-original-nfc-hidl-rf-readback.log)

`adaptation-marble-halium-nfc-0.1-3.aarch64` 装入独立 UFS 根。正常冷启动自动接通原厂 HAL 和 Sailfish 的 Binder 插件。使用 Sailfish 设置页同一 D-Bus 接口，以本机普通用户连续完成两轮开关。两轮均收到射频发现和停用成功的硬件回包，关闭时原厂进程释放了设备。仅对本机设备所有者授予 NFC 开关权限，低权限账户的改动被拒绝。保留 NFC‑F 被动发现配置。实体标签读取、卡模拟和安全元件仍待测试。同次启动复验了显示、UFS、WLAN 和 USB。[适配包构建](../halium/peripherals/build-nfc-stack-rpm.sh) · [Sailfish NFC 调用链](https://docs.sailfishos.org/Reference/Architecture/) · [真机冷启动开关](../../../../work/marble-mainline/strict-halium/r53-nfc-physical-20261212T020054.q5u0a1/r53-nfc-settings-v3-cold-readback.log) · [四项回归](../../../../work/marble-mainline/strict-halium/r53-nfc-physical-20261212T020054.q5u0a1/r53-nfc-v3-cold-core-verdict.log)

### R53 原厂蓝牙 HAL 与 BlueZ

供电适配使用主线 WCN6855 电源序列。原厂 QTI HAL 通过 GENI UART 读到芯片版本 `0x400c1211`，开机阶段在高波特率切换处超时。内核动态日志确认 3.2 Mbaud 请求实际用 100 MHz 源时钟除以二，得到 3.125 Mbaud。串口跟踪进一步确认，HAL 在保持 `CRTSCTS` 时通过 `TIOCMSET` 暂停 RTS，等待切完波特率再恢复。[原厂 HAL 与 UART 日志](../../../../work/marble-mainline/strict-halium/r53-bt-physical-20261212T021153.1F8Jmt/r53-bt-uart-firmware-diagnostic.log) · [实际时钟对照](../../../../work/marble-mainline/strict-halium/r53-bt-physical-20261212T021153.1F8Jmt/r53-bt-uart-clock-real-rate.log) · [串口调用跟踪](../../../../work/marble-mainline/strict-halium/r53-bt-physical-20261212T021153.1F8Jmt/r53-bluetooth-hidl-3m-tty-trace.log)

R53 新内核让 Marble 的这路 UART 使用 102.4 MHz 源时钟，并执行显式 RTS 控制。原版 QTI HAL 完成固件加载和 HIDL 初始化，实体控制器以 HCI 版本 12、厂商 ID 29 回应标准版本请求。BlueZ 通过 bluebinder 和 `hci0` 完成一次 12 条设备事件的扫描并恢复关闭。随后在同一次启动复验了 NFC、亮屏传感器、显示、UFS、WLAN 和 USB。[时钟补丁](bluetooth/marble-wcn6855-uart-clock.patch) · [RTS 补丁](bluetooth/marble-wcn6855-uart-rts.patch) · [真机 HCI](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T023131.w4Heor/r53-bt-stock-clock-rts-hci-version.log) · [BlueZ 回归](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T023131.w4Heor/r53-bt-stock-clock-rts-bluez.log) · [四项回归](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T023131.w4Heor/r53-bt-clock-rts-core-verdict.log)

独立 UFS 根安装 `adaptation-marble-halium-bluetooth-0.1-2.aarch64` 后，正式 systemd 单元在冷启动自动启动 QTI HAL、bluebinder 和 Sailfish BlueZ。复测通过 ConnMan 开启蓝牙，确认扫描产生 10 条设备事件，随后恢复关闭。原厂 HAL 生成的设备本地地址在独立根保存，跨启动哈希一致。测试时使用 ConnMan 的现有授权角色。配对、PAN 传输和蓝牙音频仍待验收。[适配包构建](../halium/peripherals/build-bluetooth-stack-rpm.sh) · [Sailfish Bluetooth 调用链](https://docs.sailfishos.org/Reference/Architecture/) · [冷启动扫描](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T025459.2NGkhP/r53-bt-system-v2-cold-readback.log) · [冷启动地址](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T025459.2NGkhP/r53-bt-system-v2-cold-address-verdict.log)

原 V9 真机上的设备所有者属于 `privileged` 组。R53 的 HWC2 会话包 0.1-10 在独立根上恢复此角色，实际 Lipstick 进程继承了 GID 995。设备所有者使用正常账户调用与设置页相同的 ConnMan 开关，通过系统 BlueZ 收到 12 条扫描事件，关闭后恢复原状态。本地地址与前一次冷启动一致。[V9 账户读回](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T023131.w4Heor/v9-before-bluetooth-cold-group-readback.log) · [R53 冷启动账户](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T025857.AgWzEp/r53-hwc2-owner-role-cold.log) · [系统扫描回归](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T025857.AgWzEp/r53-bt-system-owner-cold-readback.log)

### R53 基带固件与 QMI

在主线 7.2.8 和 Android API 32 的独立 UFS 启动中，测试从经过校验的固件复制启动 MPSS。RMTFS 只将四个 EFS 分区读入内存并使用影子副本。内核通过 QRTR 发现 WDS、DMS、NAS、WMS、Voice、UIM 和 LOC，DMS、UIM、NAS 和 LOC 读调用均返回。DMS 报告离线，两槽报告卡未就绪，网络未注册。结束时 MPSS 已停机，临时副本已删除，原桌面进程保持运行。[真机 MPSS 与 QMI](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T025857.AgWzEp/r53-halium-mpss-ram-shadow-qmi.log)

在相机和振动的联合冷启动中，使用 V9 签名固件、运行中的 ADSP 与 SLPI，以及和原系统一致的 TFTP 及可写内存 EFS 副本，复测了蜂窝启动。厂商 TFTP 同时发布十个协议版本，启动门改为校验 MPSS 的版本 1、实例 0。IPA 收到基带运行事件，QRTR 的 DMS、UIM、NAS 和 LOC 均响应，RMTFS 成功处理两次打开、三次读取和一次写入。DMS 在观察窗口内仍停在 `shutting-down`。清理后切回 V9，同一张 SIM 在第一槽恢复注册，B 槽引导哈希一致。[联合启动和蜂窝回读](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T102740.16a6Jh/r53-modem-joint-adsp-v9-storage-mpss-instance.log) · [V9 SIM 复验](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T102740.16a6Jh/returned-v9-current-radio-comparison.log)

把 A 槽的签名基带和 IPA 固件从只读 VFAT 提取到内存试启。两份 MDT 哈希均与 B 槽不同，IPA、MPSS 及 QRTR 再次就绪，DMS 仍停在 `shutting-down`。试验回收了内存 EFS 副本并停止基带。[A 槽固件对照](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T104452.2ISIor/r53-modem-slot-a-oem-rfs-verdict.log)

### R53 原厂双卡 RIL 与 Sailfish oFono

两个原厂 QCRIL 进程最初在 Minijail 编译策略时退出。适配从哈希已核对的原厂策略去除重复的 `epoll_pwait` 及 ARM64 上不存在的 `send`、`recv` 条目。剩余规则逐行保留。VNDK 32 的 Minijail 源码回移了文件结束检查，重建库保留了 87 个 `minijail_` 导出。两个 QCRIL 进程在各自的挂载命名空间中加载只读策略和库，实测 UID 1001、`NoNewPrivs=1` 及两个 seccomp 过滤器。两槽都注册了 `IRadio 1.6`，退出后重新核对了原版策略和库的 SHA-256。[Android 12.1 Minijail 源码](https://android.googlesource.com/platform/external/minijail/+/e7d503239f6038425139b9106427144ec007e5ae/syscall_filter.c) · [策略适配](../halium/peripherals/prepare-qcril-arm64-policy.sh) · [真机 RIL 验收](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T032303.nuEXjM/r53-halium-qcril-stock-hidl-verdict.log)

在独立根安装 Sailfish 5.3.0.26 官方 Binder 插件及两个配套库。RPM 内容与官方仓库元数据的摘要一致，安装后的 RPM 文件核验通过。按 V9 路径映射两个插槽后，Sailfish oFono 通过原厂 Binder 读到 `/ril_0` 和 `/ril_1`，两槽均为已供电、离线，SIM 读回未就绪。发送上线请求的试验期间，原厂进程出现 QTI mutex 析构及 QtiBus 退出的 SIGABRT，随后两个 oFono 对象消失。SIM、入网、通话、短信和蜂窝数据仍待验收。[oFono 配置](../halium/peripherals/marble-ofono-binder.conf) · [包安装核验](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T032303.nuEXjM/r53-jolla-stock-ofono-install-v2.log) · [双卡状态](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T032303.nuEXjM/r53-halium-qcril-ofono-mapped.log) · [崩溃栈](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T032303.nuEXjM/r53-qcril-online-abort-stack.log)

同一组 OEM 储存服务下，关闭 oFono 后两槽原厂进程连续保持 30 秒。以 `radio` 用户启动单一 libgbinder-radio 客户端，只向第一槽提交标准 HIDL 回调注册，就观察到 Binder 死亡。HIDL 1.2 和 1.5 均复现，崩溃发生在收到 `rilConnected` 前。[无客户端对照](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T104452.2ISIor/r53-qcril-paired-passive-oem-storage.log) · [HIDL 1.2 客户端](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T104452.2ISIor/r53-qcril-binder-client-only.log) · [HIDL 1.5 客户端](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T110925.T24DzP/r53-qcril-binder-client-1-5-controlled.log)

实体启动 `34f9f710-8f8c-4873-8fee-41e83343ca63` 上，标准 HIDL 1.6 回调注册收到成功响应及 `RIL_CONNECTED`，随后第一槽进程异常退出。崩溃栈从 `__dsi_init_ex` 进入 `libnetmgr` 注册路径并调用 `exit`，退出时 QtiBus 析构触发 SIGABRT。该次 Halium 会话未启动 `vendor.netmgrd`。主线 IPA 对原厂数据管理接口的支持仍待核验。[HIDL 1.6 回调](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T113546.qWEwM1/r53-qcril-binder-client-1-6.log) · [退出栈](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T113546.qWEwM1/r53-qcril-hidl-1-6-crash-frames.log)

随后在实体启动 `166b20c8-bfa5-4383-98a2-4aff8792c47c` 将系统调用跟踪限制在原厂主槽进程的套接字及退出事件。收到 `RIL_CONNECTED` 后，`socket(AF_TIPC, SOCK_RDM|SOCK_CLOEXEC, 0)` 返回 `EAFNOSUPPORT`，接着 `libnetmgr` 报告 `Error on netmgr_tipc_init`。原内核构建关闭了 TIPC，QCRIL 适配的套接字策略也未放行这组参数。[真机系统调用跟踪](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T123237.VqE8Ka/r53-qcril-netmgr-stock-socket-trace.log)

实体启动 `872afa0d-3fcd-41e5-b9dd-f9a89f83d328` 首次加载独立构建的 TIPC 模块时，在 `tipc_attach_loopback` 触发内核 Oops。TIPC 配置会改变 `struct net_device` 布局，符号清单未覆盖这类变化。最新探针从与本次内核同包的模块树加载 TIPC，并核对该文件的来源和 SHA-256。试验恢复到 V9 后，三个 B 槽哈希及文件系统检查均通过，第一槽 SIM 重新读到已注册。[内核记录](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T124833.HkFwE5/r53-tipc-loader-oops.log) · [V9 回退](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T124833.HkFwE5/r53-tipc-loader-oops-v9-return.log) · [V9 SIM 状态](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T124833.HkFwE5/r53-tipc-loader-v9-radio-reference.log)

重新构建的 Linux 7.2.8 和配套模块在实体启动 `8416a8fb-6d7f-4aaa-8050-0efd09a13335` 一起加载。普通 `radio` 用户通过限制后的 RDM 套接字完成本机 TIPC 消息往返。两个原厂 QCRIL 实例注册后保持 30 秒。HIDL 1.6 客户端收到 `RIL_CONNECTED` 后保持 Binder 连接，随后 Sailfish oFono 读到两个槽位并保持至少 12 秒。两槽为已供电、离线且未识别 SIM。原厂客户端尝试连接 `/dev/socket/netmgr/netmgr_connect_socket`，该路径尚无监听进程。退出后卸载 TIPC、关闭 MPSS 并删除内存 EFS 副本。[内核配置](halium-radio-tipc-kconfig.fragment) · [本机通信](../../../../work/marble-mainline/strict-halium/r53-camera-tipc-physical-20261212T131444.fIyCDt/r53-integrated-tipc-local-physical-retry.log) · [QCRIL、oFono 和数据管理套接字](../../../../work/marble-mainline/strict-halium/r53-camera-tipc-physical-20261212T131444.fIyCDt/r53-integrated-tipc-qcril-ofono-physical.log)

该启动使用同次构建的 Type-C 和 WLAN 模块复测 UFS、内屏唤醒、两次 Wi‑Fi HTTPS 200，以及实体 USB MTP 文件往返和 ECM 恢复。原版相机的 1600×1200 MP4 复验解码出 129 帧 H.264 与 88 个 AAC 缓冲。试验后恢复独立根的原无线电包，按顺序停止相机、振动及 Android 系统，回到 V9 并核对三个 B 槽哈希和 `userdata` 文件系统。[四项回归](../../../../work/marble-mainline/strict-halium/r53-camera-tipc-physical-20261212T131444.fIyCDt/r53-integrated-tipc-core-verdict.log) · [录像复验](../../../../work/marble-mainline/strict-halium/r53-camera-tipc-physical-20261212T131444.fIyCDt/r53-integrated-tipc-camera-video-live-readback.log) · [V9 回退](../../../../work/marble-mainline/strict-halium/r53-camera-tipc-physical-20261212T131444.fIyCDt/r53-integrated-tipc-v9-return.log)

实体启动 `80c9b145-9943-493c-8da6-ee30dc7bf73d` 联合运行原厂 `netmgrd` 与两槽 QCRIL。数据管理进程使用独立网络命名空间，通过专用通道取得真实 QRTR 和 TIPC 套接字。上线观察期间，QMI 实际读到基带 `online`、第一物理槽 SIM 存在，以及 USIM 应用 `ready`。Sailfish oFono 的观察窗口仍返回 SIM 未就绪，网络注册未通过。本次独立根使用的是此前测试保留的 HIDL 1.2 配置，后续需验收项目提供的 1.5 配置和响应解析。[联合启动](../../../../work/marble-mainline/strict-halium/r53-camera-tipc-physical-20261212T135215.x2VDGb/r53-qrtr-netmgr-joint-ofono-online.log) · [实体 SIM 与基带状态](../../../../work/marble-mainline/strict-halium/r53-camera-tipc-physical-20261212T135215.x2VDGb/r53-live-uim-slot-readback.log) · [实际 oFono 配置](../../../../work/marble-mainline/strict-halium/r53-camera-tipc-physical-20261212T135215.x2VDGb/r53-current-ofono-radio-config.log)

### R53 原厂 GNSS 和振动服务

在同一真机系统上启动原厂 `gnss_service`，标准 `android.hardware.gnss.IGnss/default` 注册并经 Binder 返回 AIDL 版本 1。QTI 扩展未出现。探针结束后服务和 MPSS 正常退出。[真机 GNSS AIDL](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T032303.nuEXjM/r53-halium-gnss-standard-aidl.log)

Android 12.1 原厂 GNSS 的 AIDL 版本 1 缺少实际定位所用的方法。同一个厂商进程通过受限的主机 QRTR 通道注册完整的 GNSS HIDL 2.1。GeoClue 0.3.2 的发现兼容层先查找真实的 2.1 接口，普通用户由该接口启动独立卫星定位。实体基带日志确认收到设置模式、启动及停止请求。GeoClue 进入搜星，50 秒内可见和已用卫星均为 0。试验恢复了位置设置及 ConnMan GPS 电源状态，并停止本次 GNSS 和 MPSS 进程。[官方 GeoClue 适配包](https://releases.jolla.com/releases/5.3.0.26/jolla-hw/adaptation-common/aarch64/aarch64/geoclue-provider-hybris-binder-0.3.2-1.11.1.jolla.aarch64.rpm) · [GeoClue 和清理读回](../../../../work/marble-mainline/strict-halium/r53-radio-props-physical-20261212T041743.5wZk2b/r53-halium-geoclue-registered-hidl21.log) · [基带请求](../../../../work/marble-mainline/strict-halium/r53-radio-props-physical-20261212T041743.5wZk2b/r53-gnss-hidl21-physical-requests.log)

原厂振动服务打开了主线 `spmi_haptics` 的实体输入节点，加载了原厂波形以及 AGM 的三个库。标准 AIDL 振动接口尚未注册，测试停在接口就绪检查。原厂二进制在注册前调用 AGM 设备初始化，后续需与 Audio HAL 一起检查 AGM 依赖。[振动进程和设备](../../../../work/marble-mainline/strict-halium/r53-bt-clock-physical-20261212T032303.nuEXjM/r53-haptics-agm-dependency.log)

基带标识对照启动中，主线驱动的实体节点接收了 120 ms 恒定力反馈，跟踪记录了驱动的播放及停止工作，随后卸载了探针模块。该结果覆盖内核至电机驱动，原厂振动接口仍处于上述 AGM 依赖阶段。[实体力反馈记录](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T043251.gf1XZQ/r53-baseband-haptics-physical-force-feedback.log)

相机冷启动 `50294384-c812-40ef-9a13-ee7c3f1c1b04` 上，使用 Qualcomm 公开的 Android 12 AIDL 振动实现接入主线 `spmi_haptics`。适配使用厂商 VINTF 已声明的 `IVibrator/vibratorfeature` 实例，Android 容器内的服务以系统 UID 1000 运行。Binder 拒绝了 0 ms 请求，120 ms 请求在驱动端实测 121.20 ms。随后普通用户通过 Sailfish NGFD 发送 `feedback_press`，其 Binder 插件驱动马达实测 21.67 ms。试验结束时恢复原 NGFD 配置，释放 Android 设备节点和试验模块。[Qualcomm Android 12 源码](https://github.com/LineageOS/android_vendor_qcom_opensource_vibrator/tree/1a1e0f178b3e899ab6162bc164baee9eaf72b33b) · [NGFD Binder 插件](https://github.com/mer-hybris/ngfd-plugin-droid-vibrator/tree/31d717bbbe22fa54bd897d673d4a7e1933b555d4) · [Android 接口和实体计时](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T095849.LPHnun/r53-vibrator-aidl-vibratorfeature.log) · [Sailfish 触觉回读](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T095849.LPHnun/r53-sailfish-ngfd-android-vibrator-readable-config.log)

`adaptation-marble-halium-vibrator-0.1-1.aarch64` 在独立 UFS 根安装后，开发启动目标先准备 Android AIDL 振动服务，再启动 Sailfish 用户会话。真机冷启动 `016876b3-1585-4027-861f-91006ce78ca3` 中，常规用户 NGFD 自动加载 Binder 插件，`feedback_press` 从唤起到驱动停止实测 25.02 ms。同一次启动通过了相机图标触控启动、实体取景，以及显示、UFS、Wi‑Fi 和 USB 复验。[振动适配](haptics/README.md) · [冷启动振动证据](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T102740.16a6Jh/r53-vibrator-service-v1-cold-readback.log) · [相机联合复验](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T102740.16a6Jh/r53-joint-vibrator-camera-cold.log) · [四项回归](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T102740.16a6Jh/r53-joint-vibrator-camera-core.log)

### R53 无线电身份对照与相机接口

在保留内核和 initramfs 的候选 FIT 中写入 V9 的两个 Android 引导参数。真机回读 `ro.baseband=msm` 和 `ro.hardware=qcom`。主 QCRIL 进程通过了策略编译，但在延长的试验窗口内没有创建 `rild0`，日志显示外围管理服务不可用。同一启动的 UFS 独立根读回、配额以及 HWC2 熄屏唤醒通过。WLAN 原厂 HAL 建立了 `wlan0`，但原厂 supplicant 控制套接字未就绪。这组参数作为诊断候选保留。[无线电属性读回](../../../../work/marble-mainline/strict-halium/r53-radio-props-physical-20261212T041743.5wZk2b/r53-v9-radio-property-readback.log) · [主 QCRIL 日志](../../../../work/marble-mainline/strict-halium/r53-radio-props-physical-20261212T041743.5wZk2b/r53-msm-qcril-primary-diagnostic.log) · [四项回归记录](../../../../work/marble-mainline/strict-halium/r53-radio-props-physical-20261212T041743.5wZk2b/r53-radio-properties-core-verdict.log)

在下一次真机冷启动中，仅保留 `androidboot.baseband=msm`，Android 回读 `ro.hardware=unknown`。同一次启动的四项联测通过。原厂 HWC2 熄屏和唤醒，UFS 根及独立家目录读回，两次 WLAN HTTPS 200，实体 USB MTP 上传、下载和清理，以及同一 boot ID 的 ECM 恢复均有记录。[单变量属性读回](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T043251.gf1XZQ/r53-baseband-only-readback.log) · [真机四项联测](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T043251.gf1XZQ/r53-baseband-only-core-verdict.log)

在四项联测通过的启动中，原厂双卡 RIL 的两个 HIDL 1.6 实例通过十秒稳定性检查。恢复 V9 的 `radio:radio` 账户后，Sailfish oFono 按 UID/GID 1001 运行。延迟 oFono 启动、选择 HIDL 1.2 以及禁用 IMS 的对照均复现连接后的窗口消失或厂商进程异常。直接使用 QMI 请求基带上线也收到 `DeviceNotReady`。改用隔离的 tmpfs 文件保留两次打开之间的 EFS 影子写入后，结果一致，两次均恢复离线并停止 MPSS。[RIL 稳定性](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T043251.gf1XZQ/r53-baseband-only-qcril-lifecycle.log) · [oFono 对照](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T043251.gf1XZQ/r53-baseband-ofono-ims-control.log) · [QMI 上线](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T043251.gf1XZQ/r53-baseband-qmi-online-card-status.log) · [内存文件对照](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T043251.gf1XZQ/r53-baseband-qmi-online-with-isolated-ram-files.log)

主线 IPA 初始化及 MPSS 到 IPA 的启动握手通过。使用从本机 V9 只读提取的整套固件时，QMI 能识别物理第一槽的 SIM，逻辑卡状态仍显示未就绪。用原厂 TFTP 和私有 RFS 在另一轮冷启动中复测，基带持续报告 `shutting-down`。随后以可写 EFS 内存副本复测，实际观察到两次打开、三次读取和一次写入，IPA 枚举了 `rmnet_ipa0`，基带仍离线。私有 ModemManager 诊断发现 QRTR 节点及 IPA 网卡，未建立 modem 对象。[IPA 与 V9 固件](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T051101.sCiHgw/r53-installed-v9-firmware-ipa-handshake.log) · [SIM 上电诊断](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T051101.sCiHgw/r53-installed-v9-firmware-uim-power-verdict.log) · [原厂 TFTP 冷启动](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T052320.VcjXA9/r53-stock-oem-tftp-cold-first-verdict.log) · [IPA 与 EFS 实测](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T052320.VcjXA9/r53-v9-firmware-mm-private-udev.log)

同一次 R53 启动也测试了社区配方固定的完整 `v20261008` 固件。归档通过配方的 SHA‑512 校验。MPSS 正常启动，RMTFS 在内存副本上重复得到相同的读写计数，但 13 次上线请求都返回 `DeviceNotReady`。结束时 MPSS 已停机，EFS 内存副本已清理。蜂窝入网、通话、短信和数据传输仍待验收。[固件配方](https://github.com/iLtanaka/pmaports/blob/c8dafb0aedb685b61387c879c246fc46bc49b98c/device/testing/firmware-xiaomi-marble/APKBUILD#L78-L85) · [实体联测](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T052320.VcjXA9/r53-pmaports-v20261008-firmware-ipa-verdict.log)

V9 对照确认第一槽有 SIM 且已注册，正在使用的 `modem.mdt` 与 R53 试验用的 `modem_b` 文件摘要一致。V9 的四个 EFS 种子分别与对应实体分区一致。R53 随后按 V9 的启动顺序，在两槽 QCRIL 进程共享的临时目录加入原厂 SQLite 数据库和 385 个只读运营商配置文件。两槽通过 HIDL 1.6 注册，随后仍在 oFono 接入时退出。日志记录外围管理服务注册失败和厂商线程的 SIGABRT。同期定位试验补齐原厂 `loc_launcher`，普通用户经 HIDL 2.1 请求搜星。70 秒内可见卫星为 0，探针以未取得新卫星定位结束并恢复设置。[V9 EFS 对照](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T052320.VcjXA9/returned-v9-modem-implementation.log) · [真机 RIL](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T055047.VtexCH/r53-v9-radio-init-state-ofono-verdict.log) · [真机 GNSS](../../../../work/marble-mainline/strict-halium/r53-baseband-only-physical-20261212T055047.VtexCH/r53-v9-loc-launcher-gnss-verdict.log)

在含有两项引导参数的诊断启动中主动请求运行原厂 CamX 相机提供者。进程加载原厂库后，在获取 request manager 时退出，未注册 HIDL CameraProvider 2.7。主线的两个 CCI 控制器在当前设备树中关闭，当前系统未枚举摄像设备。探针随后停止原厂服务。申请相机帧前仍需接入与原厂 CamX 兼容的内核接口。[相机内核及厂商清单](../../../../work/marble-mainline/strict-halium/r53-radio-props-physical-20261212T041743.5wZk2b/r53-halium-camera-vendor-readiness.log) · [实体 CamX 启动日志](../../../../work/marble-mainline/strict-halium/r53-radio-props-physical-20261212T041743.5wZk2b/r53-halium-stock-camera-hidl-start.log)

采用 V9 固定版本的 CamX 内核源码做主线交叉编译。DMA heap 内核分配接口在 7.2.8 的 ARM64 构建中通过对象编译。外置模块的 request manager 和非保护模式内存管理源文件也进入对象编译，整模块仍缺 GPIO 和 IOMMU 等接口移植。这轮编译使用隔离的构建目录。[DMA heap 接口](camera-camx/linux-7.2.8-dma-heap-kernel-api.patch) · [ARM64 对象验收](../../../../work/marble-mainline/strict-halium/r53-camera-compat/dma-heap-kernel-api-verdict.log) · [相机外置模块编译记录](../../../../work/marble-mainline/strict-halium/r53-camera-compat/stock-camera-mainline-nonsecure-heap-build.log)

### R53 Android Camera3 后置超广角

`53-camera` 将已验证的 CAMSS、CCI、PM8008J 和 IMX355 支持合入 R53 的 Linux 7.2.8 内核。同次构建核对了现有音频、无线和启动模块的 1,027 项内核符号引用。候选沿用 M16T、Goodix 下降沿、蓝牙及 NFC 板级配置。实机临时启用相机后，后置超广角读到芯片 ID `0x0355`，V4L2 从 CAMSS 取得四帧带单调硬件时间戳的 `3280×2464` RAW10 色条。[组合内核及符号回读](../../../../work/marble-mainline/strict-halium/r53-camera-compat/combined-camera-module-imports.log) · [真机 RAW10 帧](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T070654.TkVnKC/r53-combined-imx355-bars-timestamp-verified.log)

在 Android 12.1 的 Camera3 进程中，libcamera 的软件 ISP 将实际 RAW10 转换为 sYCC NV12，返回三帧经过色条核验的 `1280×720` 缓冲区。JPEG 请求复用同一软件 ISP 的双平面 DMA 缓冲，三张 `1280×720` JPEG 均通过 Android BLOB 尾部、全图解码、色条及快门时间戳检查。探针仅输出图像统计。预览与拍照两次均观察到首帧为黑，随后三帧有效。[NV12 和时间戳](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T073331.rT8tEA/r53-android-camera3-nv12-frame-sequence.log) · [JPEG 解码](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T073331.rT8tEA/r53-android-camera3-jpeg-blob-decode.log)

原厂 CameraProvider 2.7 在私有挂载中加载同一个 Camera3 模块，通过真实 HwBinder 注册 `legacy/1`。Sailfish 探针在该接口上注册回调、读到一个 Camera3.3 设备并取得 54 项静态元数据。试验停止临时服务，核对原厂模块哈希并卸载相机覆盖。同一冷启动也读回了独立 UFS 根、家目录及配额，HWC2 熄屏唤醒、两次 WLAN HTTPS 200、USB MTP 文件校验及 ECM 回连通过。[原厂 Provider 回读](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T073331.rT8tEA/r53-android-camera3-stock-provider-first.log) · [同一启动四项复验](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T073331.rT8tEA/r53-camera-combined-core-verdict.log) · [Android 相机 HAL](https://source.android.com/docs/core/camera)

下一次冷启动 `a5696042-d16e-4bb0-9b9d-012978b4ed71` 使用 GSI 已有的原版 `minimediaservice` 注册 `media.camera`。普通用户通过 `libdroidmedia` 启动预览，收到四帧通过色条检查的 `1280×960` 图像。相机 HAL 把同一路 NV12 输出分给两个 YUV 缓冲和 JPEG 流，按 Android 图形映射器返回的实际步幅与色度顺序写入。退出时清空仍在等待 ISP 元数据的请求，随后移除临时服务和相机设备树覆盖。Jolla Camera 界面、实际取景曝光和其他镜头仍待验收。[普通用户预览和退出](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T080012.LZylr4/r53-camera-preview-mapper-stop-verdict.log) · [Sailfish 多媒体架构](https://docs.sailfishos.org/Reference/Core_Areas_and_APIs/Multimedia/)

### R53 GStreamer 预览与 Iris 编解码器

补载同次内核构建的 `videocc-sm8450`，并使用原厂 Vendor 中 SHA‑256 已核对的 `vpu20_4v.mbn` 后，真机主线 Iris 驱动注册出解码器和编码器。V4L2 回读解码器的 H.264、HEVC、VP9 输入，以及编码器的 NV12 和 Q08C 输入。下一次启动将实体 Iris 节点映射到 Android Codec2 所用的 `/dev/video32` 和 `/dev/video33`。原厂 Codec2 打开了解码设备，查询 Q12C 帧尺寸失败，随后原厂进程在错误处理线程崩溃。实体编解码及 Android 默认 Codec2 实例仍待验收。[Iris 联合时钟实测](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T080012.LZylr4/r53-physical-iris-with-video-clock.log) · [Android 节点及服务回读](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T082632.vLEHtC/r53-android-camera3-gst-preview-stock-codec2-iris-devices.log)

相机专用 GStreamer 入口复用 5.3.0.26 正式插件的 DroidMedia 摄像源和显示组件。由普通用户运行，`1280×960` NV21 路径实际收到五帧并正常到达 EOS。测试同时配置 `3272×2464` JPEG 流，由同一个软件 ISP 给预览和拍照提供源帧。CCI 空闲挂起延迟在试验中从 1000 ms 调为 20 ms，快速重配时的 I²C 超时消失。停止时拒绝迟到帧进入已停止的 ISP，临时服务、CCI 设置和相机覆盖均已恢复。[GStreamer 真机预览与退出](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T082632.vLEHtC/r53-android-camera3-gst-camera-only-cancel-late-events.log) · [相机入口源码](../halium/peripherals/gst-droid-camera-only.c)

### R53 原版 Jolla Camera 前台取景

实体冷启动 `ae5f962d-e80b-451f-b219-abf0cc9c6737` 通过 Halium 的容器挂载选用 Android 自带的软件 Codec2。宿主保持三个 Binder 设备可见，容器继续报告 API 32，由原厂 OMX 和 Android 软件 Codec2 提供已注册的媒体服务。试验配置保存在独立 UFS 根，原厂 Vendor 的两个 VINTF 文件仍与其原始 SHA-256 一致。前一版启动覆盖把宿主 BinderFS 留在了私有命名空间，已改为在原 Halium 启动脚本中包含镜像挂载配置并复验。[软件配置源码](../halium/peripherals/phone-codec2-software-profile.sh) · [冷启动 Binder 与 VINTF 回读](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T091938.ZP7SUW/r53-codec2-software-cold-readback.log)

原版 Jolla Camera 以普通用户通过 Sailjail 进入 Lipstick 前台。完整发行版 GStreamer Droid 插件的相机、显示和编解码器注册均成功，默认预览取得一帧 `1600×1200`、2,880,000 字节的实际 IMX355 色条数据。验收只启动一个实例，检查前台 PID、seccomp 与 NoNewPrivs，退出后回收相机进程、Camera3 服务、设备树覆盖和时钟模块。此项覆盖后置超广角的 Halium 取景。正常曝光、其他镜头和 Iris 硬件录制仍待验证。[完整插件与前台回读](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T091938.ZP7SUW/r53-android-camera3-sailfish-app-stock-plugin.log)

随后在同一启动用 Goodix 事件触发原版相机屏幕快门。Wayland 记录了对应的按下与松开，GStreamer 完整解码了应用写出的 `3272×2464` 照片。照片来自传感器的硬件色条模式，测试相册挂载在临时内存目录，退出时被清理。该次启动在拍照之后再次通过内屏熄屏唤醒、独立 UFS 根和家目录配额读回、两次 Wi‑Fi HTTPS 200、实体 MTP 文件往返和 ECM 复连。[快门和 JPEG 回读](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T091938.ZP7SUW/r53-android-camera3-sailfish-app-touch-jpeg-direct-log.log) · [同次启动四项复验](../../../../work/marble-mainline/strict-halium/r53-camera-physical-20261212T091938.ZP7SUW/r53-camera-app-capture-core-verdict.log)

### R53 独立系统相机服务冷启动

`adaptation-marble-halium-camera-0.1-2.aarch64` 安装在独立 UFS 根。相机启动配置沿用同一内核和 initramfs，通过设备树启用 IMX355。首版单元挂在本启动未使用的 `graphical.target`，现由实际的 `marble-halium-development.target` 拉起。实体冷启动 `50294384-c812-40ef-9a13-ee7c3f1c1b04` 自动就绪，通过 Goodix 打开应用抽屉并点中相机图标后，原版 Sailjail 会话取得 `1600×1200` 预览数据，退出时应用进程被清理。上一次启动已验证相机服务先于 Android 容器停止，冷回 V9 后 B 槽三个引导哈希一致且 `userdata` 为 clean。[冷启动服务](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T095849.LPHnun/r53-camera-service-v2-cold-readback.log) · [真机抽屉与预览](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T095849.LPHnun/r53-camera-service-v2-drawer-cold.log) · [上一次有序回退](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T094658.1XQW1I/ram-return.log)

同一次相机冷启动在相机服务运行期间复测了内屏熄屏与唤醒、UFS 独立根及原版家目录配额、两次 Wi‑Fi HTTPS 200，以及实体 MTP 文件往返和 ECM 恢复。[合并冷启动四项回归](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T095849.LPHnun/r53-camera-service-v2-cold-core.log)

### R53 Android 软件编码录像诊断

普通用户的 DroidMedia 缓冲队列收到实体 IMX355 色条帧，Android `c2.android.avc.encoder` 成功协商 1280×960、30 fps。首次启动编码时，系统调用跟踪确认 `mediaswcodec` 在已连接本地套接字上的 `recvfrom` 收到 SIGSYS。通过针对实测参数的单文件策略绑定，并将 `system` DMA 堆节点临时交给编解码服务，输出缓冲池创建成功，录像启动返回。等候窗口仍未收到 H.264 帧，停止录像触发了探针超时。早期重挂载一度使容器 `/dev` 变为只读，已恢复读写。原始策略哈希和临时设备清理均已核验。[SIGSYS 跟踪](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T110925.T24DzP/r53-encoded-avc-syscall-trace.log) · [挂载恢复](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T110925.T24DzP/r53-swcodec-dev-mount-restoration.log) · [编码缓冲池](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T110925.T24DzP/r53-swcodec-successful-pool-recorder-stage.log) · [启动与停止证据](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T110925.T24DzP/r53-camera-avc-recorder-stage-verdict.log)

冷启动 `34f9f710-8f8c-4873-8fee-41e83343ca63` 使用 Android NDK 的 `AMediaCodec` 字节缓冲接口，先编码 14 帧测试图，再把同样数量的实体 IMX355 色条帧经 DroidMedia 取景转换为 I420 输入。两轮均实际编码 14 帧 AVC，返回关键帧、编码配置和 EOS，退出后核对原策略哈希并清理临时设备。标准相机界面的录像入口仍需接通这条路径。[Android NDK MediaCodec](https://developer.android.com/ndk/reference/group/media) · [编码对照](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T113546.qWEwM1/r53-android-ndk-avc-fixture-icu.log) · [真机画面编码](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T113546.qWEwM1/r53-android-ndk-avc-camera-frames.log)

同一真机启动将 14 帧实体相机色条写入 1280×960 H.264 MP4。Sailfish 普通用户通过 GStreamer 从临时文件完整解码了 14 帧，之后清理了文件和编码设备。独立探针确认 libhybris 可以在 Sailfish 普通用户进程内创建并释放同一个 Android AVC 编码器。关机恢复到 V9 后，B 槽三个引导分区的哈希全部一致，`userdata` 状态为 clean。[编码和封装探针](../halium/peripherals/probe-android-avc.c) · [实体 MP4 复播](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T113546.qWEwM1/r53-android-ndk-avc-camera-mp4-playback.log) · [libhybris 接口回读](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T113546.qWEwM1/r53-hybris-mediandk-load.log) · [V9 回退](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T113546.qWEwM1/r53-ndk-avc-mp4-v9-return.log)

实体启动 `20b97f9a-03f6-4894-bad2-c998741379ae` 使用由 5.3.0.26 对应源码重建的 GStreamer Droid 插件。适配通过 libhybris 使用 Android AVC 编码器，保留原相机的取景、AVC 视频出口和停止流程。摄像源探针经视频出口封装 MP4，送出的 15 帧全部解码，含关键帧及 AVC 配置。[插件补丁](camera-libcamera/gst-droid-20261102-preview-avc.patch) · [摄像源和 MP4 回读](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T120703.h4Tnc6/r53-gst-droid-android-avc-mp4-physical.log)

原版 Jolla Camera 在 Sailjail 内使用同一插件。两次 Goodix 输入到达前台应用并触发开始和停止，应用保存的 MP4 解码出 125 帧 H.264 和 89 个 AAC 音频缓冲。试验采用 IMX355 硬件色条和临时 PulseAudio 静音源，退出时恢复相机设置、录音源和 Android 编码资源。同一次启动随后通过显示、UFS、Wi‑Fi HTTPS 和 MTP／ECM 回归。冷回 V9 后三个 B 槽哈希仍一致，`userdata` 无 ext4 错误。[原版触控录像](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T120703.h4Tnc6/r53-stock-camera-android-avc-touch-video-preset.log) · [同次启动四项回归](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T120703.h4Tnc6/r53-stock-camera-video-core-verdict.log) · [V9 回退](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T120703.h4Tnc6/r53-stock-camera-video-v9-return.log)

`adaptation-marble-halium-camera-0.1-3.aarch64` 已安装在独立 UFS 根。冷启动 `166b20c8-bfa5-4383-98a2-4aff8792c47c` 自动启动 Android 软件 AVC 编码服务，普通用户会话读到包提供的编码选项。原版相机进程加载安装文件，通过两次 Goodix 输入保存 1600×1200 MP4，完整解码 127 帧 H.264 及 90 个 AAC 音频缓冲。随后从普通启动抽屉打开相机，通过实体取景和进程清理，并再次通过四项核心回归。[RPM 安装核对](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T122938.Pc6z03/r53-camera-avc-package-install.log) · [冷启动触控录像](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T123237.VqE8Ka/r53-camera-avc-cold-installed-touch.log) · [启动抽屉](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T123237.VqE8Ka/r53-camera-avc-cold-installed-drawer.log) · [四项回归](../../../../work/marble-mainline/strict-halium/r53-camera-service-physical-20261212T123237.VqE8Ka/r53-camera-avc-cold-core.log)

## Sailfish 主系统经 Halium WLAN 联网

R28 真机用原厂 Wi-Fi HAL 和 supplicant 完成了接入、DHCP、DNS 和 HTTPS。该次 HTTPS 请求从 Android 网络命名空间发出。为让 Sailfish 应用共用链路，[转发脚本](phone-halium-wlan-uplink.sh) 在原厂链路已连接时建立一对虚拟以太网接口，由 ConnMan 通过 DHCP 获取 IPv4 地址、默认路由和 DNS。NAT 和转发规则位于 Android 命名空间。USB 控制链路保留在 Sailfish 主系统。

在运行原厂 Android API 32 的 R31 可写根 QEMU 副本中，测试使用隔离的虚拟上游。真实 ConnMan 获取了地址和 DNS，Sailfish 进程用域名取得测试文件，上游计数器确认数据包经 Android 命名空间转发。直接释放时移除了路由和 NAT，并还原了原有转发设置。[ConnMan 和转发验证](../../../../work/marble-mainline/strict-halium/halium-wlan-uplink-qemu/uplink-roundtrip-native.log)

[systemd 单元](../halium/peripherals/marble-halium-wlan-uplink.service) 使用本次启动已核验的租约。在虚拟回归中删除租约文件后，停止 `droid-hal-init.service` 仍会先释放转发，移除临时接口和状态，保留原控制路由。真机上的 Sailfish 应用联网和掉线重连待验收。[服务启停验证](../../../../work/marble-mainline/strict-halium/halium-wlan-uplink-qemu/uplink-service-lifecycle.log)

单独重启 `droid-hal-init.service` 会遇到原挂载周期留下的属性套接字。停止 `mount-android.service` 一并清理后，再启动 `droid-hal-init.service` 会重新挂载并恢复 Android API 32。[重启诊断](../../../../work/marble-mainline/strict-halium/halium-wlan-uplink-qemu/uplink-android-reopen-detail.log) · [完整挂载周期验证](../../../../work/marble-mainline/strict-halium/halium-wlan-uplink-qemu/uplink-android-mount-cycle.log)

### R31 的 DHCP 租约服务

`adaptation-marble-halium-wlan-uplink-0.1-2.noarch` 在原厂 supplicant 已关联后，通过 Android 网络命名空间中的 DHCP 客户端获取 IPv4 地址、网关和 DNS，并将租约交给 Sailfish 的转发链路。匹配 R31 真机启动包的六个 Linux 模块和私有 nftables 运行库随独立归档核验。经确认的 R31 独立根使用 `/var/lib/marble-halium/wlan/assets/` 存放归档内容，服务为 `marble-halium-wlan-uplink.service`。[构建入口](../halium/peripherals/build-wlan-uplink-rpm.sh) · [安装核验](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/install-v2.log) · [模块来源](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/r31-module-provenance.log)

原版 ConnMan 启动后，转发接口出现时曾卡在 IPv6 legacy iptables 的表遍历。为同一虚拟内核补载配套的 `xt_multiport`、`iptable_mangle` 和 `ip6table_mangle` 后，Sailfish 原版 ConnMan 启动流程通过实际 DHCP 取址。租约无变化时保留原接口，DNS 变更后可用新地址解析，释放后重新取址和访问上游也通过。停止 Android 时，systemd 先退出租约和转发，虚拟控制路由保持可用。预检保留了已有 IPv4 地址，并拒绝加载被改动的运行文件。[表遍历诊断](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/connman-uplink-pc.log) · [模块回读](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/connman-qemu-filter-modules.log) · [原版 ConnMan 回归](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/wlan-lease-stock-filter.log)

[主线配置](halium-kconfig.fragment) 指定内建的 IPv4/IPv6 legacy mangle 表、multiport 和原版策略所用的 IPv6 rpfilter。固定的 7.2.8 源码与 SDE 补丁通过 Kbuild `olddefconfig`，四项均解析为 `y`。真机 R31 当前启动镜像的模块清单缺少对应的 mangle 模块，普通图形会话的网络验收仍需验证配套的主线内核。[配置解析](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/connman-kernel-config-recovered.log) · [ConnMan 的表遍历实现](https://github.com/sailfishos/connman/blob/master/connman/src/iptables.c#L477)

R32 重新构建了 Linux 7.2.8 Image、Marble 设备树和完整模块树。最终输出关闭 DWARF，生成配置的差异限于调试信息。使用同次构建的六个转发模块重打 `adaptation-marble-halium-wlan-uplink-0.1-3.noarch`，原版 ConnMan 在该内核上加载了 IPv4/IPv6 multiport 和 IPv6 rpfilter 规则。QEMU 从可写根启动原厂 Android API 32 和 BinderFS，再次完成 DHCP 取址、续租时更新 DNS、释放、重新获取租约和按依赖顺序停止。控制路由全程可用。[内核校验](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/connman-kernel-build-validation.log) · [配置差异](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/connman-runtime-config-diff.log) · [联网包校验](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/kernel-wlan-package/SHA256SUMS) · [同次 QEMU 联网回归](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/kernel-qemu-stock-firewall-lifecycle.log)

R32 的真机临时 FIT 和 Android v4 传输包沿用实测载入地址及 B 槽校验流程。启动器 `--check 32` 已验证传输包、启动清单和构建机上的 6 GiB 可写根。当前 Mac 缺少真机 USB 枚举，R32 上机、实体显示与触控、真实 WLAN 和 USB 数据仍待验收。[真机启动包预检](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/r32-sidecar-launcher-check.log) · [连接记录](../../../../work/marble-mainline/strict-halium/halium-wlan-lease-qemu/r32-hardware-availability.log)

## USB 数据通道的 QEMU 回归

同一套 Linux 7.2.8 与 Sailfish OS 5.3.0.26 启动原厂 Android API 32 后，由普通用户运行原版 `buteo-mtp-qt5-0.9.14-1.12.3.jolla.aarch64`。主线的虚拟 USB 控制器把四个 FunctionFS 端点连到来宾的 USB 主机栈，libmtp 在两次独立枚举后均通过上传、下载和删除。两次下载的 SHA‑256 都与原始文件一致。临时 gadget、控制器和文件已清理，原启动 ID 的控制会话仍在线。[首次传输](../../../../work/marble-mainline/strict-halium/usb-mtp-qemu/mtp-qemu-roundtrip.log) · [重新枚举后的传输](../../../../work/marble-mainline/strict-halium/usb-mtp-qemu/mtp-qemu-reconnect.log) · [会话检查](../../../../work/marble-mainline/strict-halium/usb-mtp-qemu/mtp-qemu-control-after.log)

当前用户态包含官方 `usb-moded` 和 Buteo。镜像的动态模式目录只有通用开发者模式，Marble 的 MTP 模式选择、实体 DWC3 枚举和拔插恢复仍待实机验收。Sailfish 的正常模式由 `usb-moded` 响应 USB 状态，Buteo 负责传输。[Sailfish USB 组件关系](https://docs.sailfishos.org/Reference/Architecture/)

同次启动使用 Android 12.1 自带的 `adbd` 通过 FunctionFS 完成 USB 往返。先确认 `ro.secure=1` 和 `ro.adb.secure=1`，再以不同的临时主机密钥分别验证拒绝和接入。获授权连接以 UID 2000 执行 Android shell，回读 API 32，并通过文件上传、下载和清理。排查发现虚拟夹具将 FunctionFS 父目录建成了 `0700`，使已经降权的 `adbd` 找不到控制端点。修正父目录遍历权限后，ADB 仍保留密钥认证和端点访问权限。退出时核对了服务停止、临时密钥目录与 gadget 清理。[权限定位](../../../../work/marble-mainline/strict-halium/usb-mtp-qemu/adbd-namespace-comparison.log) · [认证和传输](../../../../work/marble-mainline/strict-halium/usb-mtp-qemu/adb-qemu-authenticated.log) · [清理核对](../../../../work/marble-mainline/strict-halium/usb-mtp-qemu/usb-cleanup-after.log)

### 正常 MTP 模式适配

`adaptation-marble-halium-mtp-0.1-2.noarch` 为官方 `usb-moded` 提供 Marble 主线 DWC3 的 ConfigFS 和 MTP 配置，沿用 Sailfish 的登录身份、设备锁和系统策略。启动前检查 UDC 占用。停止时按本次启动记录的 ConfigFS gadget 身份释放控制器，并根据 FunctionFS 端点属组从原用户会话停止 Buteo。[源码与构建入口](../halium/usb-moded/README.md) · [RPM 构建与哈希](../../../../work/marble-mainline/strict-halium/usb-moded-qemu/rpm-build-v2.log)

同一 Halium API 32 启动中，QEMU 从实际虚拟电源设备生成插拔事件。官方用户会话、设备锁和策略服务启动后，普通用户的模式请求在策略关闭 MTP 时被拒绝。策略开放后，`usb-moded` 启动 Buteo，完成上传、下载、哈希比对和删除。退回仅充电时清理了 MTP 端点，模拟拔线后系统报告 `undefined` 并保留原版的空充电 LUN。分别从未连接和活动 MTP 状态停止服务，均确认虚拟 UDC 已解绑、MTP 服务已退出。真机型号的充电事件来源、实体 UDC 交接以及接拔后的恢复仍待验收。[完整生命周期](../../../../work/marble-mainline/strict-halium/usb-moded-qemu/rpm-v2-full-lifecycle.log) · [虚拟机退出核对](../../../../work/marble-mainline/strict-halium/usb-moded-qemu/package-cleanup.log)

### R32 调试连接与 MTP 交接

`adaptation-marble-halium-mtp-0.1-3.noarch` 提供限时的设备端 systemd 单元。同一个 UDC 在已枚举的 ECM 和原版 `usb-moded` 间交接。恢复逻辑沿用 R13 真机验证过的解绑间隔，核对原 gadget 身份，再恢复网络地址。[RPM 校验](../../../../work/marble-mainline/strict-halium/r32-usb-handoff/rpm-final/SHA256SUMS) · [R13 实机交接](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/usb-mtp-cable-cleanup.log)

QEMU 从 R32 可写根启动 Android API 32。ECM 和 MTP 共用一个虚拟 USB 控制器，测试从虚拟 USB 主机侧分别发起真实的 HTTP 请求与 libmtp 文件往返。原版设备锁在缺少 `/dev/sailfish/home` 时拒绝 MTP。在专用 ext4 测试卷实际成为 `/home` 后，活动会话用户通过原版模式选择，由 Buteo 完成上传、下载、哈希比对和删除。限时窗口到期和注入的 `usb-moded` 启动失败，两种情况都重新枚举 ECM，并通过 HTTP 回读原来的 boot ID。[设备锁诊断](../../../../work/marble-mainline/strict-halium/r32-usb-handoff/handoff-lifecycle.log) · [来宾存储夹具](../../../../work/marble-mainline/strict-halium/r32-usb-handoff/native-home-fixture-complete.log) · [R32 交接回归](../../../../work/marble-mainline/strict-halium/r32-usb-handoff/handoff-lifecycle-final.log)

R32 实机仍待重新接入。要在原版设备锁授权下验收 MTP，需要核对当前 `/home` 块设备布局、实体 DWC3 枚举和同一次启动的 ECM 回连。[Sailfish 设备锁说明](https://docs.sailfishos.org/Support/Help_Articles/Device_Lock_and_Security_Code/)

R33 临时启动包将专用 `/home` 卷接入早期挂载流程。QEMU 已通过卷的自动挂载、`/dev/sailfish/home` 设备映射、跨冷启动读回及关机卸载。在随后一次冷启动中，原版设备锁和普通用户会话直接使用自动挂载的卷，MTP 上传、下载与删除均通过。窗口超时及 `usb-moded` 启动失败再次恢复了同一 boot ID 的 ECM。R33 沿用已校验的 R32 内核和现有独立根，并提供相同的 B 槽启动前核对。[家目录布局](PHONE-HALIUM-STAGE.md#原版设备锁使用的家目录卷) · [R33 家目录和 USB 联合验证](../../../../work/marble-mainline/strict-halium/r32-native-home/stock-mtp-lifecycle.log)


## R53 UFS 固化候选与离线升级回归

2026-12-12 生成了从现有 userdata ext4 读取 FIT 的 U-Boot 候选。新入口校验文件系统 UUID、
字节数和 SHA-256，保留 V9 B 槽副本的菜单入口；主机核对编译后的完整启动环境。
配套 7 个核心 RPM 使用当前 Linux 7.2.8 Image 的 KGSL、evdev、Type-C、WLAN 和转发模块，
显式持久模式在校验安装内容、真实 Android API 32、Binder、独立根和家目录及 HWC2 会话后解除临时试验时限。
本轮尚未把候选送到手机，也没有刷写启动分区。[候选、哈希与恢复顺序](UFS-BOOT.md)

相同内核的隔离 Sailfish 根副本通过旧资源核验、配套资源更新及重复安装。
活动进程和损坏的旧资源均被拒绝。结束后完整 e2fsck 只读复查通过，golden root 哈希未变。
另一隔离夹具验证模块与服务链接篡改拒绝；UFS 发布夹具通过重复读回、损坏副本和符号链接拒绝。
这些结果覆盖安装、校验和文件系统流程，未作为真机显示或脱机启动的证据。
[升级回归](../../../../work/marble-mainline/strict-halium/r53-ufs-boot/core-installer-qemu.log) ·
[文件系统复核](../../../../work/marble-mainline/strict-halium/r53-ufs-boot/core-installer-filesystem-audit.log) ·
[最终候选一致性](../../../../work/marble-mainline/strict-halium/r53-ufs-boot/persistent-candidate-validation.log)

该轮结束时真机处于旧的 `cd1c0b69-b477-4b40-aef5-5ec7a062a6b6` 启动：USB HTTP 在线，
Android 挂载超时，SSH 认证会话不可用，自动回退未完成。故障原因仍待取证，
需要实体重启后先回读 V9、B 槽哈希和独立根文件系统。
新 USB 2223 认证救援通道只在离线夹具验证，旧的当前启动没有它。
当时的 UFS 启动、持续运行和核心复验需要设备恢复后完成；后续结果见下。

## R53 UFS 启动与原版 Wi-Fi 界面

2026-12-13 实体启动 `33574606-d799-4749-8c24-a11cdd7df89c` 使用相同的
Linux 7.2.8 Image `54eafa9c…2020d0`，运行 Sailfish 5.3.0.26 和真实 Android API 32，
实际执行 AArch32，读回 16 个 Binder 和 3 个 Vendor Binder 服务。
临时 RAM 启动器直接读取已落盘 UFS FIT，无第二次 USB 内核下载；启动分区仍未刷写。
当前 FIT 与核心包摘要列在 [UFS 启动记录](UFS-BOOT.md)。

新的 `adaptation-marble-halium-wlan-station-0.2-2.aarch64` 使用原厂 Wi-Fi HIDL，
Android 12.1 supplicant 同时提供 HIDL 1.4 和标准 D-Bus；
原版 ConnMan 和 Jolla Settings 直接管理主系统的实体 `wlan0`。
HAL 和 supplicant 的实际进程使用 UID 1010、NET_ADMIN/NET_RAW、NoNewPrivs 和 seccomp，
本地控制器仅跟随 ConnMan 的真实 Powered 属性。
不再通过旧虚拟以太网和 NAT 为应用联网。
[实现和构建](wifi-control/README.md) ·
[原位进程及联网](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/after-durability-wifi.log)

早期双接口 supplicant 的扫描空掩码崩溃已修复。
0.2-1 冷启动曾先读取 root 的旧开启状态，再读取用户关闭状态，导致短暂启动 HAL；
0.2-2 仅在 ConnMan 启动前将全局初始状态设为关闭，用户存储字节保持不变。
新冷启动在用户存储加载后读到 Powered/Connected 为 false、rfkill 为 1、无地址及无关联，
控制器日志没有任何 HAL 启动记录。
[冷启动关闭状态](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/wifi-off-readiness.log)

在原版 Settings 前台，通过 Goodix event2 点击开启和保存的网络，完成真实关联、DHCP、DNS 及 HTTPS 200。
随后仓库通用界面套件在同次启动完成关闭、开启和保存网络重连：
逐次检查 D-Bus 属性与值，确认发送者 `:1.112` 对应 Settings PID 10477，
再核对 rfkill、IPv4、默认路径和 HTTPS 200。
套件恢复了原竖屏设置，保留网络连接。
[完整界面回归](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/generic-wifi-ui-suite.log) ·
[实际设置画面](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/wifi-settings-connected.png) ·
[错误 boot ID 拒绝](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/generic-probe-stale-boot.log)

同次启动在 uptime 1810.03 秒时保留同一 Lipstick PID 10089，网络后端及 ConnMan 重启次数均为 0，
89 个核心文件和 11 个链接与持久 bootstrap 一致，三个 B 槽分区哈希仍与 V9 基线一致。
其后再次通过实体关联及 IPv4 HTTPS 200，证明运行越过原 25／30 分钟试验时限。
[持续运行](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/cold-durability.log) ·
[核心包字节](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/current-core-bytes.log)

四项核心回归均在该 boot ID 上完成：独立 UFS 根与家目录的历史标记和配额读回；
原厂 HWC2／Adreno 内屏、120 Hz 时序、亮屏 240 个 TE 边沿及熄屏 0 个；
原版 Wi-Fi 界面的真实联网；实体 MTP 上传、下载、哈希和删除，之后恢复同次启动的 ECM。
USB 2223 救援口也已用固定主机密钥完成认证并进入 PID 1 挂载命名空间。
[根和家目录](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/r53-home-check.log) ·
[内屏 TE](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/panel-gpio86-te.log) ·
[MTP／ECM](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/stock-mtp-roundtrip.log) ·
[救援口](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/rescue-ssh-readback.log)

为后续固化只读保存了 A 槽 boot、vendor_boot、dtbo 原始分区，逐项核对容量与完整 SHA-256。
当前仍需实测 V9 副本加载、菜单和最终无电脑上电。
该轮之后继续修复蓝牙模块预载冲突与电量包的模块摘要不匹配，结果见下。
正常蜂窝注册及其余 V9 功能继续保持待完成状态。
[A 槽备份](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/slot-a-backups.log)

### 相同主线内核上的蓝牙与电量冷启动恢复

持久 bootstrap 把蓝牙模块生命周期交回已安装服务；重新从完整 7.2.8 构建取匹配模块，
并用相同头文件和符号表重建板级电源模块。
首次新包仍把同包 Bluetooth/ECDH 模块提供的符号列作预先存在的依赖，冷启动被核验器拒绝。
0.1-4 保留完整构建符号校验，运行前仅要求包外依赖已存在。
电量包 0.1-3 使用该次构建的原始和压缩模块摘要。
[匹配构建和生命周期](bluetooth/README.md)

实体冷启动 `d1f27d84-5dae-4e8c-9fa4-112b95d7959c` 自动启动原厂 HCI、bluebinder、
BlueZ 和电量服务，所有单元返回 success，失败单元数为 0。
蓝牙地址摘要与此前保存值一致；电量读到有效电压、容量及 USB 充电状态。
普通用户经 ConnMan/BlueZ 收到 14 个新设备发现事件，停止扫描后恢复蓝牙关闭。
同次启动通过原版 Wi-Fi 界面开启及 HTTPS 200，继而复验显示、UFS 配额及 MTP／ECM。
[冷启动状态](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v4/peripheral-cold.log) ·
[蓝牙发现](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v4/bluetooth-cold-discovery.log) ·
[完整核心回归](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v4/core-verdict.log)

原生槽位工具按同一 SHA-256 复用，并在真实 GPT 布局的隔离稀疏副本上验收：
非活动 A 槽拒绝写入；缺少内核槽位参数时自动判定拒绝；
显式标记活动 A 槽仅改变其成功位及主备 GPT CRC，B 槽不变，重复运行无变化。
真实手机当前只读检查主备 GPT 一致，并已保存原始 GPT 元数据；本阶段仍未写入 A 槽。
[原始状态](../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v4/boot-control-read-only.log) ·
[槽位隔离回归](../../../../work/marble-mainline/strict-halium/r53-wifi-control/boot-control-fixture.log)

### V9 RAM 回退未通过与设备树修正候选

V9 自动选择入口的 RAM 试验未在观察窗口恢复 USB，也未读回独立内核见证标记。
一次经过设备端口关联确认的 USB 复位仍未恢复，因此未将此轮记为回退通过，未进入 A 槽部署。
该轮随后通过手机端重启恢复；上午的新诊断结果见下。
[失败记录](../../../../work/marble-mainline/strict-halium/r53-wifi-control/ufs-v9-fallback-test.log) ·
[单次 USB 恢复观察](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-fallback-test/v9-usb-recovery-observe.log)

离线解析了与 B 槽逐字节相同的 Vendor Boot 和 DTBO 备份。
旧代码选择基础树 0 与覆盖 0，组合仍为 Cape 参考板；
匹配真实 Marble 模型、兼容串及 SoC ID 的组合为 Ukee 基础树 7 与 Marble 覆盖 32。
新工具合并板级片段和根属性，将独立 FDT 的 SHA-256 编译到 U-Boot 环境。
v4 的主线、V9 见证和跳转前诊断三份启动器均已编译，完整绑定及文件系统发布回归通过。
v4 尚未在手机执行，不能作为回退已恢复的证据。
[设备树来源](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-board-fdt/v9-fdt.SOURCE.json) ·
[v4 产物及下一步](UFS-BOOT.md#v4-的-v9-设备树修正)

### 临时 V9 会话的成功标记作用域

后续槽位隔离副本复现了原生 V9 服务的具体行为：固件 A 活动、内核参数为 B 时，
原版 `--mark-successful --repair-stale-backup` 拒绝标记非活动 B，磁盘字节不变。
v5 因此只在 V9 菜单分支请求本次启动屏蔽该服务，保留固件默认选择；主线分支进入 FIT 前清空参数。
使用 5.3.0.22 原版 systemd 生成器和共享库验证，只有指定单元产生 `/dev/null` 屏蔽链接，原单元文件不变。
三份 v5 启动器与完整清单绑定通过；上午实际诊断和跳转结果见下。
[槽位副本](../../../../work/marble-mainline/strict-halium/r53-wifi-control/boot-control-slot-policy-fixture.log) ·
[原版生成器](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-successful-runtime-mask.log) ·
[当前候选](UFS-BOOT.md#v5-的临时-v9-槽位策略)

### V6 当前固件设备树与真机准备阶段

2026-12-13 上午实体恢复 V9 后，B 槽三个哈希、槽位属性及文件系统检查通过。
v5 跳转前诊断成功，随后完整跳转停在 `Starting kernel`，未恢复 USB；实体重启再次返回原生 V9。
原生实际设备树确认基础树 7、覆盖 32，并包含静态合并树所缺少的当前 Gunyah、SCM 和 DDR 数据。
保留内存布局相同；动态数据差异尚不能证明完整失败原因。

v6 在 U-Boot 中保留本次 ABL 传入的设备树，不复用旧启动的动态数据。
主线 FIT、Image、bootstrap 和核心包未改变，三份启动器与文件发布包完整绑定通过。
精简输出的真机诊断记录当前固件 FDT、板型准备和 `bootm prep` 成功，明确停在内核跳转之前。
随后原生 V9 以 boot ID `2d704cd6-e05a-45fb-8901-7b8a4ff92c72` 返回，B 槽哈希及 GPT 属性相同，
`userdata` 为 clean 且错误计数为 0。完整链式启动尚未通过，引导分区及 GPT 尚未刷写。
[真机准备结论](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-preparation-physical-zc97grgp/verdict.log) ·
[返回槽位](../../../../work/marble-mainline/strict-halium/r53-wifi-control/v9-preparation-physical-zc97grgp/returned-slots.log) ·
[候选与剩余验收](UFS-BOOT.md#v6-保留本次固件设备树)
