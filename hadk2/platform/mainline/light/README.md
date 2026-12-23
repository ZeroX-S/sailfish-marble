# Marble 环境光和面板上电

后续已在[现用手机](current/README.md)装入背光修正包，真实进程待激活。回退先处理该包，再处理原有监控和 Qt。下文保留初次单独校验。

[本轮结果](../../../../../work/marble-mainline/brightness-20261219/RESULT.md) · [项目清单](../../../../../docs/marble-v9-parity-plan.md)

## 复核与边界

从仓库根目录执行。前两行设置源码和记录目录，以下复核不访问手机。

~~~sh
S=platforms/xiaomi/marble-sailfish/mainline/light
D=work/marble-mainline/brightness-20261219
set -eo pipefail
python3 -B "$S/check.py" "$D" | cmp - "$D/results.json"
python3 -B "$S/abi.py" "$D" | cmp - "$D/abi.json"
python3 -B "$S/replay.py" "$D"
~~~

原机为 Sailfish OS 5.3.0.26、Linux 7.2.8、std19。使用先前已验证的 SSH 端点和本次启动编号，其他启动不能沿用该编号。选择未使用的输出名。所有设备编译均复用 [单核编译工具](../release-readiness/als/events/build.py)，临时内存目录、单任务、CPU 0、nice 19。工作目录保留源文件、编译输入摘要和运行记录。

- [实际载入检查](../release-readiness/system/next-start.sh)接受旧版和当前光感包。核对 MCE、Qt、DSME、libhybris 和 SensorFW 的实际映射。相同内容的已绑定旧 inode 还需验证进程视图的文件摘要和执行映射。设置 EXPECT_LOADED=1 时，存在尚未加载的模块会返回非零。
- [Qt 编译](qt-build.py)在已核对的 Qt 5.6 源码上使用[首事件修正](../release-readiness/als/events/ambient.patch)，保留 12 种后端的注册逻辑。链接时只导出两个插件入口。[打包](qt-package.py)同时适配两处精确的版本依赖。原版共享库和发布包摘要分别来自 [本机与仓库对照](../../../../../work/marble-mainline/signatures-20261219/RESULT.md)。
- [Qt 事务](qt-trial.py)的 trial 模式验证实际脚本升级和回退。默认路径测试不设置 QT_PLUGIN_PATH。[客户端](client.sh)只临时请求环境光待机采样，所有接口按自己的会话退出。apply 仅用于同一启动和更新前清单，live 只复验新进程。restore 只对更新后的精确清单操作。运行脚本使用已经绑定的 upload-probe.py，不提供通用远程安装入口。
- [亮屏时间线](sequence.sh)默认仅检查跟踪能力。locked 模式会短暂点亮空闲锁屏，原有服务、空闲状态、触控锁、通话和显示状态均须符合实测条件。记录亮度写入的值和返回结果、面板驱动函数时间戳，不捕获应用内容或输入。符号位置用 [offset.py](offset.py) 从已校验的 MCE 文件读取。
- [显示模块](display.py)修改 MCE 1.122.7 的 STM_WAIT_RESUME 分支。仅当已知 0b 面板仍为断电状态、合成器可用且未切换、正由熄屏转向亮屏、原路径准备写 1 时延后预写。[对照](delay.py)使用私有 D-Bus、PID 及挂载空间，假面板和合成器不接触真实设备。[联合场景](roundtrip.py)在真实 MCE 和 SensorFW 中输入合成照度。[内存安装](package-trial.py)强制错误基线被拒绝、确认原始包可撤销、撤销后再从临时根导出的同一文件完成两次亮灭。
- [原始环境光检查](raw.c)按本地 libssc 的 [ssc-sensor-light.proto](../../../../../work/marble/native-peripherals/libssc/data/ssc-sensor-light.proto) 读取稳定字段。第二个数值没有转换成 lux。输出仅限环境光。不存在录音、相机采集、控制校准、写用户数据或更改偏好的代码。

## 本次更新的回退顺序

后续已装[服务监控包](../supervision/README.md)。请先核对并恢复该包对应的旧清单，再使用本节的三包恢复流程。

当前生产系统尚未装背光时序模块。需要撤销本轮 Qt 更新时，先用 [post.sh](post.sh) 对照包头及实际服务身份，确认 798 条包头的摘要为 `87cd69b756c38152156a1c8c2e55d65eb102439e4995365f0136f17bc860c965`。从 [undo1.tar](../../../../../work/marble-mainline/brightness-20261219/undo1.tar) 配合 [undo1.sh](../../../../../work/marble-mainline/brightness-20261219/undo1.sh) 使用归档的 upload-probe.py 做三包一起的降级。恢复目标为 `45baf6ed569125dd238d64801dd1c88a5170a532ee7ef79ad513793519cb63f1`。有资格撤销时仍须核对进程绑定，不能按版本号臆测现有进程已重载。后续安装其他包、服务重启或手机重启后必须重新核对目标，勿直接复用历史入口。

本次只在手机私有根执行过反向事务。临时回退不替代实机整机回退。背光包若后续另行启用，必须先撤销其对光感包第 4 版的依赖，再评估三包降级。前一批十包的恢复入口只接受三包已恢复后的历史清单。
