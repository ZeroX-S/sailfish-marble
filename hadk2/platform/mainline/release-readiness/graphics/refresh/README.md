# Marble M16T 36 0d 0b 全模式设置试验

[设备结果](../../../../../../../work/marble-mainline/display-rates-20261219/RESULT.md) · [实验补丁](0001-marble-0b-full-modesets.patch) · [项目清单](../../../../../../../docs/marble-v9-parity-plan.md)

此目录独立于现有内核配方。应用点在 pmaports 的 60 份补丁和项目 `dpu-sde-7.2.8/0012` 之后。没有把补丁加入默认序列，当前引导文件不含开关。两个独立 ARM64 实验程序只验证抽取的 C 函数。尚无完整内核编译、板级时钟、电气、实体扫描、亮灭屏与图形服务恢复结论。

## 重放

在仓库根目录顺序执行。需要本地归档、Git 和 fdtput。下面的命令不接入手机、不启动构建环境，设备树试验在临时目录内结束。

~~~sh
set -eo pipefail
S=platforms/xiaomi/marble-sailfish/mainline/release-readiness/graphics/refresh
D=work/marble-mainline/display-rates-20261219
nice -n 19 python3 -B "$S/baseline.py" --verify "$D" | cmp - "$D/baseline.json"
nice -n 19 python3 -B "$S/board.py" "$D" | cmp - "$D/panel.json"
nice -n 19 python3 -B "$S/physical.py" "$D" | cmp - "$D/physical.json"
nice -n 19 python3 -B "$S/native.py" --check "$D" | cmp - "$D/source.json"
nice -n 19 python3 -B "$S/audit.py" "$D" | cmp - "$D/verified.json"
~~~

1. [输入提取](inputs.py)用 `--extract` 和 `--host` 在新的同名目录依次提取固定内核归档的两组小文件，只允许新目录。每组先以 2 MiB/s 核对 SHA-512。已有记录可直接重放。[源码还原](baseline.py)按 APKBUILD 与工程补丁清单逐项校验。旧面板副本对应 0009 之前的版本。最终源码额外包含原厂电源负载三项。
2. [板级检查](board.py)核对原厂覆盖第 13 项、同机 Android 运行时设备树、V9、当前 SFOS 只读结果及离线组合中的 FDT。只在匿名临时目录中增删开关，关闭时直接使用未改动的原始树。[历史样本](physical.py)按 [33 份摘要](te-history.sha256)核对原始启动、HWC2 和 TE 记录，并复原额外的 DPU 代码。
3. [测试程序生成器](native.py)保留 DRM 时序比较、面板复位与初始化、PPS 发送调用、模式选择、SDE 格式化和原子回调。[内存后端](test.c)替换 DRM 对象存储、供电、GPIO、时钟等待和 DSI 传输。没有运行实际桥注册、内核调度或厂商 Composer。实验中可执行的所有调用都限定在受测进程及其私有数据内。
4. 已记录的独立构建用 `native.py --model DIR runN BINDING` 按现有绑定连接这次启动。入口限已核验系统、息屏、空闲编译器和电量温度条件。传输上限 1 MiB/s。一次只允许一个工具目录，CPU 0、nice 19。[编译入口](compile.sh)要求无特权、私有网络和挂载、四个基础字符设备以及空的 sysfs。编译一个 C 单元，核对导入和机器指令后执行两遍。[复核](audit.py)将构建输入、ELF 和两轮执行按完整记录逐项关联。只读检查用 [state.sh](state.sh) 和 [finish.sh](finish.sh)。
5. 实验性开关是面板节点的空属性 `xiaomi,marble-full-modeset-rates`，限定 marble 和 0b。它属于本地试验，尚未上游化。通过终端 DRM bridge 在提交时使用本次 CRTC 的 adjusted_mode，保持通用 DRM 接口不变。现用板树没有以 panel 属性引用该节点的跟随设备。使用该架构前仍需验证板上驱动对 panel 注册的隐含依赖。接口顺序见 [Linux DRM bridge 指南](https://docs.kernel.org/gpu/drm-kms-helpers.html)。
6. 完整编译、镜像与模块核对后，需分别验证关闭开关的默认 120、开启时优先 120、重设至 60、返回 120、亮灭屏和恢复。核对每次模式、HWC2 帧周期、物理 TE、实际画面、亮度、同一桌面与 AHB、超时和欠载。任一步不满足则保持原启动入口。没有提供在线切换、自动引导或刷写入口。
