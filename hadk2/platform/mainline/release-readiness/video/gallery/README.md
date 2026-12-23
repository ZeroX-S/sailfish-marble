# Marble 图库与缩略图回归

[实机结果](../../../../../../../work/marble-mainline/gallery-20261219/RESULT.md) · [缓存修正](0001-nemo-skip-missing-original.patch) · [独立 RPM](gallery-preview.spec) · [离线复核](audit.py)

## 验证范围

手机使用 Sailfish OS 5.3.0.26、Linux 7.2.8。测试将 [LocalSearch 和 Tracker3 的服务配置](inventory.sh)、[实际图库组件和查询](interfaces.sh)、[Qt 包](view.sh)、[缩略图接口](thumb-interfaces.sh)与[服务端库](library.sh)分开核对。真实用户会话仅检查进程和运行环境，所有媒体文件、索引查询、缓存与测试 D-Bus 均在临时根内。

[会话入口](envelope.sh)要求指定的板型、系统、旧启动编号、熄屏、电池温度条件与原 LocalSearch、Lipstick 进程。它创建全新的 /run 目录，在独立挂载、PID、网络、UTS、IPC 命名空间内运行[临时根](private.sh)。只读挂载系统程序。普通测试用户只能看到新建的主目录、本次的会话总线和 null、zero、random、urandom。没有真实照片、录音、音频、摄像头、触控、GPU 或显示设备。PID 命名空间结束后，检查临时挂载已退出，再删除本次目录。

[测试脚本](job.sh)从真实安装并校验过的 gallery.qml 提取四个模型，用 [Qt 测试容器](models.qml)加载原查询、过滤、排序和自动更新。通过系统的 qt5-qtdeclarative-qmlscene 与 minimal 平台运行，未连接真实桌面。测试只比对数据、委托构造与 thumbnaild 生成的缓存。没有用 QML 初始状态或 JPEG 文件证明屏幕实际显示。每次变更须同时符合 QML 与独立 SPARQL 的结果。

## 构建和撤销

[上游缩略图库](https://github.com/sailfishos/nemo-qml-plugin-thumbnailer/tree/1.0.12/src/lib)与[上游服务](https://github.com/sailfishos/thumbnaild/tree/0.1.3/src)分别按 1.0.12、0.1.3 归档。使用带许可证的原版源码。开发包和 qmlscene 以 [Jolla 仓库索引](../../../../../../../work/marble-mainline/signatures-20261219/RESULT.md)校验，未安装进系统。用 [源码转换](build-cache.py)校验归档、生成补丁、组装已有工具包。在手机单 CPU 低优先级运行 [编译](compile.sh)，每次只编译一个源文件并在两个文件之间暂停。保留真实 mlite5 和 Qt 私有图像头文件。通过 [打包工具](pack.py)和[无编译器的打包步骤](pack.sh)产生独立的 1.0.12-1 工程包。

[独立验证入口](run.py)只接受既有设备绑定和新的 runN。附加 packN 时会检查 RPM 的摘要，再经[独立 RPM 数据库](staging.sh)校验 NEVRA、包头、依赖、脚本和文件范围，执行试装、安装、文件核对。测试仅给临时 thumbnaild 子进程指定私有库，分别在试验前后核对进程和映射。主机和系统服务不变。正常或测试进程失败时都会尝试在副本中撤包，并比较前后清单。外层出错时只清理本次临时目录。旧目录和残余挂载会阻止下一次运行。

## 本地重放

从项目根目录依次执行。第一组不连接手机或启动编译器。最后的像素检查需 Pillow，读取的是合成图的回传数据，不能代替实际显示验收。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/video/gallery
D=work/marble-mainline/gallery-20261219
nice -n 19 python3 -B "$S/build-cache.py" --check "$D" | cmp - "$D/patched.json"
nice -n 19 python3 -B "$S/audit.py" "$D" | cmp - "$D/verified.json"
PY="$HOME/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3"
nice -n 19 "$PY" -B "$S/pixels.py" "$D" | cmp - "$D/pixels.json"
~~~

[最终清理](after.sh)不读取真实索引、缩略图或用户文件。该包不修改系统服务、Sailjail 权限、桌面入口、公共库或 Qt 插件目录，安装在副本之外的效果与撤销尚未验证。正式接入需要分别核对 thumbnaild、图库 QML 插件和真实窗口，确认没有新旧库混用或缓存策略回退。
