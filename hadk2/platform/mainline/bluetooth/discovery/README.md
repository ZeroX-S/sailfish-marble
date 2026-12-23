# 蓝牙发现实机复验

[本次记录](../../../../../../work/marble-mainline/bluetooth-20261220/RESULT.md) · [离线检查结果](../../../../../../work/marble-mainline/bluetooth-20261220/verified.json)

在仓库根目录运行下列命令只会读取留存的脚本和日志。

~~~sh
S=platforms/xiaomi/marble-sailfish/mainline/bluetooth/discovery
D=work/marble-mainline/bluetooth-20261220
set -eo pipefail
python3 -B "$S/verify.py" "$D" | cmp - "$D/verified.json"
~~~

[日常状态](snapshot.sh)、[组件清点](view.sh)和[设置页路径](settings.sh)是被动检查。电源和发现由用户态的 [Discovery.qml](Discovery.qml) 完成。它使用和设置页相同的 ConnMan 电源属性、BluezQt 适配器和未配对列表。原程序运行在私有 HOME，最小 Qt 平台，无用户会话总线、图形窗口或音频访问。包内不包含地址或配对端。BlueZ 的发现会话与调用方绑定，不能用两个不同的命令行 D-Bus 客户端分别验证开始和停止。

[生成器](prepare.py)接收上述 D、场景和新的同名前缀加数字编号，默认 inspect 只查看，discovery 在同一客户端停止，release 在扫描中退出。实际发起事务使用会话中已绑定的 upload-probe.py、对应的 tar 与 sh 文件及至少 60 秒的外层超时。只适用于本次设备启动和经过核对的系统包。要求建立前蓝牙关闭、无设备或连接、Wi-Fi 在线、无通话、锁屏空闲。活动事务会短暂打开蓝牙并在结束时核对电源、软硬阻断和配对标志。出现其他连接或会话时停止测试，不移除设备对象或修改配对关系。旧的 [Pairable 恢复记录](../../../../../../work/marble-mainline/bluetooth-20261220/restore1.log)只对应首次失败，当前没有待恢复的开关。
