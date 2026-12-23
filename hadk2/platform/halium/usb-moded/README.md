# Marble 主线 USB MTP 适配

在带 RPM 构建工具的 Linux 构建机执行以下命令，输出适配包和 SHA‑256 清单。

```sh
bash build-mtp-rpm.sh NEW_OUTPUT_DIRECTORY
```

该包依赖现有 Halium 设备配置及官方 `usb-moded`、Buteo。Marble 主线启动环境在 `/config` 提供 ConfigFS，对应 UDC 为 `a600000.usb`。准备程序确认控制器可用后建立供官方守护进程使用的 gadget。若诊断 ECM 仍占用同一个 UDC，准备程序会拒绝启动并保留诊断连接。

正常模式选择沿用 Sailfish 的活动用户、设备锁和系统策略。停止服务时，释放程序以当前启动记录的 gadget 身份为依据解绑 UDC。若官方服务留下 MTP FunctionFS，则按端点属组找到原会话，停止 Buteo 并卸载端点。

0.1-2 在 7.2.8、Sailfish 5.3.0.26、Halium API 32 的 QEMU 独立根上验证了安装、用户模式切换、策略拒绝、文件往返及停机清理。该虚拟配置使用模拟 USB 电源事件和 UDC。[验证结果](../../mainline/HALIUM-VALIDATION.md#正常-mtp-模式适配)

## 开发会话的临时切换

0.1-3 提供手动启动的 MTP 测试窗口。在同一次已核对的 R32 开发启动中，从已正常枚举的 ECM 调试连接提交以下请求。

```sh
systemctl start --no-block marble-usb-mtp-window.service
```

设备端先解绑诊断 gadget，留出 4 秒后启动原版 `usb-moded`。从正常的 Sailfish USB 模式选择界面选用 MTP，授权仍由活动用户、设备锁和系统策略决定。`usb-moded` 启动成功后保留 90 秒测试时间。到期、手动停止或启动失败时，systemd 的退出处理释放控制器并恢复原 ECM 绑定和地址。主机可在原连接恢复后核对同一 boot ID 及单元的 journal。

在 R32 虚拟来宾中，设备锁在 `/dev/sailfish/home` 不可用时拒绝 MTP。将专用测试卷实际挂载到 `/home` 并向设备锁提供相应块设备后，原版策略允许普通用户选择 MTP。真机验收需核对可写根的 `/home` 布局和设备锁状态。[R32 回归结果](../../mainline/HALIUM-VALIDATION.md#r32-调试连接与-mtp-交接)

0.1-7 在 Sailfish 5.3.0.26 的 `/lib/udev/rules.d/` 安装 UCSI 识别规则。一个真实 USB 主机配置了 Marble UDC 后，规则才向原版 `usb-moded` 报告 USB 数据连接，并在同一次 Type‑C 附着期间保留这项判断。R37 真机使用 RPM 安装的规则和原版用户策略，已从 Mac 完成线缆上的文件上传、下载、校验及删除，并在窗口结束后读回同一次启动的 ECM。[R37 真机结果](../../mainline/HALIUM-VALIDATION.md#r37-设备端-mtp-包和跨版本存储)
