# Marble v9 外设离线适配

这套覆盖包从固定 SHA-256 的 v9 RPM 中选取设备文件，面向当前 Sailfish 5.3.0.26 Halium 候选根目录。构建器验证现有生产内核 `da49d71e…`、模块 CRC 和模块间导入，保留 v9 的加载顺序。生成的覆盖包无 systemd 启用链接，也不包含开机槽位、USB、图形或用户数据策略。

## 构建

在 ARM64 Linux 上使用 Python 3.11 以上版本、`rpm2cpio`、GNU cpio、kmod 和 GNU tar。最后的参数是所选外设，省略时构建 Wi-Fi、音频和蓝牙。音频会同时带入它依赖的 Wi-Fi 初始化路径。

```bash
platforms/xiaomi/marble-sailfish/halium/peripherals/build-profiles.py \
  "$MARBLE_V9_RPM_REPO" \
  work/marble/matched-kernel-pidns/Image \
  work/marble/matched-kernel-v1/Module.symvers \
  work/marble-halium/peripherals-overlay wifi audio bluetooth
```

`overlay.tar.gz` 是供候选根目录合并的覆盖包。`SOURCE` 记录原始 RPM、内核和模块计数，`SHA256SUMS` 与 `module-audit.log` 用于校验。合并时若候选根目录已经有全部 v9 模块，请保留完整的 `lib/modules` 并在组装完成后重建索引。

对于已经启动、具备完整模块的 `.26` RAM 候选根，先在主机生成会话用归档。转换器验证整个输入归档的 SHA-256，保留文件的原有 UID/GID 和权限，省略目录元数据和 `lib/modules`。将输出复制到手机后，用命令打印的哈希校验，再解包到已确认的 tmpfs 根。直接从 macOS 上解包后重打 tar 会改变文件所有者，也可能覆盖 RAM 根目录的元数据。

```sh
python3 ../parity/build-live-overlay.py "$OVERLAY_BUILD_DIR" "$LIVE_OVERLAY_TAR"
```

## 实机验收入口

| 外设 | 复用路径 | 首次验收 |
| --- | --- | --- |
| Wi-Fi | v9 QCA6490 CNSS/CLD、板级固件和 Sailfish ConnMan | `marble-halium-wlan-prepare.service` 先核对 PCI 设备和 `cnss_pci`，再触发 `fs_ready`。`probe.sh wifi` 证明真实网卡出现，扫描和连接继续经 ConnMan 验收。 |
| 音频 | v9 `adsp2.mdt`、AudioReach、AW882XX、ALSA UCM、PAL 和 PulseAudio 17 媒体配置 | `marble-halium-audio-prepare.service` 在 CNSS 就绪后启动指定 ADSP，并按 v9 顺序加载音频模块。`probe.sh audio` 要求板级 ALSA 卡和控制节点。扬声器与麦克风分别用实际播放和录音验收。 |
| 蓝牙 | v9 私有 BinderFS 中的 Qualcomm HIDL、bluebinder/vhci 和 BlueZ | 使用已验证的 v9 HAL 只读挂载，需 `/dev/btpower`、`/dev/ttyHS0` 及匹配的 BT 固件。`probe.sh bluetooth` 读取 `org.bluez` 的适配器状态。扫描、配对及音频另做实机验收。 |
| 传感器 | v9 SLPI/SSC、FastRPC 和 sensorfw 板级插件 | `sensors` 使用原版只读标定来源，在 `/dev/input` 验证五个设备节点，再复测方向、距离和亮度事件。 |
| 电源 | v9 PMIC 按键、RTC、充电设备及 CPU/睡眠服务 | `power` 的只读探针校验电量与睡眠模式。以实体电源键、RTC 和 USB 断开条件复测休眠唤醒。 |
| 相机和基带 | `camera-kernel`、`modem-kernel` 带入准确的 v9 驱动闭包 | 首先验证媒体节点和基带 remoteproc。相机 provider/画面以及基带 HAL、oFono、语音和 LTE 数据仍需分别验收。 |

只读探针路径为 `/usr/libexec/marble-halium-peripherals/probe.sh`。当前 API 32 Android 容器的设备白名单只有 Binder 与基础设备。上述 WLAN、音频和蓝牙首轮复测沿 Sailfish 主机侧接入。蓝牙与传感器使用单独的 v9 只读 HAL 运行时。相机与基带已有 v9 的高层实现可供复用，仍需要明确其固件、设备节点及各自隔离路径。

`audio-suppliers` 检查两个 AW882xx I²C 驱动绑定，另报告 PM8350B 触觉及 WCD RX/VA SoundWire 绑定状态。UKee 驱动的 `does not upport wsa881x` 日志也出现在会成功注册声卡的 Lineage 启动中。判断音频就绪需要看到 APM、编解码器和 ALSA 声卡的独立证据。

音频覆盖包复用 v9 对 `/dev/aud_pasthru_adsp` 和 `/dev/msm_audio_ion` 的 `root:audio 0660` 规则。以 Sailfish 会话用户运行 `probe.sh audio-pulse` 可验收真实 HiFi 扬声器和非 monitor 的麦克风端点。PAL 初始化失败之后，更新设备权限需要在新的 PulseAudio 进程中重试。实体播放与录音状态在功能回归记录中单列。

音频覆盖包保留 v9 AudioReach 设备的 `audio` 组权限。先用 `probe.sh audio` 检查内核声卡，再在拔出有线耳机的情况下以图形会话用户运行 `probe.sh audio-pulse`。探针检查会话用户的 ADSP、ION 和 DMA heap 访问，再要求 PulseAudio 发布由 ALSA 驱动的 HiFi Speaker 和 Mic。该探针仅核对端点。实际播放和录音各自需要实机验证。

## API 32 的厂商接口

以下声明取自 Halium 已验收的 `marble` API 32/VNDK 32 镜像，vendor SHA-256 为 `93bc32789172e75f050396db526c06ca9527b5b64ba1d2d44e39db75e93a3d59`。

| 外设 | vendor 声明与边界 |
| --- | --- |
| 音频 | `vendor.audio-hal` 启动 `android.hardware.audio.service_64`，另有 `audioadsprpcd audiopd`。现用主机侧 AudioReach 依赖 ALSA、GPR 和匹配的 ADSP 固件。 |
| 蓝牙 | `vendor.bluetooth-1-0-qti` 启动 HIDL 1.0。v9 主机桥另起私有 hwbinder，使用 `/dev/btpower`、`/dev/ttyHS0`、`/dev/vhci` 和验证过的 BT 固件。 |
| 传感器 | `android.hardware.sensors@2.1-service.multihal` 与 `sscrpcd sensorspd` 并存。v9 主机桥使用 SLPI 固件、FastRPC 和只读标定种子。 |
| 相机 | `vendor.camera-provider-2-7` 声明 HIDL `legacy/1`，由 `cameraserver` 运行。先验收 Spectra request manager、media/video 节点、传感器子设备及专用 provider 路径。 |
| 基带 | `qcrilNrd`、`qmipriod`、`imsdaemon` 和 UKee `android.hardware.radio` 声明是中间件对接入口。完整复用依赖 Cape MPSS、QRTR、IPA、rmnet 与 v9 的隔离 EFS 路径。 |

## IPA 固件文件

`stage-ipa-firmware.sh` 用 mtools 从已经存档的 modem FAT **文件**中提取 `ipa_fws.mdt` 和五个签名分段。全部六个文件必须匹配 v9 RPM 中的 `ipa-firmware.sha256`。生成的 `overlay.tar.gz` 只含 `lib/firmware/ipa_fws.*`，供单次 RAM 验收使用。

```bash
platforms/xiaomi/marble-sailfish/halium/peripherals/stage-ipa-firmware.sh \
  work/marble/native-peripherals/modem/modem-slot-b.fat \
  "$MARBLE_V9_IPA_SHA256SUMS" work/marble-halium/ipa-firmware-v9
```

## 相机和独立媒体桥

用 `camera media` 选择 v9 Camera3 和隔离编解码器覆盖包。5.3.0.26 官方根目录继续提供 Jolla Camera、Qt gstcamerabin、GStreamer、OHM 和系统的 libhybris。v9 `marblecamsrc`、`marblecamerabin` 与 Qt 视频后端随相机配置安装。v9 droidmedia shim 和对应 GStreamer 插件置于 `/usr/lib64/marble-halium-media`，仅 `media-inspect.sh` 的诊断进程加载该目录。

RAM 会话内先验证 v9 EROFS/verity HAL 的只读挂载，再显式启动 `marble-camera-hal.socket`。该 socket 保留 `video` 组和 v9 的每连接摄像头授权检查。启动 Jolla Camera 时为它单独加载 `/usr/share/marble-halium-peripherals/camera.env`。Camera3 运行时在私有目录使用只读 `persist` 校准副本。有线及无线供电策略、图形后端和用户会话的其余配置沿用当前 Halium 候选。`probe.sh camera` 可核对应用、插件与 socket 是否就绪；画面、拍照和录制需要实际后续验收。

构建器在核对 v9 的 `check-capture.sh` 原始哈希后，只把其版本谓词改为 `5.3.0.26`，并更新相机文件清单的对应校验值。设备、内核、只读厂商镜像、驱动、传感器和 DMA 节点检查继续执行。先用配套 `probe-camera-frames.sh "$BOOT_ID" configure 0` 和 `configure 1` 分别验证关闭前后摄配置，再进入真实帧和原生应用验收。

在独立复制的官方 .26 根目录中，GStreamer 1.28.6 已注册 `marblecamsrc`、`marblecamerabin` 和隔离目录中的 `droid` 四个元素。相机 Qt 插件、授权程序和编解码器代理的动态依赖均已解析。该验证只加载插件与运行时依赖。

## 无线与生物识别桥的试验边界

`modem-bridge` 和 `fingerprint-bridge` 将 v9 完整参考单元与组件放入 `/usr/share/marble-halium-peripherals/reference`，并带入可审计的驱动依赖。两者通过 `marble-halium-peripheral-check@.service` 做被动预检，参考单元本身处于非活动目录。拨号应用和 oFono 仍由 .26 官方包提供。V9 的 IMS Binder 插件、EFS 影子、基带启动及指纹 SSD/TEE 事务需单独确认目标存储和隔离边界，再进入实机试验。

`gnss-bridge` 的 `marble-halium-geoclue@.service` 仅在已有私有基带 Binder、会话 D-Bus 及匹配的 geoclue-hybris provider 时可手工运行。该单元不拉起基带。`touch-power` 复用 Goodix、触控 SPI、按键和 RTC 模块，保留 v9 MCE 策略作为参考；被动检查读取已注册的触控输入与睡眠模式。

## 主线 R53 基带与 GNSS 探针

`probe-phone-modem.sh` 使用已固定 SSH 主机密钥的实体 Sidecar 会话。`VERIFIED_ASSETS` 指向已核对的 MPSS 固件、RMTFS、QRTR、QMI 运行库与 TQFTP，包含原 `root/SHA256SUMS` 和 `tqftp/SHA256SUMS`。`BUILD_OUTPUT` 提供同内核的 `rmtfs_mem.ko` 及其导入符号清单 `rmtfs-kernel-symbols`。启用 `--qcril` 或 `--ofono` 时，同一目录还提供由 `run-radio-with-qrtr.c` 静态构建的 ARM64 程序及 `build-minijail-api32.sh` 生成的 `libminijail.so`。探针对原始 EFS 分区只执行读取，基带使用 tmpfs 中的影子副本。

```bash
./probe-phone-modem.sh "$TRIAL_OUTPUT" "$VERIFIED_ASSETS" "$BUILD_OUTPUT" "$SSH_IDENTITY" --ofono
```

默认 `--qmi` 测试 MPSS 和只读 QMI，`--qcril` 增加原厂 RIL，`--ofono` 读取已安装 Binder 插件的双卡状态，`--gnss` 读取标准 GNSS AIDL 版本。蜂窝上线诊断使用显式 `--ofono-online`。试验退出会停止本次启动的进程和 MPSS，释放 EFS 影子。[主线真机验收](../../mainline/HALIUM-VALIDATION.md#r53-原厂双卡-ril-与-sailfish-ofono)

`--qmi-online-ipa` 在显式上线诊断中加入同次内核构建的 IPA 模块和签名固件。`--qmi-mm-diagnostic` 单独从构建目录的 `mm-diagnostic/` 读取带 SHA‑256 清单的 ARM64 ModemManager、运行库和插件，在临时 D-Bus 总线上观察 QRTR 和 IPA 发现。基带的 EFS 文件在 tmpfs 中接受本轮写入，RMTFS 的设备命名空间只有共享内存字符节点。诊断结束后删除影子文件。Sailfish 的蜂窝验收使用原厂 RIL 和 oFono Binder。

两槽 QCRIL 共享本次运行的原厂数据库副本、只读运营商配置和私有套接字。试验退出时清理运行目录。`--ofono-online` 从 `BUILD_OUTPUT/ipa/` 加载 IPA，要求 oFono 读到实际 SIM、`Online=true`，以及 `registered` 或 `roaming`，并恢复原始在线状态。

### 实体音频回环

在已通过内核声卡准备的 R53 实体会话运行以下命令。用 Android NDK 的 AArch64 API 32 编译器构建 `probe-stock-alsa-audio.c`，头文件来自 Android 12.1 的 `hardware/libhardware`、`system/media/audio` 和 `system/core`，链接 `libdl` 和 `libm`。用 Sailfish 或兼容的 ARM64 Linux 构建环境和已安装的 libgbinder 头文件构建 `probe-hidl-audio.c`。以同次启动的 `r53-stock-alsa-hal-kernel-prep.log` 记录实际的声卡准备结果。

```sh
./probe-phone-stock-alsa-audio.sh "$TRIAL_OUTPUT" "$AUDIO_HAL_PROBE" \
    "$ARM64_AMIXER" "$SSH_IDENTITY" "$HIDL_PROBE"
```

HIDL 探针验证原厂 Audio 7.0 工厂能实际打开 USB 音频模块。声音探针在私有 Android 挂载中加载同一原厂模块，从板载扬声器播放并用板载麦克风验证回环。退出后恢复混音器，核对 Lipstick 与 Android 容器的进程身份。输出保留频谱摘要。[真机结果](../../mainline/HALIUM-VALIDATION.md#r53-原厂-audio-hal-主设备)

普通用户的 PulseAudio 回环用 `--pulse PULSE_BUNDLE` 替换末尾 HIDL 探针参数。它调用临时用户 PulseAudio 进程和 libhybris，通过同一原厂模块送入和取出真实 PCM。要验证已安装的开机路由，用 `--installed-pulse PULSE_BUNDLE` 连接正常用户会话的 PulseAudio 套接字。两种入口均检查播放和采集硬件指针及实际双频声学回传。把 `probe-pulse-pcm-capture.c` 编译成 ARM64 Linux 静态程序 `analyze`，随经过 SHA‑256 核验的模块和合成 PCM 样本放入诊断包。

PulseAudio 模块的已验证源版本为 `546be47f65511821d0bd787ed19a92f2f02f0680`。在 ARM64 Linux 上以 Android 12.1 头文件、Sailfish 5.3.0.26 的 `pulseaudio-devel-17.0+git2-1.13.3.jolla`、libhybris 开发库及 ALSA 开发库构建，按上游 Meson 的 `-Ddroid-device=marble` 生成 `module-droid-card`、sink、source 及其三个共享库。独立根的 RPM 构建入口使用这些已核验的库、板级音频模块闭包和固件。保存音频策略、模块顺序、板级控制值和 RPM 哈希，供换核与冷启动验证复用。[上游 PulseAudio 模块](https://github.com/mer-hybris/pulseaudio-modules-droid/tree/546be47f65511821d0bd787ed19a92f2f02f0680) · [配套 RPM 构建](build-sidecar-audio-rpm.sh)

`--geoclue` 增加 Sailfish 用户会话中的官方 Binder GeoClue provider，构建目录需提供由 `run-gnss-with-qrtr.c` 静态编译的 ARM64 启动器及由 `probe-geoclue-client.c` 编译的 GIO 客户端。`--geoclue-gps` 在原厂 HIDL 2.1 注册后执行有时限的独立卫星定位，额外使用由 `geoclue-gnss-hidl-discovery.c` 构建的发现兼容库。试验仅记录搜星状态和卫星计数，结束时恢复位置开关。[实体 GNSS 验收](../../mainline/HALIUM-VALIDATION.md#r53-原厂-gnss-和振动服务)

`--qmi-online-ipa` 增加匹配当前内核的 `qmi_helpers.ko` 和 `ipa.ko`，置于 `BUILD_OUTPUT/ipa/`。模块使用资产清单中的原厂签名 IPA 固件。要与本机 V9 比较，可以先用 `capture-phone-stock-modem-firmware.sh` 从只读 `modem_b` 提取整个签名固件集合。将提取的 `firmware/` 作为新资产目录的 `root/firmware/`，保留已核对的 QMI、RMTFS、TQFTP 库和工具，并为新资产目录生成独立校验清单。重新冷启动后再运行探针，保证 MPSS 与 IPA 使用同一套固件。[固件提取入口](../../mainline/capture-phone-stock-modem-firmware.sh)
