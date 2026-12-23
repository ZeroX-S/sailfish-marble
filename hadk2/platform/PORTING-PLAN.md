# Redmi Note 12 Turbo Sailfish OS 移植计划

目标是让国行 `23049RAD8C` (`marble`) 以 LineageOS 22.2 的 Android 15 BSP 和 `hybris-22.2` 启动 Sailfish OS，先打通启动和诊断，再接入 Lipstick、显示、触控和电话功能。当前可用的回退基线是实机 B 槽上的 `22.2-20251007-NIGHTLY-marble`。已验证的原厂包、LineageOS OTA 和板级源码版本见 [实机记录](README.md)。

| 阶段 | 工作 | 通过条件 |
| --- | --- | --- |
| P0 Android 基线 | 每次实验前确认 USB 序列号、`marble`、已完成启动的 Lineage 22.2、当前槽位和 boot ID。核对临时启动输入的 SHA‑256。 | 实机身份和镜像清单匹配。 |
| P1 临时启动与诊断 | 先把签名 OTA 中的原始 `boot.img` 作为临时启动对照。再用同版内核和模块封装 RAM-only initramfs，通过 USB CDC ACM 回传本次实验 ID、boot ID、内核和物理 UDC。 | 收到本次实验的 USB 标记，并在定时复位后读到 LineageOS 的新 boot ID 和 B 槽。 |
| P2 Hybris 首启 | 构建配套内核、`vendor_boot`、`hybris-boot`、Android HAL 及 Sailfish aarch64 最小用户空间。先在 initramfs 建立 USB 调试，再从 RAM 启动可识别的 Sailfish 用户空间。 | 调试端读到实际的 `ID=sailfishos`、新 boot ID 和 systemd 状态。Android vendor 层按当前槽位解析 `super`。 |
| P3 图形与触控 | 按 `gbinder`、HIDL composer 2.4、allocator 4.0、EGL、Lipstick 顺序接入。用实际触控事件完成界面操作。 | 确认 Adreno EGL、Lipstick 前台和触控对应的界面状态变化。完成多次熄屏和唤醒。 |
| P4 持久化与日用 | 选定恢复方案后部署持久 Sailfish rootfs。分项验证 Wi‑Fi、音频、充电、蓝牙、相机、SIM、VoLTE 和待机。 | 重启与回退可重复，功能按实机证据逐项晋级。 |

## 无人值守边界

- 临时启动使用 `fastboot boot`，跑机脚本逐条验证目标设备和活动槽位。超时保留诊断，若回到 Fastboot 则自动请求正常重启。RAM-only probe 在进入 PID 1 后设有自动复位计时器。若设备在进入 PID 1 之前卡住，恢复需要实机电源键。
- 首轮 RAM-only probe 只挂载伪文件系统。当前 `/data` 是带 wrapped-key 元数据加密的 F2FS。持久 Sailfish rootfs 与 Android 动态分区另设验收阶段。
- 构建与日志写入 `work/marble` 或 Linux 构建目录。旧 Pixel 3a XL 工作盘、Android 22.2 基线镜像和国行恢复包保留到 P4 通过。
- 完整 Android 构建使用隔离的 Lima `marble-hadk` 虚拟机，由 Rosetta 运行 x86‑64 Linux 构建工具。aarch64 `MeeGo Build` 负责 ARM ramdisk 组包、内核配置、RPM 预检和镜像核验。 [AOSP 构建要求](https://source.android.com/docs/setup/start/requirements)

初始 USB probe 复用经过实机验证的 Lineage 内核和同一组 vendor 模块，独立于后续由 HADK 生成的 Sailfish 镜像。P1 通过时只认作临时启动和 USB 路径已打通。 [Android vendor boot 格式](https://source.android.com/docs/core/architecture/partitions/vendor-boot-partitions) · [Sailfish HADK](https://hadk.sailfishos.org/android/)

## 2026-12-03 实施记录

- 原版 LineageOS `boot.img` 的 `fastboot boot` 对照已通过。手机重新出现 ADB，报告新的 boot ID、B 槽及 `sys.boot_completed=1`。
- 第一版自制 v4 诊断镜像获得 `Booting OKAY` 后，需要实机电源键恢复。QEMU 定位到早期 ramdisk 缺少 `/dev/null`，导致 BusyBox 无法启动后台复位计时器。加上节点后，QEMU 在约 90 秒触发重启。真机后续临时镜像已恢复到 LineageOS B 槽并取得新 boot ID，USB CDC ACM 标记仍未取得。
- Sailfish 5.1.0.11 aarch64 的 `systemd` 在 QEMU 中以 PID 1 到达 `marble-smoke.target`。现有 `marble` 调试内核与先挂载 tmpfs `/dev` 的原版 LineageOS 内核都通过该测试。真机已在 LineageOS 的临时隔离目录内运行同发行版用户空间和 `systemd --version`。临时试启动的 pstore 取证未通过，原版 Android 的 pmsg 重启对照也没有保留测试标记。
- 为绕开早期 USB 和 pstore 取证限制，诊断镜像在内存中运行 Sailfish shell，再接回原版 LineageOS init。QEMU 与实机均读到 Sailfish 5.1.0.11 标记。真机使用 `fastboot boot`，恢复后在同一次 Android 启动中读回本轮 ID `8b1639fcefbf5e96` 和新 boot ID，确认 shell 在 Android init 之前运行。之后通过普通重启再次核对已安装的 LineageOS B 槽、开机完成及 ADB UID 2000。
- 进一步的 RAM 交接镜像在 QEMU 通过了 Sailfish `systemd` 作为 PID 1 并交接到原版 Android first-stage init 的对照。实机接受了临时镜像，随后从 B 槽启动 LineageOS。实机的 UTS 域名、内核日志和启动参数没有本轮的 `systemd` 标记，独立 Sailfish PID 1 仍待真机证据。
- 后续将 Sailfish 小型根文件系统单独压缩，用静态 ELF 作为初始加载器，同时保留原版 vendor ramdisk 的文件。两种紧凑镜像在 QEMU 都由 Sailfish systemd 接管 PID 1 后交接 Android init，实机仍只读到回退后的 LineageOS 启动。重跑已验证的原版 init 交接控制镜像时，实机再次读到 Sailfish shell 标记。
- 在此基础上，Redmi 已启动一个与 LineageOS 并行的 Sailfish 5.1.0.11 aarch64 私有用户空间。系统和会话 D-Bus 均返回独立 ID，原版 homescreen 服务注册了 `com.jolla.lipstick.ConnectionSelector`，在 ADB 恢复 UID 2000 后持续响应。该会话仍使用原版 LineageOS 内核，独立启动和原生显示是后续验收项。
- 同一实机上的原版 Jolla Settings 已连接独立 Weston Wayland 合成器并提交 SHM 缓冲。手机的 Mesa 软件渲染使用 softpipe 后可稳定启动该客户端，捕获的画面仍为黑屏，图形验收未通过。测试合成器和客户端已退出，Sailfish 核心会话继续运行。
- 后续为独立 Weston 合成器配置了私有虚拟输入席位，修复了无席位时窗口不进可见层的问题。原版 Jolla Settings 在 Redmi 上渲染并能响应输入。手机 Jelly 浏览器通过回环地址呈现实机画面，触屏操作实际打开了 Display 的字号菜单。隔离会话内验证了可进入 Display、切换字号、恢复 Normal 并返回设置首页。Android 仍管理物理面板和触控，独立 Sailfish 启动、完整 Lipstick 桌面和通信功能未通过验收。
- 进一步在同一实机的隔离会话中嵌套运行原版 Lipstick。测试在私有运行目录补齐首次会话完成标记、MCE 显示状态及活动图形席位，并对没有调制解调器的预览应用临时 QML 适配。原版锁屏已呈现时间和日期。经 Weston 注入的侧滑打开桌面，底部上滑打开含 Settings 的原版应用网格。此实验仍由 LineageOS 承载，注入手势、浏览器触控和独立启动分别验收。
- Lipstick 预览已通过手机面板路径的连续交互。Android 的 Jelly 浏览器显示同机 Weston 帧并将触屏事件转为 Wayland 触控，依次验证了原版锁屏侧滑、桌面底部上滑、从应用网格启动 Settings 和进入 Display 页面。预览所用的 MCE 只接入私有 D-Bus，应用启动服务使用 Lipstick 内层的 Wayland socket。Settings 窗口的显示和交互在该路径上已经核对。
- 通过同一面板路径将 Display 的字号切换为 Large，随后恢复 Normal。Android 面板经历 Dozing/Wake 后，Jelly 回到同一个 Lipstick 预览进程，恢复前后的 Display 帧逐字节一致。
- 实机当前 LineageOS 仍由 `5.10.240-gki-g7c16c16e527d` 承载。直接读取该内核的 `/proc/config.gz` 确认 `CONFIG_PID_NS`、`CONFIG_DEVTMPFS`、`CONFIG_FHANDLE` 与 `CONFIG_SYSVIPC` 均关闭。当前内核可承载隔离预览，PID namespace 路径无法用来验证 Sailfish `systemd`，独立启动仍需完成配套内核与 vendor 模块的验证。
- Sailfish 的 `libgbinder 1.1.45` 在实机通过 `/dev/hwbinder` 查到 `android.hardware.graphics.composer@2.4::IComposer/default`，并成功执行 Binder ping。该测试复用正在运行的 LineageOS HAL。
- 旧 SDK 的 `libhybris` 在加载 Android 15 驱动时报告 `R_AARCH64_TLSDESC`（1031）并崩溃。上游 `7079712a42ea2754adf747e70c6cc75764c8596e` 也在该设备的隔离测试中崩溃。包含 stock Android TLS 适配的实验版本 `ac17d9e228788f7da745609b7a6362d6242bbd71` 移除其 BoringSSL 自检覆盖后，在同一设备上报告 EGL 1.5 和 `Adreno (TM) 725`，并从 8×8 pbuffer 读回 `255,64,128,255`。这是 Android 15 HAL 下的实机离屏结果，独立 Sailfish 启动、面板合成及触控仍待验收。 [实验版本源码](https://github.com/wmww/libhybris/tree/ac17d9e228788f7da745609b7a6362d6242bbd71)
- 国行 HyperOS 15 原厂 `super.img` 的稀疏镜像元数据里，只有 A 槽逻辑分区有数据。另从 LineageOS 真机只读取得 `super` 的 2 MiB 元数据前缀，显式读取 B 槽元数据后，确认 `system_b`、`vendor_b`、`vendor_dlkm_b`、`product_b`、`system_ext_b` 和 `odm_b` 都有 extents。后续启动脚本需选用活动槽位并验证映射。 [解析器源码](https://github.com/tchebb/parse-android-dynparts/tree/c8837c1cd0c4fbc29641980b71079fc4f3cabcc0)
- Android/HADK 的 1147 个仓库已导出逐仓库固定提交的 manifest，板级与 Hybris 补丁已应用。Soong 发现早期中断的检出留下了暂存删除。现已从固定提交补齐整个 CTS 工作树及构建报错涉及的 Guava、Guice、Cloud KMS 等源码。Lima 构建机在 Soong 内存不足后启用了本轮构建专用的交换空间。待验证的产物包括 `hybris-boot.img`、`hybris-recovery.img`、`vendor_boot.img` 和 `vendor_dlkm.img`。
- 主机构建中断后，以 11 GiB 虚拟机内存及有界交换空间重新启动 HADK 构建。已从进程环境核对 Soong 实际继承 `GOMEMLIMIT=12GiB` 和 `GOGC=45`，用于控制构建图生成的内存占用。
- 在独立 Lima 构建机启用了本次启动内有效的 zswap，构建继续使用相同的 Soong 进程。镜像产出仍以构建产物和哈希为准。
- 新的首启探针将诊断写入 `/dev/kmsg`，并让最小验收 unit 脱离 `/dev/console`。同版 Lineage 内核在 QEMU 通过 Sailfish PID 1 与 Android init 交接。在 Redmi 上，临时镜像得到 `Booting OKAY` 后回到 Fastboot，经正常重启进入已安装的 LineageOS B 槽。实机仍未获得独立 Sailfish PID 1 标记。重启后已恢复 Sailfish 私有会话，并在手机面板重新打开从 Lipstick 应用网格启动的 Settings Display 页面。
- 实机首启预检 `c4894c243e86473c` 在 Android init 前完成私有挂载命名空间、Sailfish initramfs 解包、`proc`/`sysfs`/`dev` 挂载和 `systemd --version`，随后交回 Android 第一阶段 init。新的 PID 1 交接试验 `1d752d38143e4bba` 清理继承的伪文件系统后仍只在 QEMU 通过，Redmi 回到 Fastboot 并由探针自动重启到 B 槽。
- USB 首启预检 `7b46287586a81e59` 证实 16 个指定的匹配模块均在实机加载，但 `a600000.ssusb` 尚未绑定，`a600000.dwc3` 尚未创建。早期日志显示两个 USB 依赖的 Waipio 互连 provider 注册失败。当前已从实机 `bootconfig` 和 sysfs 分区标签核对 B 槽全部 8 个关键实体分区。
- 采用原版 vendor ramdisk 的模块加载顺序后，两个互连 provider 均绑定。实机设备树进一步确认 USB 2 PHY 通过 `994000.i2c` 连接 eUSB2 repeater，因此将同一签名 OTA 的 `vendor_dlkm` 内 `i2c-msm-geni`、`gpi`、`pinctrl-spmi-gpio` 及其依赖纳入首启镜像。Mac 从独立预启动环境读到 USB 设备唯一标记，也通过 ECM HTTP 读到该轮 boot ID。
- 实机试验 `13544c8b07f07123` 从 USB ECM 读到 `release=5.1.0.11`、`pid1=systemd` 及原生 boot ID `60967115-c4a0-492b-8dcd-f43eb6b47e70`，内核日志同样显示 `systemd[1]`。随后的受控重启返回 LineageOS B 槽，Android 的 boot ID 与 Sailfish 运行不同。独立 RAM 启动的最小系统已通过。
- 实机试验 `41353bdaf9760e21` 从 Mac 经 USB ECM 传输全部 455 MB Sailfish 用户空间压缩包。设备完成 SHA-256 校验并解包到 tmpfs，已进入切根步骤。该轮 `systemctl switch-root` 退出 1，完整用户空间仍待独立启动验收。
- 实机试验 `10450b000698e832` 改为在初始 PID 1 下载和校验归档后，直接进入根文件系统并以其中的 Sailfish `systemd` 启动。原生日志确认 `Reached target Redmi Sailfish RAM userspace`。会话启动探针仍未完成。下一轮日志定位到自带的 BusyBox 被复制成了不识别的 applet 名，安装路径已更正，并保留 USB ECM 诊断端点跨根使用。
- 实机试验 `18c0e085c6ec516f` 在完整 tmpfs 根中启动真实 Sailfish `systemd`、系统和会话 D-Bus，以及 Sailfish homescreen 服务。主机从 USB ECM 得到 `pid1=systemd|release=5.1.0.11|homescreen=1` 对应的验收结果。设备内核的 `msm_drm` 同时枚举出内屏 DSI 的首选 `1080x2400` 模式。
- 实机试验 `22ec03f21fc40977` 在独立 Sailfish 环境激活内屏 CRTC 147，回读确认 1080×2400 测试帧 `framebuffer=221` 正在扫描输出。进一步补齐 `spi-msm-geni` 后，Weston 在 `420b809cc9372fac` 和 `250c6c81ecce8ff3` 两轮将实际 `goodix_ts` 关联到 `DSI-1`。该轮原生 Jolla Settings 已建立 Wayland 表面，首个应用画面仍未通过验证。
- 从同一签名 OTA 的实机 `vendor_dlkm_b` 读取的镜像 SHA-256 与归档吻合。已为 `msm_drm`、`msm_kgsl`、`goodix_core` 等生成 51 个模块的依赖集合，与当前临时启动使用的 `5.10.240-gki-g7c16c16e527d` 的 vermagic 一致。该集合用于独立环境里的 DRM 输出与触控枚举验证。
- 同机型 Droidian 的公开适配及内核包可作为硬件配置参考。其发行版采用 API 32 vendor 路线，本运行线继续使用已验证的 LineageOS 22.2 API 35 基线。下一轮内核配置包含 `CONFIG_PID_NS=y`，用于后续 Android 兼容层的隔离。正在运行的构建仍使用各自开始时的冻结配置。 [Droidian 同机型适配](https://github.com/droidian-marble/adaptation-xiaomi-marble)
- 启动了独立的 `Image` 与内核树内模块构建，使用 Android clang 19、同一配置和同一个输出目录。这条路径可在完整 Soong 构建结束前验证内核与首启模块配套关系。树外 Qualcomm 模块和 Android HAL 仍需分别生成。
- 独立构建已产出 `5.10.245-gki-g992742f9cdcc` 的内核、333 个同批模块以及树外 Qualcomm `msm_drm` 和 MMRM 模块。树内 16,041 个导入和两项显示模块的 770 个导入均为零 CRC 不匹配，未发现无记录的符号。新内核已在 QEMU 运行 Sailfish `systemd` PID 1，真机和 Android 15 HAL 的配对验收仍待完成。
- 新内核和同批 USB 模块在真机试验 `4217553069c6803f` 通过。设备以 Sailfish 5.1.0.11 的 `systemd` 作为 PID 1，经 USB ECM 上报启动证据，随后回到 LineageOS B 槽。为同一内核生成的显示和 Goodix 模块依赖集合包含 53 个模块，4,122 个符号导入全部通过 CRC 检查。
- 原版内核试验 `3baafe19bbdd107c` 在独立 Sailfish 启动中，由 Weston DRM/KMS 将真实 Jolla Settings 呈现到 1080×2400 内屏。Qt Wayland 和 Weston 使用软件渲染。试验 `5bef8fe2a8deea3d` 向实机 Goodix 输入节点 `/dev/input/event1` 注入轻触，Jolla Settings 收到 `wl_touch.down`，实机屏幕抓帧从设置主页切换到 Display。该回归验证了 Linux 输入节点以后的链路，手指触碰到 IRQ 的链路仍待实机操作。
- 配套新内核试验 `d75d7337336060cf` 再次通过完整 Sailfish RAM 启动、1080×2400 DRM 输出和 Goodix 输入节点到 Jolla Settings「显示」页的回归。限定 B 槽和 `super` 哈希的探针建立只读 dm-linear 映射，以 `ro,noload` 挂载 Android 的 `system_b` 和 `vendor_b`，并读到系统版本属性和 Qualcomm Composer 的 VINTF 声明。HAL 服务启动和加速渲染仍待验收。
- 已启动含 `CONFIG_PID_NS=y` 的独立配套构建。已验收的 `5.10.245` 镜像使用更早冻结的配置，尚未包含 PID namespace。后续可用新镜像验证 Android 兼容环境、Binder 设备及 Composer 注册。
- 独立 RAM 会话的 Lipstick 先在创建 Qt OpenGL 上下文时退出。把内层应用的 SHM 设置仅传给 D-Bus 激活环境后，`de302d06ba1601ab` 中的 Lipstick 已注册合成器并向原生 Weston 提交缓冲。该轮内屏抓帧为全黑，桌面显示仍待验收。主机探针新增 `--require-native-ui settings|lipstick`，检查 1080×2400 像素、非全黑帧及 Goodix 回归证据。
- 给软件渲染留出绘制时间后，`baa0ecc54fc15bab` 从真实内屏抓到原版 Lipstick 锁屏。一次经 Goodix evdev 注入的左缘滑动在 Lipstick 日志产生 `wl_touch.motion` 和 `wl_touch.up`，随后抓帧显示桌面状态栏与底部手势条。探针同时校验锁屏和滑动后的画面。此处使用 Weston DRM/KMS 与软件渲染，HWC 加速和实际手指触控继续单独验收。
- `c1f4b4e83644891f` 确认底部上滑约 7.5 秒后让 Lipstick 进入网格，固定 6 秒抓帧会提前。改为等待合成器报告 `launcherActive=true` 后，`bfa80cd02631432c` 在内屏抓到带 Settings 图标的应用网格。主机可选 `--require-native-ui launcher` 核对该状态和实际画面。
- `2ce2388c876a4d9e` 从锁屏侧滑到桌面、底部上滑进网格，再经同一个 Goodix 设备节点点按 Settings。探针记录新进程 PID 1456、Lipstick 内层 `settings.jolla-settings` Wayland 窗口以及内屏上的真实 Settings 页。主机可选 `--require-native-ui session` 核对这一入口。
- 仓库构建入口 `build-systemd-init-witness.sh` 从签名 LineageOS 启动镜像、匹配的新内核与模块及已校验图形归档组装了 `e8b92ac07a42225b`。镜像通过 QEMU 无网络回退，并在实机重新捕获锁屏、应用网格及网格启动的 Settings，Android HAL 分区只读探针通过。
- 已从固定上游提交生成 `marble` 的 HAL、设备配置和版本 RPM spec，以及设备适配和配置依赖清单。RPM 构建需要完整的 HADK 产物。
- 带 PID namespace 的内核首次编译在 Rosetta 的并行 Perl 头文件归档步骤退出。限制该步骤的并发后已在原构建目录重试。完整 HADK 仍在生成 Soong 构建图，`hybris-boot.img`、`hybris-recovery.img`、`vendor_boot.img` 和 `vendor_dlkm.img` 尚未产出。
- 常驻试验 `ad8ae04d01ca0fd2` 通过原生锁屏、网格、Settings 和 USB 网络验收后取消自动重启，超过 240 秒早期看门狗时限。Mac 停止提供根归档后，同一个 Sailfish 启动 ID 继续响应。机主确认亲手操作手机，自动手势完成后的 Wayland 记录确认手指事件抵达 Settings，并触发回到桌面。该会话驻留 RAM。
- Redmi 的后续用户空间目标是 **5.3.0.22（Tammela）**。同一项目的 Pixel 3a XL 已在 2026-11-30 完成该版本实机验收。重新获取的 Jolla ARM64 主仓库元数据与 Pixel 归档哈希一致。Redmi 的独立新根已用该发布的官方仓库求解出 465 个包。5.1.0.11 保留为已启动的软件渲染对照。Pixel 适配的 Android 9 二进制与 Redmi 的 Android 15 BSP 分别构建。 [Pixel 5.3.0.22 实机记录](/Users/zerox/Documents/Codex/2026-07-08/zha/work/sailfish-bonito-port/docs/sailfish-5.3.0.22-upgrade.md)
- 图形下一道验收在独立 Sailfish 中运行，只允许枚举到 Qualcomm Adreno 并完成 Vulkan 缓冲区的 GPU 写入和读回后通过。通过该门槛后，用真实面板帧及合成器的 GPU renderer 名称验收屏幕路径。Mesa 26.1 已加入 Zink 和 Turnip/KGSL 的组合构建支持。Redmi 设备树的芯片 ID `0x07030002` 与 Mesa 的 Adreno 725 条目吻合。 [Mesa 26.1 发布记录](https://docs.mesa3d.org/relnotes/26.1.0.html)
- 465 个 5.3.0.22 RPM 的 SHA-256 已逐项核对，新根的已安装包清单与首次离线求解完全一致。空根安装初期的 `ldconfig` scriptlet 因 `/bin/sh` 尚未建立而退出，完成安装后已在隔离根重跑 `ldconfig` 并重新封装。QEMU 取得 `sailfish_early_userspace=ready|release=5.3.0.22|pid1=systemd`。Turnip/KGSL、Zink 与 Weston GL 已编译，组合试验镜像 `5b91a9a9a546cd30` 通过了 QEMU 的无网络回退，尚待真机 GPU 和合成验收。
- 5.3.0.22 实机试验 `3d395c0754303a75` 以 Turnip Adreno 725 完成 Vulkan 提交和读回。Weston 通过 PRIME 将 GPU 缓冲区注册到 DSI 的 KMS 设备，1080×2400 内屏上的锁屏、桌面及 Settings「显示」页均有可见帧和触控证据。当前为 Weston 硬件合成、Qt softpipe/SHM 的混合模式。尝试直接加速 Qt 窗口时仍会黑屏，关闭 KOPPER 的离屏对照也未通过。该试验超过 240 秒看门狗后继续运行 5.3.0.22。
- 顶部居中挖孔使用 Silica 的 `cutouts = [[512, 0, 56, 94]]`。这是 LineageOS 的 marble 框架配置在 1080×2400 下的安全矩形。当前 RAM 会话和后续根归档采用同一配置。实机 QML 读回 `Screen.topCutout` 为 512,0,56,94；DSI 抓帧中状态栏时钟从 y=20–41 移到 y=114–135，挖孔矩形内的亮色时钟像素从 193 降为 0。 [参考 Silica 配置](https://github.com/mer-hybris/s19mps-droid-configs/blob/master/sparse/etc/dconf/db/vendor.d/silica-screen.txt)
- 真机 `a15334cee361dc1c` 加入 Cape GPU 时钟、NVMEM、AOSS 和稳压器模块后，Turnip 枚举到 Adreno 725，并完成 Vulkan 队列提交与 16 个测试值的读回。Weston 选择了 Zink，但初始化时 KMS framebuffer 注册失败。Qt 进程还错误继承了 Weston 的 GLib 搜索路径，已限制两者各自的库环境。
- 真机 `33c11e3299e12f3f` 在 **5.3.0.22** 上通过锁屏、桌面和 Settings 直接触控回归，并在早期看门狗截止后继续运行。USB 专用密钥 SSH 核对了版本与同一个启动 ID。会话采用 Pixman 面板回退。无 page flip 的真机诊断确认，GBM 的原始 handle 为无效值，将同一 DMA-BUF 通过 PRIME 导入后，KMS 接受其 framebuffer。Weston 通过补丁在单平面扫描输出路径处理该情况。

## 2026-12-04 实施记录

- 1080×2400 内屏按 marble 的 LineageOS 设备配置将四角半径设为 70 像素，沿用顶部居中挖孔的 512,0,56,94 避让矩形。新根文件系统的 Silica 读到四个半径均为 70。两次真机桌面抓帧中，左上状态图标的第一个亮像素从 x=14 移到 x=51，四角裁切区和摄像头区域的亮像素计数均为 0。Settings 启动回归根据当前挖孔高度修正首排触控坐标。
- 上一轮常驻会话在真实触控期间由 Lipstick 段错误退出。常驻状态现在报告会话退出，USB 调试 SSH 则由独立的 systemd 服务运行，保留同一启动中的主机密钥。
- 原始 Mesa 的 Wayland EGL 初始化要求合成器提供可用的 DRM 渲染节点。marble 的 Adreno 725 由 KGSL 提供渲染，DSI 则由独立的 KMS 设备驱动。Mesa 补丁允许 Zink/Kopper 在无渲染节点时初始化，Vulkan 继续选择 Turnip 设备。真机离屏测试用 DMA-BUF 把红蓝测试帧交给 Weston，抓帧像素与 GPU 读回一致。原生 DSI 上的 Jolla Settings 同样报告 Adreno 725 和 1080×2400 DMA-BUF，并在 Goodix 触控回归中进入 Display 页。
- Weston 和 Lipstick 均使用 Adreno 725，Lipstick 经 DMA-BUF 向 Weston 提交锁屏、桌面和应用网格。内层 Qt 5.6 Wayland 合成器只通告 SHM 格式。Mesa 的另一处修复让 Kopper 读取这份格式列表并建立 EGLConfig。实机的内层 Settings 由 Adreno 725 绘制，Vulkan WSI 将应用帧复制到 SHM 再交给 Lipstick。外层 Weston 与内屏仍走 GPU 合成和 KMS。
- 真机冷启动 `e0f2a7f85f1a9e3e` 验证了这两条呈现路径。内层 Settings 在 1080×2400 下提交行距 4352 字节的 SHM 缓冲，Goodix 事件触发从设置首页打开 Display，Weston 的内屏抓帧显示该页面。常驻会话经过启动看门狗后仍以同一 boot ID 响应。
- 应用网格的 Settings 启动曾在 Sailjail 权限检查时超时。RAM 会话现在提供标准用户总线路径，并允许 root 运行的 Sailjail 通过该总线联系 `com.jolla.windowprompt`。真机验证了弹窗的取消和接受分支。取消时 Settings 进程未启动。接受后，Lipstick 调用 `activateWindow`，新进程加载 Turnip 并打开 `/dev/kgsl-3d0`，随后通过 Goodix 触控进入 Display。回归记录在 `work/marble/settings-grid.WHzhg6sS`。集成该配置的镜像 `6998e0ca6f24bdf0` 通过 QEMU 无网络回退，真机继续运行已重载该配置的 RAM 会话。
- 真机试验 `3f8b946643c956f9` 中，Lipstick 通过 Qt 5.6 EGLFS/KMS 持有 `/dev/dri/card0` 和 `/dev/kgsl-3d0`。插件只选择内置 DSI 接口，将线性 GBM 缓冲经 PRIME 导入显示设备，随后由 Lipstick 完成 1080×2400 设模及翻页。真机确认 Weston 进程数为 0，Goodix 手势从锁屏进入桌面和应用网格，三个状态均由 Lipstick 自身抓帧。
- 同一轮真机从应用网格点按 Settings，处理原生 Sailjail 权限提示后打开应用。Settings 进程加载 Turnip 并持有 KGSL 设备，内层 Wayland 日志记录了 Goodix 触控，随后 Lipstick 直驱画面进入 Settings 的 Display 页。直驱桌面抓帧中，状态图标首个亮像素仍在 x=51，四角和挖孔裁切区的亮色像素计数均为 0。设备经过启动看门狗后仍以同一 boot ID 响应。
- 直驱插件的构建入口是 `build-native-qt-kms.sh`，对应 Qt 源码标签 `mer/5.6.3+git61`。构建 RAM 根时，将 `MARBLE_DIRECT_QT_KMS_DIR` 设为插件包的 `root/marble-direct-qt` 目录。设备直驱探针失败时可回到现有 Weston 路径。`run-temporary-boot.py --require-native-ui direct-kms` 要求真机给出直接翻页记录与三张不同的内屏抓帧。
- 冷启动 `1d5b967946484753` 补齐 PMK8350 电源键和 RTC 模块。Sailfish 的 DSME 提供 USER 状态，MCE 可调节 `panel0-backlight`，电源键 evdev 注入可切换 DRM 的 DPMS 状态。两轮切换的亮度读数从 2457 降到 0 后恢复，Lipstick PID 保持一致。后续用户在实体屏复现了 DPMS 和亮度已恢复但面板仍黑的情况，因此这些指标仅用于验证控制链路。RTC 告警在系统运行时触发了真实中断。USB ECM 工作期间，`a600000.dwc3` 在系统挂起的 prepare 阶段返回 `-EBUSY`，整机待机仍待验收。
- QCA6490 WLAN 模块完成同内核版本构建，27 个模块的 2238 项内核导入均通过 CRC 检查。原厂 `fs_ready` 入口完成无线芯片校准。驱动从 `wlan/qca_cld/qca_cld3_qca6490/` 读取原厂 WLAN INI。真机在热加载时注册 `wlp1s0`，在冷启动时注册 `wlan0`，两次均由 Sailfish ConnMan 列出附近网络。冷启动同时保留 USB ECM。带凭据的关联、DHCP 和联网尚待验证。
- 电池读取通过原厂设备树指定的 `adsp2.mdt` 接通。真机在 RAM 会话中验证了 ADSP 启动、`PMIC_RTR_ADSP_APPS` 通道，以及 `battery`、`usb`、`wireless` 三个内核供电节点。电池读出 100% 和 4.398 V，USB 接入状态为 1，电池从 Charging 过渡到 Full。19 个模块的 939 项内核导入均通过 CRC 检查。
- 集成镜像 `66cf18301c553ea7` 启动时自动接通电池和 Wi‑Fi。MCE 与内核均读到 100% 电量和 USB 充电连接。ConnMan 从 QCA6490 接口扫描出网络，USB ECM 和直驱桌面同时可用。启动看门狗通过，两轮熄屏亮屏和 PMIC 电源键 evdev 注入全程使用同一个 Lipstick PID。前一版仅集成 Wi‑Fi 的冷启动曾退出桌面，保留了 USB 诊断通道。
- 内屏通告 60、90 和 120 Hz 三个 1080×2400 模式。EGLFS/KMS 适配支持在 `kms.json` 按分辨率和刷新率指定模式，并默认在持续动画时升到 120 Hz、空闲时回到 60 Hz。真机 `d4cb5b8f743d1232` 的 Lipstick 动画在 4.002 秒内完成 479 次 DRM 翻页，实测 119.70 fps、中位间隔 8.357 ms。面板硬件 VSYNC 在动画时约 119.64 Hz，空闲后约 60.44 Hz。此回归使用 Lipstick 动画作为负载。

### LineageOS 22.2 的内屏唤醒

1. `pm8941-pwrkey` 注册物理电源键为唤醒源，内核挂起时为该 IRQ 启用 wake。Android 的按键策略通过电源管理发起唤醒。显示服务随后把目标显示状态传给 SurfaceFlinger，SurfaceFlinger 调用 Composer 设电源模式、重新同步硬件 VSYNC 并请求合成。 [PMIC 驱动](https://github.com/LineageOS/android_kernel_xiaomi_sm8450/blob/992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0/drivers/input/misc/pm8941-pwrkey.c#L294) · [Android 显示电源调用](https://github.com/LineageOS/android_frameworks_base/blob/230954fb28b9096341f5603999d78826024d6d66/services/core/java/com/android/server/display/LocalDisplayAdapter.java) · [SurfaceFlinger](https://android.googlesource.com/platform/frameworks/native/+/refs/heads/android15-release/services/surfaceflinger/SurfaceFlinger.cpp)
2. marble 的共用设备配置从 SM8450 显示源码构建 QTI Composer。内屏的 `HWPeripheralDRM::PowerOn()` 先处理此机型支持的低功耗模式转换及显示状态，再进入 `HWDeviceDRM`。普通熄屏的 DRM atomic 提交设置连接器 `LP=OFF` 与 `CRTC.ACTIVE=0`，清除 ROI 并释放扫描输出平面。亮屏提交设置 `LP=ON` 与 `ACTIVE=1`，保留可用平面并请求 release 和 retire fence。随后由 SurfaceFlinger 提交画面。 [设备配置](https://github.com/LineageOS/android_device_xiaomi_sm8450-common/blob/ba5d180baef0e8f74547843a1e6041b389c8209d/common.mk#L131) · [内屏 PowerOn](https://github.com/LineageOS/android_hardware_qcom_display/blob/b44742b27d68cc5501fbdf181b86823f511b287b/sdm/libs/core/drm/hw_peripheral_drm.cpp#L529) · [原子电源提交](https://github.com/LineageOS/android_hardware_qcom_display/blob/b44742b27d68cc5501fbdf181b86823f511b287b/sdm/libs/core/drm/hw_device_drm.cpp#L1179) · [连接器 LP 映射](https://github.com/LineageOS/android_hardware_qcom_display/blob/b44742b27d68cc5501fbdf181b86823f511b287b/sde-drm/drm_connector.cpp#L1110)
3. 真机使用的 `m16t_36_0d_0b` OLED 在设备树中设置了 `delay_until_first_frame`。高通 SDE 的 bridge enable 为此等待首帧发送完成，再正常应用亮度。 [面板设备树](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-devicetrees/blob/71accbf6ec3c0b99dc6616db2bfb8db609e4b20c/qcom/display/display/dsi-panel-m16t-36-0d-0b-dsc-vid.dtsi#L24) · [SDE 首帧处理](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/eeab9528c72c99a6d54e8b5831f66f9f5bb329a7/qcom/opensource/display-drivers/msm/sde/sde_connector.c#L1245)

原 Sailfish 路径由 MCE 调用 Lipstick 的 `setUpdatesEnabled()`，再由 Qt EGLFS 的 `setPowerState()` 写旧式连接器 `DPMS`。在真机的熄屏状态，连接器呈现 `DPMS=Off`、`LP=ON`，CRTC 已停用但主平面仍绑定原 framebuffer。实体按键中断、MCE ON、亮度和扫描输出缓冲变化均曾到达，实体屏仍黑。将刷新率固定于 60 Hz 仍可复现。整次 CRTC 拆除重设能让实体画面回来，保留为实验依据。 [Lipstick 电源回调](https://github.com/sailfishos/lipstick/blob/8ffd04864d2a4a767fe1638e367576c191fdc741/src/compositor/lipstickcompositor.cpp)

EGLFS 的 `setPowerState()` 现在由原有 DRM master 提交连接器 `LP`、CRTC `ACTIVE` 和主平面状态。熄屏解除主平面的扫描输出绑定并在用户态保留缓冲。亮屏在一次提交中恢复原帧并等待连接器的 retire fence。没有可用缓冲时，由下一帧完成亮屏提交。原版 LineageOS 的运行时 ioctl 顺序与系统挂起后的 IRQ 恢复另行取证。

RAM 镜像 `018b31ee7bc5e296` 完成两轮 DPMS、电源属性、主平面和面板 DCS 回读。每次开、关的 retire fence 都已完成，Lipstick PID 保持 1271。实体短按使 PMIC 中断计数从 0 到 2，用户确认锁屏直接亮起。唤醒后测得 4.002 秒内交付 476 帧，约 118.95 fps，动画时为 120 Hz 模式，空闲后回到 60 Hz。回归可通过 `MARBLE_REQUIRE_ATOMIC_PANEL_POWER=1` 要求每次转换都有新的原子提交和 retire fence 证据。

### 深度休眠诊断

- 同一启动中，RTC 清醒态预检让 `pm8xxx_rtc_alarm` 中断增加一次。USB 拔线后的两次试验都读到 USB 供电断开、角色 `none`、DWC3 已 runtime suspend，内核进入 `deep` 挂起流程。这个条件排除了早期 USB ECM 活跃时的 DWC3 `prepare=-EBUSY`。 [DWC3 驱动](https://github.com/LineageOS/android_kernel_xiaomi_sm8450/blob/992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0/drivers/usb/dwc3/dwc3-msm-core.c)
- 两次均在 PCIe 设备 `0000:01:00.0`（QCA6490，由 `cnss_pci` 驱动）收到 `-EAGAIN` 后中止。休眠累计时长、成功计数和 RTC 中断增量均为 0。第二次用 tracefs 确认 QCA 的 `pmo_core_psoc_configure_suspend`、`pmo_core_psoc_user_space_suspend_req` 和 `hdd_suspend_wlan` 均返回 0，`cnss_pci_suspend` 返回 `-11`，期间未进入 `cnss_pci_suspend_bus`。实机模块与反汇编样本的 SHA‑256 一致。该模块的两个前置错误分支分别是 DRV 连接预检和 host driver 回调；两处定点探针均已在真机完成注册检查，实际命中分支待下次挂起取证。 [CNSS PCIe 源码](https://github.com/LineageOS/android_kernel_xiaomi_sm8450/blob/992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0/drivers/net/wireless/cnss2/pci.c)
- 两轮都恢复了 USB ECM，并保持同一 boot ID 和 Lipstick PID 1271。深度休眠探针在手机本地等待拔线，使用 RTC 计时唤醒，并要求内核挂起成功计数、RTC 中断和实际休眠时长同时成立。整机深度休眠后的 RTC 唤醒和实体电源键唤醒仍待验收。 [Linux 深度挂起接口](https://docs.kernel.org/admin-guide/pm/sleep-states.html)
- 现有 RAM 启动先运行 ADSP 和电池，稍后才初始化无线驱动。现场确认 ADSP 已提供 `pcie_drv` 通道。内核在通道连接后向当时的订阅者发布 DRV 连接事件，随后跳过已连接端点。CNSS 如果晚于这次通知完成 PCIe 事件注册，就可能未收到连接事件。候选启动顺序将 WLAN 固件和模块准备移到显式启动 ADSP 之前，ConnMan、扫描及 WLAN 校准仍在原阶段启动。该顺序与休眠的因果关系待真机验证。 [PCIe DRV 通知](https://github.com/LineageOS/android_kernel_xiaomi_sm8450/blob/992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0/drivers/pci/controller/pci-msm.c) · [CNSS 订阅方](https://github.com/LineageOS/android_kernel_xiaomi_sm8450/blob/992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0/drivers/net/wireless/cnss2/pci_qcom.c)
- 在运行中的 RAM 会话进行 `pcie_drv` 重新绑定诊断时，USB 日志中断，手机随后启动已安装的 LineageOS。Android 仅记录 `bootloader`，普通 ADB 无法读取上一轮的 pstore，具体复位机制未知。启动顺序候选 `37bfb0e2856101aa` 通过 QEMU 的内核、加载器和无网络回退检验，手机仍运行原有 LineageOS。

### UKee 音频

- 只读对照确认 LineageOS 22.2 在这台机上选择 `ukee`，ALSA card0 由 SPF core 的声卡节点提供。机型 mixer 配置给双扬声器启用两个 AW882xx 器件，听筒启用 Receiver profile，内置通话和扬声器麦克风映射由 UKee 的 mixer 与 PAL 配置共同描述。现有 ACDB 选用 `Forte_acdb_cal.acdb` 与 `Forte_workspaceFileXml.qwsp`。 [marble 设备配置](https://github.com/LineageOS/android_device_xiaomi_marble) · [AudioReach 架构](https://audioreach.github.io/sdk_overview.html)
- 原 OTA 音频模块闭包与重建内核有 804 项符号 CRC 不一致。按同一 LineageOS 源码和现用内核输出重新编译产生 36 个音频模块。选用的 46 个模块及依赖共校验 2,396 项导入 CRC，结果一致。封包包含该机型的 `aw882xx_acf.bin`，保持原厂扬声器配置。
- 可选 RAM 根先准备音频驱动以订阅 ADSP 的 `adsp_apps` 通道，现有设备流程负责启动 ADSP。探针核对 GPR 驱动绑定、UKee 声卡和收发 PCM 设备。镜像 `ab3782468ea78913` 通过 QEMU 加载器和无网络回退检查。Sailfish 根已有 ALSA 与 PulseAudio，仍需在真机完成 AudioReach AGM/PAL 的路由与会话、实体播放和录音、通话及耳机切换验收。
- 采用与手机 LineageOS 对应的 Graph Services、AGM 和 TinyALSA 源码构建 aarch64 Linux 用户态库。修复 ACDB 卸载时将裸缓存地址当作缓冲描述符传给释放函数的问题。Sailfish 5.3.0.22 根文件系统已通过可重定位封包的库加载检查，AGM 的 9 个接口均可解析。ATS 调谐库随依赖构建，测试不启动调谐服务。 [Graph Services 源码](https://github.com/LineageOS/android_vendor_qcom_opensource_audioreach-graphservices) · [AGM 源码](https://github.com/LineageOS/android_vendor_qcom_opensource_agm)
- 使用实体机原厂 `Forte` 校准文件，以及 LineageOS 当前 `usecaseKvManager.xml` 的默认键值，Sailfish 环境实际读出扬声器、听筒、两个麦克风、听筒与扬声器通话下行以及听筒通话上行共 7 条图定义。无效图查询返回错误并正常退出。验证覆盖库加载、离线图读取与释放；ADSP 上的真实会话和实体声音仍待真机验收。
- 用 LineageOS 的 `external/tinyalsa` 重建 AGM、PAL、声卡配置解析器和 PCM/Mixer 插件。PAL 和两个插件在 Sailfish 5.3.0.22 根中通过动态符号解析。`tinyalsa_new` 的插件 ABI 与这套板级配置不同，本轮重新匹配了原版 LineageOS 的实际依赖。真机 PAL 初始化、PulseAudio 路由和播放录音仍待验收。
- RAM 试验 `ab3782468ea78913` 确认 UKee 音频模块、双 AW882xx 和 ADSP GPR 通道在真机出现。补齐 `qrtr-smd` 并运行 Linux `pd-mapper` 后，ADSP 在 QRTR 发布服务注册通知器 66、实例 74，GPR 记录音频服务 `Q6 is Up`。提前接入映射程序的另一次冷启动 `44097374f276f0a2` 在音频初始化阶段失去 USB，随后自行回到已安装的 LineageOS B 槽，具体复位原因没有记录。 [PD mapper](https://github.com/linux-msm/pd-mapper) · [QRTR](https://github.com/linux-msm/qrtr)
- 同一 RAM 回归对照中，匹配的 FastRPC 内核模块完成 967 项符号 CRC 校验，通过原版设备树绑定 ADSP。只读挂载 LineageOS B 槽后，把原版 `audioadsprpcd` 和加载依赖暂存到 `/run`，该进程成功打开安全 FastRPC 设备。SPF 的 APM 状态查询仍超时，继续在内核接收端追踪。
- 实机 tracefs 记录到 24 字节 `APM_CMD_GET_SPF_STATE` 查询和约 1 毫秒内返回的 28 字节 `APM_CMD_RSP_GET_SPF_STATE`，响应状态是 `1`。重新绑定 SPF 子驱动时，GPR 把发给服务 3 的回复交给了 `audio_pkt`。源码显示解除子驱动绑定时删掉了 GPR 服务索引，绑定时没有恢复。补丁把索引生命周期与 GPR 子设备对应，并在设备注册失败时回收索引。单独重绑 GPR 的上级 RPMsg 驱动会触发 ADSP 的 GLINK intent 断言，这条路径未用于后续验证。
- 使用修复后的 48 个模块重新验证全部 2,558 项符号 CRC。真机试验 `61754c61b609cefa` 只重新绑定 SPF 子驱动后，`spf_core_callback` 收到 `0x02001007`，内核报告 `apm is up` 并开始枚举 UKee 子设备。同一轮在 LPASS 时钟资源请求附近失去 USB，ALSA 尚未注册。设备自行回到 LineageOS，`pstore` 为空，调试 ADB 已恢复 UID 2000。下一轮将 APM 与各编解码器分阶段加载，分别收集证据。
- 分阶段试验 `472af77b3fe56a50` 在真机复现了稳定的 APM 回包和子设备枚举。其余驱动逐个装入后，故障缩小到装载 `lpass_cdc_va_macro_dlkm.ko` 触发的探测。最后记录到 VA、TX 和 RX macro 注册及 PRM 的 APM 检查通过，USB 随后断开。原版 LineageOS 同一块板的日志能走过相同的检查并注册 `ukee-mtp-snd-card`，因此另建签名 LineageOS 原版内核和配套模块的 RAM 对照。
- 原版内核和配套模块的 RAM 对照 `a2744714d7bb246f` 成功启动 Sailfish 5.3.0.22，稳定通过 VA macro 装载并进入 SoundWire 控制器初始化。RX 控制器的运行时唤醒、时钟请求以及 PRM 资源请求均返回 0，还是读不到 WCD938x RX 从设备 `0xd01170224` 和 SoundWire 触觉从设备 `0x1f0170220` 的逻辑设备号。ALSA 尚未注册 UKee 声卡。

### PM8350B 触觉反馈

- 实机设备树启用 `qcom-hv-haptics`。RAM 对照 `a2744714d7bb246f` 在实体 PM8350B 上注册了 `qcom-hv-haptics` 输入设备。静态探针提交 120 毫秒恒力反馈，内核记录启用、定时停机均返回 0。
- Sailfish `ngfd` 的 `ffmemless` 插件原先在初始化时忽略已配的振动设备路径，自动扫描也会在不具备权限的事件节点提前停止。本机补丁让初始化和实际播放使用同一个设备选择流程。板级配置为 PMIC 选择恒力效果，并在播放时重新上传所选效果，避免上次上传覆盖实际时长。实机用原版 `feedback_press` 事件通过 D-Bus 驱动 `ngfd`，跟踪到马达驱动在 120.50 毫秒后由硬件驱动计时器停止。 [NGFD 源码](https://github.com/sailfishos/ngfd/tree/3372625b3a221fdbdcc3dbb225e93df34ac307c0)
- `ngfd` 现将预设效应留在用户态，只有播放时才占用内核槽位。用原生 `5.10.245` 内核完成的试验 `2a82ca37b3285db9` 在同一启动中验证了 Lipstick 直接使用 EGLFS/KMS 和 Turnip、马达设备由匹配的 udev 规则授予 `defaultuser`，以及原生 `feedback_press`、`feedback_release` 分别在 40.10 和 20.13 毫秒后停止。udev 规则在该轮从 USB 调试端加载，已纳入下一次 RAM 镜像的构建入口。

### NFC 控制器

- 真机 `qcom,sn-nci` 挂在 `a84000.i2c` 的地址 `0x28`，同批 `nfc_i2c` 闭包的 299 项内核符号 CRC 全部匹配。试验 `2a82ca37b3285db9` 的 `/dev/nq-nci` 报告芯片 `0xa4`、ROM 1、固件 `16.104`。先重新上电，再从 Sailfish 进程通过 `CORE_RESET`、NCI 2.0 通知及 `CORE_INIT`，最后关闭供电。标签读取、Sailfish NFC 设置和应用层待单独验收。
- 实机分别核对五种 RF 发现配置。固件接受 A 主动轮询和 A、B、F、V 被动轮询，拒绝含 F 主动轮询的配置，与原厂 LineageOS 的轮询掩码一致。保留 NCI 的 A 主动模式和所有已验证的被动轮询，`libncicore` 增加 F 主动与被动的独立配置。 [Sailfish NFC 守护进程](https://github.com/sailfishos/nfcd) · [PN54x 插件](https://github.com/mer-hybris/nfcd-pn54x-plugin)
- 原生 RAM 会话中，`nfcd` 通过 `/dev/nq-nci` 提供 `/nfc0`，并通过 MCE 跟踪屏幕和锁屏状态。以 `defaultuser` UID 100000 调用系统 NFC 设置接口进行了两轮开启和关闭。两轮都收到 `RF_DISCOVER_RSP ok` 和 `RF_DEACTIVATE_RSP ok`，且适配器在关闭后报告 `Powered=false`。PN54x 传输只对该设备的待机 I²C NACK 做有界重试，停用时保持断电。该用户权限适用于当前 RAM 移植的 `SetEnabled` 方法。实体标签读取及卡模拟仍待测试。
- 综合镜像 `2ec880d55f89bb73` 冷启动后，以专用 `nfc` 账户运行原生服务，普通用户两次进入 `reader-writer` 并关闭控制器。官方 NFC 设置页文件随软件包安装。同一启动中，专用 udev 规则保留了 DRM、KGSL 和系统 DMA heap 的用户组权限。Vulkan 读回以 `defaultuser` 身份通过，Lipstick 直接用 EGLFS/KMS 和 Turnip 驱动内屏，日志记录 `60→120 Hz` 和 `120→60 Hz` 的实际切换。触觉守护程序也自动就绪。

### PM8350C 手电筒

- 真机 `79e14e19f3806113` 装入 541 项 CRC 匹配的 PMIC 闪光灯闭包，枚举原厂通道。`probe-native-torch.sh --run` 通过 switch 0 给通道 0 和 3 各请求 25 mA、120 毫秒，驱动启用和关闭均返回 0，实际两个驱动回调间隔约 123 毫秒。测试后通道和开关亮度均读为 0。相机闪光同步和 Sailfish 手电筒界面仍待验收。

### QCA6490 蓝牙

- 实机 `2ec880d55f89bb73` 已建立独立的 BinderFS 节点和 `/dev/vhci`。签名 LineageOS 的 B 槽以只读方式提供 Android `hwservicemanager`、Qualcomm 蓝牙服务及其动态库。Binder 内核确认 `BINDER_SET_CONTEXT_MGR_EXT` 成功。
- 原版服务管理器在 Sailfish 下等待 Android 的 `hwservicemanager.ready` 属性。独立 RAM chroot 提供该属性后，管理器进入 epoll 事件循环，Sailfish `binder-list` 确认 `/dev/hwbinder` 上有响应。由于 Sailfish 会话没有 Android `hwservice_manager` 策略类别，原版管理器拒绝发布服务。 [Sailfish 蓝牙调用链](https://docs.sailfishos.org/Reference/Architecture/)
- 同一 RAM 会话启用仅供 root 访问的独立 HIDL 注册器后，原厂 Qualcomm `android.hardware.bluetooth@1.0::IBluetoothHci/default` 注册并通过 Binder ping。配套 `btpower` 的 62 个符号导入全部通过 CRC 校验。只读挂载本机 `bluetooth_b` 固件，原厂 HAL 通过 `/dev/ttyHS0` 下载固件，驱动读到芯片版本 `0x400c1211`。实体控制器回应 `Read Local Version Information`，报告 HCI 版本 12，随后经 HIDL 关闭并断电。
- Sailfish 自带的 BlueZ 5.87 通过 bluebinder 的 HIDL 入口及 `/dev/vhci` 驱动 `hci0`。一次隔离 D-Bus 回归验证开关、开始和停止扫描，在 6 秒内收到 10 个 `Device1` 新设备事件，测试结束后恢复关闭。临时蓝牙进程和工作目录清理由探针负责。SAR、配对、音频配置和 Sailfish 设置页仍待验收。
- 仓库脚本重建的同批 `btpower`、`hci_vhci`、`bnep` 三个模块通过全部 190 项内核符号 CRC 校验。封包重新上机后，两项回归均退出 0，BlueZ 另暴露 `org.bluez.NetworkServer1`。尚未连接外设或实际传输 PAN 网络数据。

### 传感器、定位和指纹

- 同一 RAM 会话只读核对 B 槽 VINTF。实机提供 GNSS AIDL 及 HIDL 2.1、Sensors AIDL v2 和小米 Fingerprint AIDL。设备树确认本机采用 Goodix 指纹和 `qcom,msm-ssc-sensors`，传感器加载器指定 `slpi2.mdt`。本轮只有 ADSP 在运行，SLPI 和 modem 仍处于 offline，尚未验收定位、传感器数据或指纹解锁。 [Sailfish 中间件调用链](https://docs.sailfishos.org/Reference/Architecture/)
- `sensors_ssc.ko` 的 39 项符号 CRC 与运行内核全部匹配。实机经 `/dev/sensors` 的同一内核接口读取 32,768 Hz 慢时钟，约 100 毫秒内推进 3,307 个计数。使用板级加载器启动 `slpi2.mdt` 后，内核记录 SLPI 启动并枚举 `IPCRTR`、`LOOPBACK_CTL_DSPS` 和 FastRPC GLINK 通道。探针随后关闭 SLPI，设备返回 `offline`。传感器测量数据仍待验证。
- SSC 服务 `400` 已通过 QRTR 响应。接入经校验的 FastRPC 模块、`pd-mapper` 和只读 B 槽的原厂 `sscrpcd` 后，`libssc` 可以访问传感器注册表，运行时写入只发生在 RAM 里的私有目录。封包完整回归采到加速度 106、光线 1、距离 1、陀螺仪 95、磁场 40、罗盘 23 个样本。试验清理后 SLPI 返回 `offline`。
- 同一封包的 `orientation` 回归经专用 evdev 设备把实体加速度数据送入 Sailfish 自带的 `sensorfwd`。加速度 D-Bus 样本时间戳持续前进，三轴值接近 `(133, 23, 1000)` mg，方向服务报告 `FaceUp`。实机旋转后桌面跟随、自动亮度及距离联动仍待验收。
- 在 `5.10.245` RAM 会话中，SSC 探针从只读的 `persist` 复制本机 143 个传感器注册表文件到私有 RAM，再启动原厂 `sscrpcd`。实机得到加速度 109、光线 1、距离 1、陀螺仪 95、磁场 40 和罗盘 23 个样本。测试结束后 SLPI 恢复 `offline`。
- 实机回归让原版 `sensorfwd` 在 Sailfish 实际系统总线上提供 `com.nokia.SensorService`。`defaultuser` 读到约 `(131, 22, 993)` mg 和方向值 `6`。同一脚本由 systemd 托管后通过就绪、持续运行和停止验收。停止结果为 `success`，SLPI 恢复 `offline`，临时 D-Bus 策略已删除。
- 集成镜像 `f72196d0e67599b2` 在 Wi-Fi 固件校准和 ConnMan 接口就绪后自动启动 `marble-native-sensors.service`，修复了并行冷启动时 `sscrpcd` 提前退出的问题。真机上服务为 `active/running`，普通用户从同一次启动的系统总线读到 `(29, 12, 1001)` mg 和方向值 `6`。
- 真机的系统服务回归把五路 SSC 输入接入 `sensorfwd`。普通用户通过同一 D-Bus 连接申请、读取和释放加速度、方向、环境光、距离、陀螺仪、磁场和罗盘共 7 个通道。实测环境光在 `0 lux` 时也有有效时间戳，距离报告无近物，陀螺仪和磁场数据时间戳持续推进，罗盘读到 `143°`。停止结果为 `success`，SLPI 回到 `offline`。
- 集成镜像 `85c59b3e93d33e90` 真机冷启动后自动提供全部 7 个通道，普通用户在同一 boot ID 和同一 Lipstick 进程下完成二次实机读取。六个替换插件只挂在 `sensorfwd` 的私有挂载命名空间中。ARM 虚拟机夹具复测了静止轴的初始读数、`0 lux` 首样本以及近、远两种距离初始状态。

### Qualcomm Spectra 相机

- 配套 `camera.ko` 通过 333 项符号 CRC 校验。真机的相机 DT 使用 Cape 相机时钟，配套模块名仍是 `camcc-waipio`。补齐时钟、I²C PMIC 和 PM8008 稳压器后，33 个模块共 1,802 项符号 CRC 全部匹配。真机完成相机内核组件绑定，枚举 `cam-req-mgr`、`cam_sync`、两个媒体设备和 24 个 V4L2 子设备。其中有 4 个传感器端点，另有 EEPROM、ISP、JPEG 和闪光灯子设备。
- 只读 B 槽的原厂 `ICameraProvider@2.7/legacy/1` 已在独立 HIDL Binder 上注册。按原厂 `ro.hardware.camera=xiaomi` 加载了 `camera.xiaomi.so`，并接通私有 Vendor Binder、原厂 Gralloc 4 mapper、SSC 和 `CAMERA_ICP` 固件。内核通过 CCI 读到四颗原厂传感器的 ID，分别为 OV64B40 主摄 `0x5664`、S5K3P9SP04 前摄 `0x3109`、IMX355 超广角 `0x0355` 和 GC02M1 微距 `0x02e0`。首次 HAL 回归能注册回调，`getCameraIdList` 返回空清单。
- 详细 CamX 日志显示，四颗传感器及 EEPROM 完成识别后，Camera HAL 无法写入 `persist.vendor.camera.modulename0.info` 至 `modulename3.info`。为相机进程启动私有、可写的 Android 属性服务后，四次属性更新均成功。原厂 HAL 返回 7 个 Camera3 `legacy/0` 至 `legacy/6` 接口，每个接口均通过了 `getCameraCharacteristics` 回归。封包用只读的原厂配置复测了这一结果。属性只保存在相机的 RAM 目录内。
- 独立 Bionic 探针分别打开、配置并正常关闭了主摄和前摄的 `640×480` YUV 流。单独提交采集请求时，两路 HAL 均请求 Gralloc 缓冲区并接受请求，之后主机失去 SSH 和 USB 网卡，均未收到图像。设备回到 LineageOS B 槽后 `pstore` 为空。通过 USB 实时传回的前摄内核探针记录到传感器和 CSIPHY 控制调用正常返回，断线前未记录到已布设探针的 IFE/CSID 启动或相机请求管理器触发入口。复位原因仍未确定。预览、照片、视频及闪光同步待验收。
- 已安装的 LineageOS B 槽能正常运行 Aperture 后摄预览。Android 相机服务的同一输出流在两次读取间从 24 帧增至 91 帧，boot ID 一致，测试结束后关闭相机。这个对照只读取帧计数。
- 原版 LineageOS `5.10.240` 内核的 Sailfish RAM 对照用同一 OTA 中的 33 个相机模块成功绑定相机子系统，枚举 4 个传感器和 24 个 V4L2 子设备。之后 SLPI 固件在 SSC 注册表初始化处触发 `SNS_RC_SUCCESS == rc` 断言，USB 随后断开。这一轮未进入相机流配置。相机和 SSC 需分别复测。
- 单独运行原版内核的 Camera3 探针时，四颗传感器均被内核识别，设备在测试后保持同一 Sailfish 启动。CamX 等待 SSC 的 QMI 服务，直到探针超时，未进入流配置。当前相机路径需要可用的 SSC 服务才能继续验收首帧。
- 集成镜像 `f72196d0e67599b2` 的系统传感器服务与 Camera3 元数据回归可同时运行。相机探针复用服务持有的三个只读 HAL 挂载，读取 7 个接口的全部静态元数据。设备经过 256 秒启动看门狗，回归前后 boot ID、传感器服务和 Lipstick 进程均一致。

### Qualcomm 基带和 QMI

- 只读取当前 `modem_b` 的 380 MiB 固件，与手机端 SHA‑256 一致。其内容不同于旧的原厂固件备份，所以 RAM 试验采用本机现用镜像里的 `modem.mdt` 与匹配分段。现用内核的 Cape PAS 启动基带并枚举 3 个 GLINK 通道，测试结束后基带返回 `offline`。
- 加入与内核匹配的 SharedMem UIO、memshare 和用户态 `rmtfs` 后，基带通过 QRTR 发布 DMS、NAS、UIM、Voice、WDS、WMS 和 LOC。`rmtfs` 从经过分区标签校验的路径以只读模式加载 EFS，写请求进入内存影子。此处仅证明接口发布，呼叫、短信、移动数据及 GNSS 定位仍待验收。
- 仓库封包的真机回归成功取得 DMS、UIM、NAS 和 LOC 的回应。基带报告 `offline`，一槽 SIM 报 `present`，另一槽没有收到 ATR，NAS 报未注册且 CS/PS 均未附着，LOC 报 standalone。独立入网试验请求 `online` 时收到 `DeviceNotReady`，随后将基带恢复到 `offline`。

| 入口 | 作用 |
| --- | --- |
| `build-ramdisk-probe.sh` | 校验 OTA 引用的 boot 镜像，封装同版内核、USB 模块和可选的 Sailfish shell。 |
| `build-stock-init-witness.sh` | 组装保留 Android init 的临时诊断镜像，在交接前运行 Sailfish shell 并记录本轮标记。 |
| `build-systemd-init-witness.sh` | 使用静态加载器和压缩根文件系统验证 PID 1 及 Android 交接。 |
| `probe-native-sailfish.sh` 和 `probe-marble-storage.sh` | 验证实机 Sailfish 根和 PID 1、新启动 ID，以及按活动槽位解析的实体分区标签。 |
| `build-live-rootfs.sh` 和 `deploy-live-on-marble.sh` | 构建并启动由 LineageOS 内核承载的 Sailfish 用户空间，核验总线响应与持续运行。 |
| `preview/build-seat.sh` 和 `preview/deploy-on-marble.sh` | 构建 Weston 10.0.1 私有触控模块，连接手机上的 Lipstick 或 Settings 预览。浏览器入口只监听手机回环地址。 |
| `run-temporary-boot.py` | 核对实机身份和镜像 SHA‑256，执行一次临时启动，采集诊断标记并核验 LineageOS。可要求 Settings 或 Lipstick 的有效帧。 |
| `build-hybris-kernel.sh` | 从固定的 Lineage 内核提交构建带首启选项的 arm64 `Image`，记录哈希。 |
| `check-kernel-module-crcs.py` | 比较编译后的内核导出与 vendor 模块导入的 CRC，发现不匹配时返回失败。 |
| `netboot-native-hal-storage.sh` | 针对校验过的 B 槽 Android 元数据，临时只读挂载系统和 vendor 分区并检查 HAL 声明。 |
| `netboot-native-compositor.sh` | 在 RAM 启动中用 Weston DRM/KMS 呈现 Jolla Settings，并采集 Goodix 输入和界面帧。 |
| `build-native-gpu.sh` | 构建带 Wayland Kopper 修复的 Mesa、Turnip/KGSL 和 GPU 读回探针。 |
| `build-native-qt-kms.sh` | 构建 Lipstick 使用的 Qt 5.6 EGLFS/KMS 内屏插件。 |
| `build-native-power-modules.sh` | 配对并验证 PMK8350 电源键及 RTC 模块，供 RAM 根文件系统装入。 |
| `probe-native-display-power.sh` | 验证亮度、两轮 DPMS 熄屏与亮屏，可选 PMIC 电源键回归。 |
| `probe-native-suspend.sh` | 在手机上以独立本地任务运行，参数为预期 boot ID 和将 `probe-native-suspend-clock.c` 编译成的 aarch64 程序。等待拔线后检查深度挂起和 PMIC RTC 唤醒。 |
| `build-native-wlan-bundle.sh` | 校验并打包 QCA6490 驱动依赖、原厂固件和 WLAN 配置，供 `MARBLE_NATIVE_WLAN_DIR` 装入。 |
| `build-native-battery-bundle.sh` | 校验并打包 ADSP 与 PMIC GLINK 电池驱动及对应的原厂 ADSP 固件，供 `MARBLE_NATIVE_BATTERY_DIR` 装入。 |
| `build-marble-audio-kmods.sh` | 针对现用内核输出编译 SM8450 音频模块，生成模块符号表。 |
| `build-native-audio-bundle.sh` | 校验并打包 UKee 声卡驱动、依赖和 AW882xx 固件，供 `MARBLE_NATIVE_AUDIO_DIR` 装入。 |
| `build-marble-audioreach-graphservices.sh` 和 `build-marble-audioreach-agm.sh` | 在 ARM64 Linux 上构建匹配 UKee 的 AudioReach 用户态库和离线探针。 |
| `build-marble-audioreach-pal.sh` 和 `probe-audioreach-pal.c` | 构建配套 PAL 及依赖，并提供可检查板级声卡初始化的程序。 |
| `build-native-pd-mapper.sh` | 从固定源码构建 ADSP 服务映射程序及 QRTR 查询工具，供 `MARBLE_NATIVE_PD_MAPPER_DIR` 试验。 |
| `build-native-haptics-bundle.sh` | 校验并打包 PM8350B 模块、板级 NGFD 插件和恒力反馈探针，供 `MARBLE_NATIVE_HAPTICS_DIR` 装入。 |
| `build-native-nfc-bundle.sh` | 从验证过的 5.3.0.22 RPM、固定源码和匹配模块构建 NFC 服务及系统设置，供 `MARBLE_NATIVE_NFC_DIR` 装入。 |
| `build-native-audioreach-userspace-bundle.sh` | 打包库及探针并移除构建机 RUNPATH。 `probe-ukee-audioreach-graphs.sh` 用原机校准文件检查默认设备路由。 |
| `build-sailfish-ram-root.sh` | 从 Sailfish SDK 组装可用于 `systemd` 首启检查的最小根文件系统。 |
| `verify-ramdisk-qemu.py` | 在无磁盘 ARM64 QEMU 里等待预期启动标记，进程和运行时间都受限。 |
| `prepare-hadk-tree.sh` | 按固定 manifest 建立源代码树。支持分开获取 Git 对象和检出工作树。 |
| `build-hybris-hal.sh` | 为 `marble` 接入内核首启配置及物理分区映射，运行 Android/HADK 构建并为产物计算 SHA‑256。 |
| `prepare-sailfish-packaging.sh` | 从固定上游模板生成 `marble` 的 RPM spec 和依赖清单。 |
| `parse-android-dynparts-slot.patch` | 为固定的 `parse-android-dynparts` 源码增加显式 A/B 元数据槽参数，供只读验证动态分区。 |

原配置使用 Full LTO。8 GiB 虚拟机上的首轮链接持续换页。限制线程数并增加交换空间后，第二轮在 35 分钟上限退出，临时交换空间已回收。新增的 `thin-lto` 模式保留 CFI、关闭调试信息，已构建 arm64 `Image`（SHA‑256 `536df96f6b4e17c549b03917929c2c2db72fb4803aa2ae644f592b1579214525`）。QEMU 验证该候选内核以 Sailfish 5.1.0.11 的 `systemd` 作为 PID 1，并到达 `marble-smoke.target`。关闭 LTO、CFI 和调试符号的早期 `qemu-smoke` 对照也通过，镜像 SHA‑256 为 `340633a40244a7c9245b505bb19ccd9de3cdcb23ab15aca1820c41d9dd3a6415`。真机镜像还需重建并核对配套 vendor 模块。

签名 LineageOS 22.2 的 39 个早期启动模块，在候选内核 `vmlinux.symvers` 有对应导出的 1742 个导入中发现 898 个 CRC 不匹配。候选内核需要配套重建 vendor 模块。接回 Android init 的临时诊断镜像继续使用签名 OTA 提取的原版内核及配套模块。

当前签名 `vendor_boot` 有 14 个基础 DTB，`dtbo` 表有 92 项。原版 LineageOS 报告了实机选用的 DTB 和 overlay 索引。继续验证 ABL 的 v4 临时 ramdisk 路径；如改用独立 DTB 的引导方式，先核对 Ukee 基础树与 `marble` 板级 overlay。 [同机型独立引导记录](https://github.com/MiLacy/UniXNU-marble)
