# Marble 的 KGSL 总线错误排查

[真实 Wayland 连接和原版计算器](../../../../../../work/marble-mainline/graphics-client-20261219/RESULT.md)验证了当前 Lipstick 的协议及应用侧离屏渲染。原版计算器在私有服务中完成 6 次焦点往返，未操作真实桌面。原系统的 282 条历史 AHB 错误仍在。

[实机结果](../../../../../../work/marble-mainline/graphics-handoff-20261219/RESULT.md) · [两次独立回退记录](../../../../../../work/marble-mainline/graphics-handoff-20261219/verified.json) · [整机验收](../../../../../../work/marble-mainline/integration-20261219/MATRIX.md)

此目录提供一个**非默认的应用侧 Mesa 候选**和针对 Adreno 0x07030002 的复现程序。Sailfish 仍通过 libhybris 和 Android HWC2 合成。Mesa 端修正不影响原厂驱动生成的指令。不得把这个 RPM 全局加入链接器配置、替换系统 libEGL 或对当前桌面切换渲染器。

## 离线复查

在仓库根目录运行以下命令，仅校验记录。已保存的完整测试结果只适用于本次构建和启动编号。

~~~sh
G=platforms/xiaomi/marble-sailfish/mainline/release-readiness/graphics
O=work/marble-mainline/graphics-handoff-20261219
python3 -B "$G/measure.py" "$O" | cmp - "$O/measure.json"
python3 -B "$G/verify.py" "$O" | cmp - "$O/verified.json"
python3 -B "$G/generate-runtime.py" | cmp - "$O/runtime3.sh"
~~~

[measure.py](measure.py)按实例和阶段处理 KGSL 内核事件。每个上下文都要配对创建和销毁，提交的每个 ctx/ts 都要有成功的 ioctl 和对应的退役记录。计数器保留实时电源切换和中断。AHB 状态计数来自 tracefs，不以受限速影响的日志数量代替。没有驱动活动、上下文来自其他进程、跟踪丢失、设备未回到空闲或测试中途亮屏都不能得出通过结论。

[verify.py](verify.py)另外核对回退前后的安装清单摘要、动态库与程序摘要、测试归档、每帧尺寸和颜色、Qt 信号、接收端回调和 11 个负例。绝对时间基准不同的 journal 与 tracefs 只用作顺序对照，不能直接按微秒时间相减。

## 设备端测试范围

- [设备核查](read-facts.sh)和[事件核查](format.sh)读取现有状态。测试程序用 [observe.sh](observe.sh) 在单独的 tracefs 实例采集 KGSL 自带事件。没有改全局 tracer、驱动设置、IRQ 掩码或寄存器保护范围。保留的事件不含任务名、缓冲内容、指针或其他应用画面。
- [GLES 测试](frames.c)比较空上下文、连续绘制、空闲后恢复和强制提交后读回。原版与单点改动是负面对照，会增加诊断日志。普通复验只需运行修正版 RPM。
- [Wayland 接收端](wayland-test.c)通过未命名 socketpair 接收自制客户端的 wl_shm 图案，按实际行跨度读取有效像素。Qt 模式使用[独立输出与 wl_shell](qt-server.inc)，让[Qt Quick 客户端](qt-window.cpp)以真实 Qt 5.6.3 Wayland QPA 渲染 8 次颜色变化。没有监听公网或本机命名套接字，不向设备桌面提交窗口。MESA_VK_WSI_DEBUG=sw 选择共享内存传递画面，渲染器与 KGSL 硬件提交另外逐项断言。
- [私有包事务](runtime-case.sh)仅对正式根执行 --test，临时根导入当前系统的包头，不复制用户数据。事务前后严格比较包头，只有临时子进程可见只读渲染器映射。测试程序不在交付 RPM 内。新制品 SHA-256 改变时须重新检查 ELF、文件清单和归档，不可绕过输入检查。最终脚本由 [generate-runtime.py](generate-runtime.py) 输出，使用本机绑定 USB SSH 的上传包装器。脚本不接受任意命令或生产根安装选项。

## 构建输入与顺序

使用 Linux ARM64 构建机、Sailfish 的 Qt 和 Wayland 编译根。厂商二进制保持原样。 ICD 及 EGL/GLES/GBM/Gallium 使用 [Mesa 26.1.0 源码](https://archive.mesa3d.org/mesa-26.1.0.tar.xz)，另用 V9 已验证的 Vulkan loader。新目录须位于构建机专用的 /var/tmp/marble-kabi.*/frames/turnip 之下，不能在现有已完成的同名输出目录重跑。

1. 使用 [mesa.sha256](mesa.sha256) 固定历史对照库。根目录中的 [Mesa Wayland 修正](../../../mesa-wayland-kopper-no-render-node.patch)只用于支持无 DRM 渲染节点的 Kopper。两个新补丁先后约束 [RB_CCU_CNTL](turnip-ccu-br.patch) 和 [RB_UNKNOWN_8E79、RB_CCU_DBG_ECO_CNTL](turnip-raw-br.patch) 的发送线程。仅命中实机芯片 ID，保留初始化值、同步指令、缓存设置和其他芯片原行为。
2. [build-icd.sh](build-icd.sh) 使用固定的 mesa.tar.xz 和 meson.whl 构建参考驱动。[variant.sh](variant.sh) 和 [raw-variant.sh](raw-variant.sh)生成两步控制组并比对导出项。原始输入归档分别对应 work/marble/native-basics-20261203 下的 mesa-26.1.0-verified.tar.xz、meson-1.7.2-py3-none-any.whl。
3. [full-stack.sh](full-stack.sh) 另在空目录从同一来源编译完整渲染栈，使用 [patches.sha256](patches.sha256) 并关闭自动下载。Vulkan loader 的既有固定副本须放在 ../mesa/libvulkan.so.1。使用 [package.sh](package.sh) 打包隔离路径，自动提取外部 ELF 依赖且不向系统声明私有图形库为共享提供项。
4. [build.sh](build.sh)、[build-wayland.sh](build-wayland.sh) 和 [build-qt.sh](build-qt.sh) 编译测试程序。用 [bundle-runtime.py](bundle-runtime.py) 创建新测试归档。对照证据中的早期构建、失败输出及历史脚本保留在设备记录目录中。

构建机制可重复验证工程制品，尚未证明跨工具链可复现或具备对外发行授权。Vulkan loader 来源、第三方许可证、签名、Sailjail 可见路径、实际前后台、内存拷贝代价、长时用电、渲染正确性和生产合成器实测均须在公开发行前另行核对。

## 第 2 版与回退

第 1 版在同一批目标文件上重打包相同，清洁编译发现[三份头文件生成顺序不同](../../../../../../work/marble-mainline/graphics-handoff-20261219/ordering.json)。第 2 版为生成工具设置 PYTHONHASHSEED=0，仅限构建过程。新增带透明度的 Qt Quick 客户端，测试 0、25%、50%、100% 透明通道值、预乘颜色与屏幕尺寸连续切帧。[验证程序](test-repro.py)独立核对渲染结果和回退。[离线升降级](compare-payloads.sh)验证了与 hadk2 完整软件包集的共存。

下列命令只对本机已有归档执行离线校验。需要从头构建时，[clean-build.sh](clean-build.sh)封装了本项目 AArch64 构建机、现有 Vulkan loader、两次源码构建、测试程序、打包与摘要验证流程。它仅使用新输出目录，不触及手机。

~~~sh
python3 -B "$G/test-repro.py" "$O" | cmp - "$O/reproducible.json"
python3 -B "$G/generate-runtime.py" --alpha | cmp - "$O/release2-b/suite.sh"
~~~

[真机回归入口](run-private.sh)使用 PHONE_BINDING_DIR 指向本次启动已经认证的 USB 连接目录。参数为固定摘要的 runtime2.tar 和新的结果路径。只接受预先核对的两版测试包，屏幕已亮则退出。必须先核对设备身份和启动编号。测试中会实际运行 GPU，使用独立临时追踪实例和私有图形客户端。完成后核对卸载结果、生产根、音频候选和 GPU 状态。它没有部署正式系统、改动服务或重启功能。
