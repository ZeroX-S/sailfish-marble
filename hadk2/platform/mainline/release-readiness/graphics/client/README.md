# Marble 应用侧 Wayland 与 KGSL 回归

[本轮实机报告](../../../../../../../work/marble-mainline/graphics-client-20261219/RESULT.md) · [渲染器原有试验](../README.md) · [验收表](../../../../../../../work/marble-mainline/integration-20261219/MATRIX.md)

## 在本机复核

从仓库根目录执行。保留原先图形包、手机测试日志、私有计算器帧、构建清单和 Jolla 仓库元数据。以下命令不连接手机，不编译，不启动服务。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/graphics/client
D=work/marble-mainline/graphics-client-20261219
nice -n 19 python3 -B "$S/audit.py" "$D" | cmp - "$D/verified.json"
nice -n 19 python3 -B "$S/calculation.py" "$D" | cmp - "$D/verified-calc.json"
nice -n 19 python3 -B "$S/proof-image.py" "$D" | cmp - "$D/picture.json"
~~~

## 试验顺序

1. [设备状态](facts.sh)确认机型、当前系统版本、图形库、应用身份、现用显示服务的 PID 和套接字。实际测试依赖绑定的启动编号、当前 Lipstick 进程和本次启动的套接字身份。这些值在再次开机后须独立复核。
2. [单文件编译](native.py)复用设备的隔离 ARM64 工具环境，使用已核对的 Wayland 和 libhybris 头文件。应用侧[真实连接](wayland.c)没有创建、提交表面或绑定输入设备的代码。先做[共享格式对照](protocol.sh)。注册表中只检查显示和渲染需要的接口。再用[临时包试验](trial.py)验证显式的 Wayland EGLDisplay、无表面的 GLES 上下文、读回图案及未附着的缓冲区生命周期。
3. [私有服务构建](server.py)以原有测试程序为基线，按实际输出改用协议版本 3、1080×2400 和名义 120 Hz。真实协议控制记录还用于校验构建前提。原来的 v4 基线保持可单独复现。通过[窗口试验](private.py)运行尺寸变化、Qt Quick 和预乘透明度。应用和测试服务间只通过 socketpair 连接，私有挂载中屏蔽实际桌面的套接字。
4. [计算器服务构建](calc-build.py)复用相同的协议实现，加入[附属窗口](roles.inc)、[私有键盘和图片采集](calculator.inc)及[焦点往返](focus.inc)。编译器和 libxkbcommon 开发包均来自已核验的 Sailfish 仓库，未在生产根安装工具。仅在[独立目录](private-view.sh)用普通用户执行[原版计算器](app.sh)。[试验入口](calculator.py)只接收规定的编号和算式。图像来自临时会话，未访问用户桌面和历史数据。
5. [KGSL 核对](../measure.py)要求独立跟踪、提交与退役对应、上下文成对销毁、空闲对照、无跟踪丢失和零 GPU 故障计数。只保存必要的数值字段，不保存其他应用名称、命令缓冲或进程内容。使用已核对的私有渲染包，生产系统不替换 libhybris、EGL 或应用文件。仅在临时 RPM 根执行安装与移除，要求恢复全部包记录。
6. [收尾复核](final.sh)核对历史 AHB 记录、关键进程和音频候选 11。实际桌面依旧运行原厂图形库。Sailjail、实体桌面交互和显示合成需要新的独立证据。

## 失败与限制

原有私有服务器只处理少量窗口请求。真实 Silica 使用了 wl_shell_surface 的 set_transient。首次失败和私有偏好服务缺失时的诊断均保留，未计入成功试验。后来的对照用空白临时偏好环境。首次提示可能改变表达式垂直位置，数字匹配使用各自的基线。截图只用于复核私有测试画面。没有将临时程序作为正式应用、修改启动器或切换生产合成器。
