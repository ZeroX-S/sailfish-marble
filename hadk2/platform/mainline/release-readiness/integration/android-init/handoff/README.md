# Marble 硬件容器启动与 Health 试验

[真机试验记录](../../../../../../../../work/marble-mainline/init-handoff-20261219/RESULT.md)区分实机只读现状、独立 Binder 服务、文件挂载回退和仍待验证的完整启动。

## 离线复核

在仓库根目录依次执行，要求本机保留现有证据目录。下列命令不连接手机，不编译，也不运行 Android 主程序。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/integration/android-init/handoff
D=work/marble-mainline/init-handoff-20261219
nice -n 19 python3 -B "$S/verify-health.py" "$D" | cmp - "$D/verified-health.json"
nice -n 19 python3 -B "$S/audit.py" "$D" | cmp - "$D/verified.json"
nice -n 19 python3 -B "$S/verify-roles.py" "$D" | cmp - "$D/verified-roles.json"
~~~

## 证据边界

- [私有环境](view.sh)限制在一个小核，使用原厂库、独立 binderfs、新 PID 和网络命名空间。原系统的只读属性文件可见，控制套接字不可见。[Health 读数](health.sh)核对实际接口及主线电池输入。[注册前调用](first.py)验证声明与服务请求匹配，测试程序手动启动私有服务。未控制生产服务或进行定位。
- [启动输入](rules.py)只读取原先捕获的 216 个 init 文件，再由[候选生成](candidate.py)纳入第 1 版脚本修正与相同供体的程序身份。只接受固定设备、系统和清单。[第 2 版](stage.py)和[第 3 版](radio_policy.py)均在单独目录生成。[条件比较](predicates.py)按 [Android 12.1 属性匹配逻辑](https://raw.githubusercontent.com/aosp-mirror/platform_system_core/android-12.1.0_r1/init/action.cpp)对照已有状态，未重放所有时序。
- [文件回退](mounts.sh)和[设备包装器](mount-wrapper.sh)只允许在临时副本工作。两版中的候选文件不能在当前 Android 命名空间执行。普通启动仍使用[既有联合判据](../../check-boot.py)的七份输入，另需完整非生产启动和真实硬件回归。
- 文件副本与日志保留在本机。未在候选包中分发供体内容。未提供或运行自动安装程序。
