# Marble 主线内核的 Halium 蓝牙

[12 月 20 日实机复核](discovery/README.md)使用 adaptation-marble-halium-bluetooth-0.1-56.aarch64，已验证显式停止发现、扫描中客户端离开及再次发现。设备的可配对、电源与无线开关均已复查。配对、OBEX 和音频仍待验收。

下文的 0.1-4 对应 12 月 13 日历史冷启动。
原厂 Qualcomm HIDL HCI 服务访问 GENI UART 和只读 `bluetooth_b` 固件，
bluebinder 经 VHCI 向主系统提供控制器，原版 BlueZ 与 ConnMan 管理蓝牙。
内核保持已验证的 102.4 MHz UART 时钟及显式 RTS 处理。

`marble-btpower.c` 把原厂电源 ioctl 连接到主线 WCN pwrseq，
与 Wi-Fi 共用供电状态的引用计数。包内服务负责模块、串口别名和固件挂载的生命周期。
持久 bootstrap 不提前加载它负责的 ECC/ECDH、Bluetooth、RFCOMM、BNEP 和 VHCI 模块。

## 匹配内核构建

`build-matched-assets.sh` 从完整内核包取六个 Bluetooth/crypto 模块，
并用相同 `.config` 和 `Module.symvers` 的已准备内核头构建板级电源模块：

```sh
PATH=/usr/lib/llvm-19/bin:$PATH bash build-matched-assets.sh \
  KERNEL_BUNDLE PREPARED_KERNEL_SOURCE PREPARED_HEADERS NEW_OUTPUT
```

脚本校验内核包清单，逐项验证模块 vermagic，检查全部导入符号在该次内核构建中有导出。
运行前的 `kernel-symbols` 清单只包含包外依赖：同包模块之间提供的符号会在加载时出现，
不能要求它们在第一个模块加载前就存在。所有原始模块及来源清单都有 SHA-256。

使用 [build-bluetooth-stack-rpm.sh](../../halium/peripherals/build-bluetooth-stack-rpm.sh)
将该目录和已核验的 bluebinder 构建为适配 RPM。
当前运行内核 Image SHA-256 为
`54eafa9c8c29f095ec7c8608ba41632bec51d7635ae52b83b17ce3a7092020d0`。

## 冷启动验收

2026-12-13 的实体启动 `d1f27d84-5dae-4e8c-9fa4-112b95d7959c`
自动拉起设备准备、bluebinder 和 BlueZ，三个单元均在启动后 60 秒内开始并返回 success。
系统没有失败单元。原厂 HAL 回报真实芯片版本 `0x400c1211`，
BlueZ 创建 `hci0`，原有 Vendor 生成的私有地址文件摘要保持不变。

普通用户通过原版 ConnMan 开启蓝牙，BlueZ 实际开始及停止发现，收到 14 个新设备事件，
并提供 `org.bluez.NetworkServer1`。测试后恢复蓝牙关闭。
同次启动的原版 Wi-Fi 界面关联、HTTPS 200 及显示、UFS、MTP／ECM 回归均通过。

冷启动的原始 cold-v4 日志当前未在工作区找到。以上保留历史描述，复验以[当前的三次实机记录](../../../../../work/marble-mainline/bluetooth-20261220/RESULT.md)为准。该试验没有验证冷启动时序。
