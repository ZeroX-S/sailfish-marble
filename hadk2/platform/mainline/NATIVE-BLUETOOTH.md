# Marble 主线蓝牙地址检查

实机的 WCN6855 已通过 UART 初始化和固件下载。随后内核 MGMT 报告 0 个已配置控制器、1 个未配置控制器，缺少的选项为 `MGMT_OPTION_PUBLIC_ADDRESS`。BlueZ 启动时没有提供 `Adapter1`。固定版 `hpnv21g.bin` 的地址记录与 Qualcomm 上游默认值一致，当前 Marble 设备树也没有 `local-bd-address`。 [实机 MGMT 回读](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/peripherals-native-bluetooth.log) · [固定固件审计](../../../../work/marble-mainline/peripherals-current/bluetooth-address-audit/pinned-generic-nvm.log)

## 原厂地址来源

已核对 SHA-256 的原厂 Vendor 中，QTI Bluetooth HAL 带有 `/data/vendor/mac_addr/bt.mac`、`ro.vendor.bt.bdaddr` 和 `persist.vendor.service.bdroid.bdaddr`。同镜像的 `libbtnv.so` 将 `/mnt/vendor/persist/bluetooth` 和 `.bt_nv.bin` 拼成读取路径。它按三字节头读取记录，分别为项目编号、标志和负载长度，项目 1 对应六字节地址。原厂 `bt_nv_is_random_addr` 将项目 1 的零标志识别为随机生成值。之前隔离的 v9 QTI 试验进入过随机回退分支，该会话的地址来源属于软件生成。 [原厂符号与路径审计](../../../../work/marble-mainline/peripherals-current/bluetooth-address-audit/vendor-bdaddr-abi.log) · [NV 文件 ABI](../../../../work/marble-mainline/peripherals-current/bluetooth-address-audit/vendor-btnv-disassembly.log)

在匹配的真机启动中，先确认到装有原厂数据的 `persist` 分区身份，再在独立挂载命名空间用 `ro,noload,nosuid,nodev,noexec` 读取这个单独文件。项目已有按 `PARTNAME=persist` 核对并以同样选项挂载的用例。地址检查器从标准输入读取，只输出判定类别。二进制 NV 模式识别厂商随机标志和常见占位值，并保留原始字节序。文本模式只验证格式和占位值。 [地址检查器](probe-marble-bt-address.c) · [已有只读挂载](../sensors/probe-native-ssc.sh)

RAM 10 的真机检查成功只读挂载了物理 `persist`，该分区没有 `bluetooth` 目录。这个启动会话的 `androidboot.btmacaddr` 与三个已核对的 Android 地址属性均为空。已保留无地址的控制器状态，待可信地址来源出现后再验证 BlueZ。 [真机来源检查](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/peripherals-10-bt-persist.log)

```sh
probe-marble-bt-address --vendor-nv < "$READ_ONLY_PERSIST/bluetooth/.bt_nv.bin"
```

## 7.2.8 的地址配置时序

1. 驱动下载 WCN6855 NV 配置，并抄录地址项目供比较。控制器回读与 NV 占位值相同时，驱动设置 `HCI_QUIRK_USE_BDADDR_PROPERTY`，优先查找板级 `local-bd-address`。只有先确认来源的地址才能用于后续实测。上游记录 WCN6855 支持片上 OTP，生产商也可能另存地址。 [上游地址判定](https://lists.openwall.net/linux-kernel/2024/04/16/517) · [WCN6855 字节序](https://lkml.iu.edu/2403.2/03506.html)
2. 对当前处于未配置状态且关闭的控制器，MGMT `Set Public Address` 将值放入本次内核的 HCI 设备状态，再触发配置用上电。7.2.8 在控制器初始化时才通过 UART 发送 `0xfc14`。功能验收应等待控制器出现在已配置的 MGMT 列表，并私下比较实际 HCI 地址和已验证来源，然后检查 BlueZ `Adapter1`。 [BlueZ MGMT 接口](https://github.com/bluez/bluez/wiki/MGMT)
3. WCN6855 的驱动重新上电会重跑固件初始化。已设置的无效地址 quirk 会触发内核在同一 HCI 实例重用地址。重建 HCI 实例或重启内核后要重新取证。公开的 `0xfc14` 对照实测来自 WCN7850，Marble 的实际掉电和重载行为仍需同机验证。当前 7.2.8 构建启用了 BR/EDR，LE、RFCOMM 和 BNEP 仍未启用。 [上游重载对照](https://lore-kernel.gnuweeb.org/all/20261208-upstream-bt-public-addr-v1-1-f52caa314682%40gmail.com/T/)
