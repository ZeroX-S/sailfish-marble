# Marble 主线的 Sailfish 传感器接入

RAM 10 的签名 SLPI 固件通过了六类原始 SSC 采样。v9 的既有 `ssc-accelerometer-uinput` 程序可分别发布加速度、光照、距离、陀螺仪和磁力五个 evdev 节点。SensorFW 的方向和罗盘后端由这些输入派生。R5 仍包含与 v9 同版的 SensorFW 0.15.3 和 QtSensors 5.6.3；复用的是 v9 的用户空间适配和配置。 [实机 SSC 样本](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/peripherals-10-slpi-isolated-restart.log) · [既有 evdev 桥](../sensors/ssc-accelerometer-uinput.c) · [Sailfish 子系统指南](https://hadk.sailfishos.org/subsystems/)

## 应用后端

供离线验证的 R5 根安装了 SensorFW 的 Qt 插件，但缺少 `/etc/xdg/QtProject/Sensors.conf`。Qt 5.6 的插件通过系统范围的 QSettings 读取文件的 `[Default]` 组，并据此注册后端。离线测试让原版 R5 SensorFW 在专用总线上运行，输入来自 Linux 虚拟输入设备。普通用户起初看到 0 个后端。将与 v9 内容相同的配置挂到私有命名空间的 `/etc/xdg/QtProject/Sensors.conf` 后，普通用户看到全部 8 个后端。 [v9 QtSensors 配置](../sensors/marble-qt-sensors.conf) · [初次配置对照](../../../../work/marble-mainline/peripherals-current/sensorfw-r5/r5-synthetic-uinput-with-config.log) · [Qt 5.6 注册逻辑](https://github.com/qt/qtsensors/blob/099b3a7442a553aedf4d5bb8955dabcae4dae66c/src/plugins/sensors/sensorfw/main.cpp)

随后保持原版 R5 D-Bus 策略、v9 evdev 适配和 UID/GID 100000 不变，只改变私有测试根是否有正常的 `defaultuser` 账户记录。没有记录时，应用连接了 D-Bus Unix 套接字，但总线随后关闭连接，应用没有连接 `/run/sensord.sock`，8 项读数均失败。有普通账户记录时，总线认证通过，应用为 8 个后端建立数据连接，全部收到合成输入样本。两组均使用相同的 UID/GID 和组集合。 [原版策略同 UID 对照](../../../../work/marble-mainline/peripherals-current/sensorfw-r5/r5-synthetic-stock-policy-account-ab.log)

## 真机应用读数

RAM 13 真机在单独重启 SLPI 后复验了六类原始 SSC 数据。五个 v9 evdev 桥从同一 SLPI 接收实时数据，原版 SensorFW 在私有 RAM 命名空间使用原版 D-Bus 策略。实际 `defaultuser` 的探针通过八个 Qt 默认后端取得递增时间戳的回调。加速度、陀螺仪、磁力和罗盘各取得 2 个读数，原始光照、环境光、距离和方向各取得 1 个。原系统总线在清理后仍在线，试验守护进程与私有目录已移除。 [RAM 13 观察记录](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/peripherals-13-sensor-app.log) · [清理](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/peripherals-13-sensor-app-cleanup.log)

`phone-native-sensor-retest.sh` 的 `--sensorfw` 选项将普通应用检查与实时 Registry 守护进程的生命周期绑定。 `probe-qt-sensorfw --catalog-only` 检查后端目录。 `--read` 以普通应用用户使用默认后端，等待递增时间戳的读数，然后停止传感器。自动旋转、光照或遮挡变化仍需实际动作与读数变化配对验证。 [入口脚本](phone-native-sensorfw-qt.sh) · [Qt 应用探针](probe-qt-sensorfw.cpp)
