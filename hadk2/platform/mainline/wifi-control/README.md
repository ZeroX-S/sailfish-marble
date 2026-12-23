# Marble Android Wi-Fi 与原版 Sailfish 网络界面

[12 月 20 日的 WireGuard 和 ConnMan 试验](tunnel/README.md)使用独立的手机内存根和两个网络命名空间。原有 Wi-Fi、DHCP 和 SSH 不参与隧道路由。

当前实现让原版 ConnMan 和 Jolla Settings 直接管理实体 `wlan0`。
原厂 Android `IWifi@1.5` 与自行编译的 Android 12.1 supplicant 保留 HIDL，
supplicant 同时提供标准 `fi.w1.wpa_supplicant1` D-Bus 接口。
三个服务共用 Sailfish 网络命名空间，关联、DHCP、DNS 和应用流量都走实体网卡。

## 服务与用户选择

`marble-halium-wlan-station.service` 的父进程按摘要核验载荷，加载配套的
`marble_wlan_state.ko`，将 ath11k 网卡命名为 `wlan0`，依次启动原厂 HAL、
双接口 supplicant 和本地控制器。HAL 与 supplicant 的实际进程使用 UID/GID 1010，
能力集为 `NET_ADMIN`、`NET_RAW`，启用 NoNewPrivs 和限制套接字地址族的 seccomp。
父进程负责命名空间准备、进程组停止和清理。

`wifi-connman-controller.c` 观察 ConnMan 的 `Powered` 属性，调用真实 HIDL
启动、配置 STA 或停止 Wi-Fi。它不会替用户写 `Powered=true`。
普通扫描、保存的网络和连接由原版 ConnMan/supplicant 路径处理。
`wpa_supplicant.service` 的包内覆盖让原有激活入口检查这个后端；
ConnMan 通过 systemd 依赖等待后端就绪。

ConnMan 在登录前先读取 root 的全局存储，之后才装入活动用户的存储。
0.2-1 曾在用户选择关闭时短暂启动 HAL；0.2-2 的
`initialize-connman-storage.sh` 在 ConnMan 尚未运行时仅把全局 `[WiFi] Enable`
设为 `false`，保留用户文件的字节内容，避免这段启动瞬态。
真实用户存储加载后，其开关选择继续决定无线状态。

## 构建

`android12-source-lock.json` 固定 Android `android-12.1.0_r27` 的六个 Git 提交、
四份公开源码归档和摘要。准备目录需包含这些 Git 仓库和归档，以及：

- `vndk-include/`：API 32 的平台 libc++、HIDL 和相关公开头文件。
- `vndk-libs/`：该设备实际 Android 系统/Vendor 的 **AArch64** 运行库。
  包括 `libbase`、`libhidlbase`、`libutils`、`libcutils`、`libc++`、`libnl`、
  `libssl`、`libcrypto`、`liblog`、两个 keystore Wi-Fi 库和 supplicant 1.0–1.4 接口库。
- 独立参数指定的 Android NDK sysroot 和 Clang resource 目录。

平台 libc++ 使用 `__1` 命名空间，不能换成 NDK 的 `__ndk1` 头文件。
在 aarch64 Linux 构建机安装 Clang/LLVM 19、Meson、Ninja、Git、Python、
GNU make、pkg-config、patch 和 `hidl-gen`。已验证的生成器为 10.0.0+r36-3.1。

```sh
bash build-android-supplicant.sh PREPARED_INPUTS NDK_SYSROOT CLANG_RESOURCE NEW_OUTPUT
```

脚本从固定提交重新导出源码，在新目录生成接口、构建静态 D-Bus 库并链接实际 Android ABI。
`wpa-android12-dbus-mask-null.patch` 修复 Android 默认随机地址设置与 D-Bus 扫描组合时
空掩码引发的真实崩溃。输出含 supplicant、许可证、来源和输入摘要。

本地控制器使用 GIO、匹配的 libgbinder/libglibutil 头文件和库：

```sh
bash build-native-tools.sh GBINDER_INCLUDE GLIBUTIL_INCLUDE GBINDER_LIBDIR TARGET_LIBDIR NEW_OUTPUT
```

控制器为 Sailfish glibc 可执行文件；命名空间入口与 V9 配置解析器静态链接。
配置解析器只在显式迁移已有配置时使用，正常开关和连接无需再次读取 V9。
把这三个输出、Android supplicant、配套内核模块、许可证及来源摘要整理为已核验载荷后，
使用 [build-wifi-control-rpm.sh](../../halium/peripherals/build-wifi-control-rpm.sh) 构建二进制 RPM 与 SRPM。
旧 `build-wlan-station-rpm.sh` 入口转交同一构建器。
当前已部署版本为 `adaptation-marble-halium-wlan-station-0.2-2.aarch64`；
其余核心包及 initramfs 的文件摘要需与它一致后才能重启持久候选。

## 可重复探针

主机包装器从实际会话 `boot/status.log` 读取运行 ID 和 boot ID，使用同会话的
`boot/known_hosts` 严格核验主机密钥，并在任何测试前核对手机身份。
连接端点和私钥均由调用者显式传入。默认模式只读。

```sh
python3 probe-wifi-control.py --session SESSION --key PRIVATE_KEY --host PHONE_IP --port 2222
python3 probe-wifi-control.py --session SESSION --key PRIVATE_KEY --host PHONE_IP --mode connected
python3 probe-wifi-control.py --session SESSION --key PRIVATE_KEY --host PHONE_IP --mode cold-off
```

`connected` 同时要求实体关联、IPv4 地址、默认路径、rfkill 和域名 HTTPS 200。
`cold-off` 用于用户原先关闭 Wi-Fi 的新启动，在任何界面开启动作前运行：
要求服务在启动后 60 秒内拉起且没有自动重启、没有 HAL 启动记录、rfkill 关闭、无地址及无关联。
单独在已经开启过无线的启动上把开关关掉，不满足冷启动断言。

界面套件要求已保存且可自动连接的 WPA 网络、当前已连接、设备锁密码关闭，
以及放在 `/run` 下、显式指定 SHA-256 的 Goodix 触控探针。
不会导入密码、枚举或输出完整服务属性。测试暂时设置竖屏，结束时恢复原值。

```sh
python3 probe-wifi-control.py --session SESSION --key PRIVATE_KEY --host PHONE_IP \
  --mode ui-suite --service /net/connman/service/wifi_EXISTING_PROFILE_managed_psk \
  --touch /run/OWNED_DIRECTORY/probe-native-touch --touch-sha256 VERIFIED_SHA256
```

套件通过原版 invoker 启动 Settings，打开原版 Wi-Fi 页面，依次从 Goodix `event2`
点击关闭、开启、保存的网络。重新连接测试只在准备阶段设置 `AutoConnect=false`；
后续 `true` 必须来自界面进程。每次动作均核对 D-Bus 调用的属性和值、
发送者对应的 Settings PID，再核对内核状态与真实联网结果。
界面坐标为当前 1080×2400、竖屏默认缩放的 Marble 布局。
`--mode ui-off` 只执行关闭并保留关闭状态，适合准备下一次冷启动；
`--mode ui-on` 要求初始关闭，只执行原版界面的开启动作。

Android `lshal` 对其他命名空间进程可能返回 `EX_OSFILE=72`。
探针记录该状态，仍要求 Wi-Fi 1.5 和 supplicant 1.4 两个实例逐项存在；
同时核对真正拥有 D-Bus 名称的 supplicant PID，超时和其他失败均拒绝。

## 真机证据

2026-12-13 的 UFS FIT 冷启动 `33574606-d799-4749-8c24-a11cdd7df89c`
使用 Linux 7.2.8、Sailfish 5.3.0.26、Android API 32 和 station 0.2-2。
用户关无线时，登录后检查未发现任何先行 HAL 启动。
原版设置的开关和保存网络点击均完成实体关联、DHCP、DNS 和 HTTPS 200。
仓库通用界面套件也已在同次启动完成三项动作，恢复竖屏设置，保留连接。

[冷启动关闭状态](../../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/wifi-off-readiness.log) ·
[通用界面套件](../../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/generic-wifi-ui-suite.log) ·
[设置画面](../../../../../work/marble-mainline/strict-halium/r53-wifi-control/cold-v2/wifi-settings-connected.png) ·
[全新 Android 构建](../../../../../work/marble-mainline/strict-halium/r53-wifi-control/repro-build.log) ·
[本地工具构建](../../../../../work/marble-mainline/strict-halium/r53-wifi-control/native-tools-repro-build.log)

当前启动器仍由临时 RAM 启动，然后从 UFS 读取 FIT 和独立根。
这验证了无需第二次 USB 内核下载；最终 A 槽部署和菜单回退另行验收。
