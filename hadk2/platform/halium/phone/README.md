# Marble Halium 的临时启动镜像

打包器使用已通过 Halium QEMU 验证的原版 v9 内核 `da49d71e…`，并从 `ff0904702a499113` 的历史实机镜像取出静态 ARM64 BusyBox、USB 模块和加载顺序。历史镜像的 117 个 USB 模块与现有 v9 发布包逐文件相同。输出沿用实机验证过的 Android boot v4 和 legacy LZ4 格式，并记录活动槽应匹配的 `vendor_boot` SHA-256。

```bash
platforms/xiaomi/marble-sailfish/halium/phone/build-bootstrap.sh \
  work/marble/matched-kernel-pidns/Image \
  work/marble/resident-5322-native-ff0904702a499113/ramdisk.lz4 \
  work/marble/sfos-5.3.0.22-inputs/sailfish-early-userspace.cpio.gz \
  work/marble/console-independent-bddf3c00b57115f2/tools/mkbootimg.py \
  work/marble-halium/phone-candidate "$(openssl rand -hex 8)" \
  work/marble-halium/release-5.3.0.26/qemu-initramfs.gz
```

省略最后一个参数可构建只验证 USB ECM、Sailfish 初始 systemd 和 cgroup v2 的镜像。它在 90 秒后复位。指定归档时看门狗延长至 420 秒。主机使用原有 `serve-netboot-root.py` 供应 `SOURCE` 中的同一次运行 ID 对应的归档。手机经 USB ECM 接收后先核对字节数和 SHA-256，再以独立 tmpfs 为根解包。

解包后保留 `/proc`、`/sys`、`/dev`、`/config` 和 `/marble-net`，再用 `switch_root` 将 Sailfish tmpfs 提升为挂载命名空间的根。`lxc-attach` 进入 Android 命名空间后从该命名空间根解析执行路径。

手机的 `192.168.231.1:8080/status` 提供本轮 ID、boot ID 以及下载、解包和切根状态。`/stage.log` 保留各次状态变化，`/unpack.log` 记录 CPIO 输出，`/runtime.log` 定时记录 Sailfish systemd 中的挂载、udev、Android 容器和验收单元。切根后在 `/halium.log` 中验证 Sailfish `5.3.0.26`、Android `ro.build.version.sdk=32` 和 Halium 清理结果。初始 `5.3.0.22` 只用于已验证的早期 USB 传输环境，实际 Halium 版本由归档中的 Sailfish 用户空间报告。QEMU `virt` 的无 USB 分支单独验收镜像、初始 PID 1 和回退计时。

从原 v9 的 SSH 记录现有 boot ID 和 B 槽 BSP 后，将同一台已解锁 Redmi 切到 bootloader Fastboot。验收器核对目标、槽位、电量和哈希，运行一次 `fastboot boot`，并捕获见证。测试退出后，通过原 USB SSH 再确认手机已恢复原 v9。

```bash
python3 platforms/xiaomi/marble-sailfish/halium/phone/run-ram-probe.py \
  --serial "$SERIAL" --run-id "$RUN_ID" --boot-id "$INSTALLED_BOOT_ID" --release 5.3.0.26 \
  --boot-image "$BOOT_IMAGE" --boot-sha256 "$BOOT_SHA256" \
  --archive "$ARCHIVE" --archive-sha256 "$ARCHIVE_SHA256" --output "$NEW_LOG_DIRECTORY"
```

实机见证直接将结果写到 USB 状态目录，服务的标准流使用 `null`，适用于尚未启用实体终端的阶段。
