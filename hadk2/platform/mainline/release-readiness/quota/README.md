# Marble 配额复验

[结果与原始记录](../../../../../../work/marble-mainline/quota-20261219/RESULT.md)

~~~sh
R=platforms/xiaomi/marble-sailfish/mainline/release-readiness
D=work/marble-mainline/quota-20261219
python3 -B "$R/quota/verify.py" "$D" | cmp - "$D/verified.json"
python3 -B "$R/quota/guest.py" "$D" "$(date +%Y%m%d%H%M%S)"
~~~

第一条命令检查历史数据，第二条运行新的两次独立 QEMU 启动。使用现有的已校验空卷，测试盘写入仅发生于临时常规文件内，未连接实体块设备或外部网络。

[account.c](account.c)中只有本用户的查询，没有设置上限的调用。[build.sh](build.sh)在 ARM64 Linux 上独立编译两次。[phone.sh](phone.sh)与项目绑定到单次启动的上传器配合使用，默认仅查询。显式设置 QUOTA_MODE=measure 时用普通用户写自己的匿名临时文件，检查后立即关闭。预先核对空间、额度余量、设备、文件系统、用户、屏幕状态及软件版本。

[guest-policy.c](guest-policy.c)仅用于指定的虚拟机测试盘，不会上传到手机。构建机 [fixture.sh](fixture.sh) 创建独立卷并检查完整性。重建空盘时 UUID 和时间可能不同，复验以归档空卷及程序摘要为准。
