# Sailfish IPHB 延迟和取消试验

[本次实机结果](../../../../../../work/marble-mainline/heartbeat-20261219/RESULT.md) · [机器核对](../../../../../../work/marble-mainline/heartbeat-20261219/verified.json)

在仓库根目录可离线执行以下检查。只针对已有记录，不会启动定时任务。

~~~sh
R=platforms/xiaomi/marble-sailfish/mainline/release-readiness
D=work/marble-mainline/heartbeat-20261219
python3 -B "$R/heartbeat/verify.py" "$D" | cmp - "$D/verified.json"
~~~

[客户端](listen.c)以普通用户连接发行版 libiphb 1.2.8，核对 Unix 对端为实际 DSME 进程。首先检查非法时间参数，再以两个客户端对照主动和被动请求，实际检查返回的等待时长和清空后的状态。还会发送仅作用于本次客户端的取消请求。没有设置个人日历或播放提示的逻辑。

[构建脚本](build.sh)仅用于本项目 Linux ARM64 构建根，同目录放入 libiphb 1.2.8 的 libiphb.h、客户端和脚本。使用已导出的 Sailfish sysroot 和经校验的 lab8 库，编译两次后再次比较二进制摘要。测试前使用 [status.sh](status.sh) 核对版本、设备和电源条件。现用 [真机包装](phone.sh)只允许本次 Linux 7.2.8 在未进入自动休眠的情况下运行，不能直接用来验收 hadk2 或深睡。普通用户的短时请求带 resume 标志，不会设置持久 timed 事件或主动请求挂起。测试不会操作音频、屏幕或相机。
