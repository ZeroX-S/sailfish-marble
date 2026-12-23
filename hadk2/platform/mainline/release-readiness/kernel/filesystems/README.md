# Marble 文件系统复验

[结果](../../../../../../../work/marble-mainline/filesystems-20261219/RESULT.md) · [机器可读汇总](../../../../../../../work/marble-mainline/filesystems-20261219/verified.json)

在项目根运行第一条命令可只读重放已有结果。后续命令分别启动 3 个本地文件系统来宾和 2 个仅含回环接口的协议来宾。脚本要求新的编号，禁止覆盖记录。需要现有核对过的内核、模块清单、测试介质和 ARM64 HVF。

~~~sh
F=platforms/xiaomi/marble-sailfish/mainline/release-readiness/kernel/filesystems
D=work/marble-mainline/filesystems-20261219
python3 -B "$F/verify.py" "$D" | cmp - "$D/verified.json"
id=$(date +%Y%m%d%H%M%S)
python3 -B "$F/run.py" "$D" run"$id"
python3 -B "$F/share.py" "$D" nfs "$id"
python3 -B "$F/share.py" "$D" smb "$id"
~~~

[prepare.sh](prepare.sh)只在 Linux 构建机的新 fs-lab 目录创建临时普通文件。各文件系统有各自的卷标和创建时间，已归档版本固定摘要。换新介质时需独立记录摘要。[get-loopback.sh](get-loopback.sh)与[pack-loopback.py](pack-loopback.py)用于 ARM64 构建机的测试服务打包。仅在构建目录解包，未在宿主安装服务。实际运行器只接受固定的 231 个文件及对应摘要。虚拟机无外部网络、USB 直通和用户数据。测试介质与服务不属于手机发行载荷。

[phone.sh](phone.sh)只查询手机内核配置、模块文件、已注册文件系统和现用挂载。不能用虚拟机文件的读写结果替代手机上的挂载验证。
