# Redmi Note 12 Turbo 的 Sailfish OS Halium 适配

目标为国行 `23049RAD8C`（`marble`、SM7475）和 Sailfish OS 5.3.0.26 AArch64。本目录按 [Sailfish Halium 指南](https://github.com/sailfishos-open/droid-config-halium/blob/89c2d46e8cd13fb06aac827de5621916baec36c0/README.md) 组装独立的 API 32 候选系统。设备配置打包成 `droid-config-halium-marble`，依赖 Halium 公共配置，复用其服务接口。第一阶段验证 Android init、属性服务和 Binder。图形验收使用 Android HWC2、libhybris 和 Qt hwcomposer。

现有 Sailfish v9 的用户空间补丁、RPM 组装、USB ECM 以及输入和外设验收仍有参考价值。它的实体机图形栈使用 Lipstick、Qt EGLFS 和直接 DRM/KMS。这次在原厂 Sailfish 5.3.0.22 根目录的副本上组装 Halium 软件包，避免把已有直驱配置一起带入候选系统。历史记录可从 [旧移植计划](../PORTING-PLAN.md)、[评估红米 Note 12 Turbo 移植](codex://threads/01a239fe-c2ea-70f2-b24b-f62774bf0320) 和 [评估红米 Note 12 Turbo 移植 Sailfish OS](codex://threads/01a20db6-278f-7302-8e5d-590b4f90c70b) 复查。

## 构建输入

| 输入 | 已核实版本 |
| --- | --- |
| Sailfish ARM64 根目录 | 从 5.3.0.22 候选副本按官方 5.3.0.26 元数据升级 65 个 RPM，保留完整 RPM 数据库。5.3.0.22 Lima 基础输入为 `/var/lib/marble-hadk/sfos-5322/rootfs/marble-5322` |
| Android 系统 | [Droidian Marble API32 nightly](https://github.com/droidian-marble/droidian-xiaomi-marble/releases/tag/nightly) 的 `droidian-UNOFFICIAL-phosh-phone-xiaomi_marble-api32-arm64-next_20261115.zip`，内含 Android 12.1 GSI，系统 SDK 为 32 |
| Halium 中间件 | [Sailfish Halium 12 OBS](https://repo.sailfishos.org/obs/nemo:/devel:/hw:/halium:/12/sailfish_latest_aarch64/) 的 libhybris 和 HWC 插件，以及 Sailfish 5.3.0.22 的 LXC 6.0.6。精确 URL 和 SHA-256 在 [runtime-rpms.lock](runtime-rpms.lock) |
| 供体内核 | `5.10.236-xiaomi-marble`。夜版提供 `Image`、Android v4 启动镜像和 Kconfig。vendor 内核模块需要从设备 BSP 单独取得并核对 |
| vendor 候选 | 已从历史国行 MIUI `V14.0.27.0.TMRCNXM` 解出原始 vendor、vendor_dlkm、vendor_boot、DTBO 和 boot，并校验整包与分区 SHA-256。原始 vendor 已通过与 API 32 GSI 的 QEMU 属性服务验收 |

在 ARM64 Linux 构建机运行以下命令。第二条命令用 `debugfs` 读取 nightly 内的 ext4 镜像，并核对每个输出的 SHA-256。第三条在一个新目录安装设备 RPM 及锁定的依赖。输出包括 `root/`、设备及依赖 RPM、最终软件包清单和求解日志。

```sh
bash fetch-runtime-rpms.sh "$WORK/rpms"
python3 extract-droidian-donor.py "$NIGHTLY_ZIP" "$WORK/donor"
sudo bash build-candidate-rootfs.sh "$CLEAN_SAILFISH_ROOT" "$WORK/rpms" "$WORK/candidate"
python3 validate-kernel-config.py "$WORK/donor/config-5.10.236-xiaomi-marble"
```

由官方版本化仓库升到 5.3.0.26 时，先导出 5.3.0.22 候选的软件包清单，再生成并应用 SHA-256 固定的增量。R5 Halium RPM 保留，回退用的 5.3.0.22 候选仍独立存放。[Jolla ARM64 仓库](https://releases.jolla.com/releases/5.3.0.26/jolla/aarch64/repodata/repomd.xml)

```sh
sudo chroot "$WORK/candidate/root" /usr/bin/rpm -qa \
    --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\n' > "$WORK/installed.tsv"
python3 plan-sailfish-base-upgrade.py "$WORK/installed.tsv" 5.3.0.22 5.3.0.26 "$WORK/updates"
sudo bash upgrade-sailfish-base-rootfs.sh "$WORK/candidate/root" "$WORK/updates" 5.3.0.26 "$WORK/candidate-5326"
```

原始 ARM64 `Image` 和同一构建的 `System.map` 可通过 [export-kernel-crcs.py](export-kernel-crcs.py) 导出 `Module.symvers` 格式的 CRC。随后用 [内核模块 CRC 检查器](../check-kernel-module-crcs.py) 验证已有模块。验证完整模块闭包时，还要包含模块之间引用的导出符号。

## 当前验收

- Sailfish 根目录已完成离线 RPM 事务。LXC 6.0.6、libhybris 提供的 EGL/GLES 和 Qt hwcomposer 均通过包身份及文件归属检查。
- QEMU 使用供体内核、Sailfish LXC 6.0.6、真实 Android 12.1 GSI 和原始 MIUI vendor 启动 Android init。容器内执行 `getprop ro.build.version.sdk` 返回 32。独立的合成 Binder 测试在 LXC 内对三个 Binder 设备执行 ioctl。清理验证包括恢复内核参数、卸载暂存目录、复核镜像哈希和来宾重启。
- 完整的 Sailfish 5.3.0.22 根目录也在 QEMU 中以 systemd 运行 PID 1，通过设备 RPM 提供的真实 unit 启停同一对 Android 镜像。R5 验证了停止退出状态、sysctl 回退、镜像哈希和暂存目录清理。
- 手机现有的原样 v9 `Image` 在 QEMU 中使用 `systemd.unified_cgroup_hierarchy=1` 也通过完整 R5 验收。该路径保留现有内核与模块，预检用 `validate-kernel-config.py --cgroup-v2` 检查 cgroup BPF 支持。
- 同一个原样 v9 内核与 5.3.0.26 的 476 项软件包根目录在 QEMU 中通过同一套启动及回退验收。确认了实际 systemd PID 1、真实 vendor 下的 Android API 32 和镜像哈希。
- 2026-12-10，国行 Redmi Note 12 Turbo 通过 Fastboot 的单次 RAM 启动运行了 5.3.0.26。USB 见证使用全新的启动 ID，读回 Android API 32，并验证两项服务退出、内核参数恢复、暂存清理及两个输入 SHA-256。完成后经 USB SSH 确认回到 B 槽原版 v9（5.3.0.22），Lipstick 已运行，vendor_boot 和 DTBO 的哈希与试启前相同。[临时启动说明](phone/README.md)
- USB SSH 确认实机运行 `droid-config-marble-1.0-9.marble1`、内核 `5.10.245-gki-g992742f9cdcc` 和 B 槽。当前 vendor SDK 为 35。A、B 槽的 vendor_boot 和 DTBO 哈希一致。
- 使用 LLVM 19.1.1 重编的 v9 同源内核通过 25 项 Halium Kconfig 检查。旧 v9 的 235 个模块对原内核的 13,555 项导入 CRC 全部匹配，对该重编内核有 3,309 项不匹配，该候选未进入实机启动。
- 供体 `5.10.236` 与当前 LineageOS vendor 模块以及历史国行 MIUI 模块均未通过 CRC 验证。仅旧 MIUI vendor_dlkm 就有 7,288 项导入符号 CRC 不一致，早期 USB 依赖也涉及不一致的 `module_layout`。公开供体源码在这类不一致时继续加载；实机候选要求保留模块校验。[供体模块加载源码](https://github.com/droidian-marble/linux-droidian-marble-gki/blob/9f3d3b2f24eaf03b5754141e1530635bb9a07d1d/kernel/module.c#L1246-L1269)
- 原厂 MIUI 5.10.149 与同包模块形成对照组。两个模块集合共有 32,401 项指向 vmlinux 的导入 CRC 匹配，但该内核缺少 PID 和 IPC 命名空间、两个 cgroup 控制器、devtmpfs、FHANDLE 和 SYSVIPC。原厂内核的版本字符串指向 AOSP GKI 提交 `da3d81545d1d789164aeb5918991f7a4c4844744` 和 Android Clang `r416183b`。[对应的 AOSP GKI 提交](https://github.com/aosp-mirror/kernel_common/commit/da3d81545d1d789164aeb5918991f7a4c4844744)
- 原厂 GKI 候选已将 early-boot 与 Halium 片段合并，并通过 25 项最终 Kconfig 检查。按该提交的构建规则合并的 KMI 白名单与原厂镜像的 6,933 项导出符号名称完全一致。CRC 和模块闭包要针对重新编译的产物复验。

用已校验的原始 vendor 镜像复跑完整的 QEMU 验收。RAM 镜像在 ARM64 Linux 构建机组装，QEMU 在 ARM64 主机运行。

```sh
sudo bash qemu/build-systemd-smoke-initramfs.sh "$WORK/smoke.cpio.gz" \
    "$WORK/candidate-5326/root" "$WORK/donor/android-rootfs.img" "$VENDOR_IMG" 5.3.0.26
python3 ../verify-ramdisk-qemu.py --kernel "$V9_IMAGE" \
    --ramdisk "$WORK/smoke.cpio.gz" --log "$WORK/smoke.log" \
    --memory 6144 --timeout 240 --wait-reboot \
    --cmdline 'console=ttyAMA0 earlycon=pl011,0x09000000 panic=1 rdinit=/marble-halium-qemu-init rootfstype=ramfs systemd.unified_cgroup_hierarchy=1 systemd.log_target=console systemd.show_status=1' \
    --expect 'marble_halium_sailfish_identity=ready|os=Sailfish-5.3.0.26|pid1=systemd' \
    --expect 'marble_halium_sailfish_android_api=32' \
    --expect 'marble_halium_sailfish_systemd=ready|vendor=real|rollback=verified'
```

## 实机验收边界

- 第一次启动使用暂存的 `android-rootfs.img` 和配套的 `vendor.img`，两份原始镜像按哈希确认后只读挂载。容器的数据、属性和 Binder 导出放在内存中。服务要求 `/run/marble-halium-enable` 和 `/run/marble-halium-dedicated-kernel`，后者由专用测试启动环境写入。
- 当前可复验的物理试启使用与已安装 v9 相同的内核和 USB 模块闭包。更换引导器实际使用的 `vendor_boot`、DTBO 或内核时，重新校验模块符号和 USB 启动依赖。
- 供体原版 ramdisk 会执行 Droidian 的 userdata 初始化。现有启动验证器可复用其 USB ECM、启动 ID 和回退验收，但物理候选需要一个单独构建的只读 RAM 启动环境。设备身份、回退条件与模块 KMI 均通过后，才使用临时启动镜像。
- Android init、属性服务与 Binder 通过后，再用真实 vendor 验证 HWC2 composer/allocator、Adreno EGL、Lipstick 可见画面和 Goodix 触控。网络、休眠唤醒、声音、相机和基带沿原移植的实机用例逐项复验。

独立的 [Marble 主线方案](../mainline/README.md) 使用设备社区的内核与设备树。它走 DRM/KMS、Mesa 和原生 Linux 外设接口。上游 [Sailfish 主线 HADK](https://github.com/sailfishos-open/kernel-adaptation-simplified/blob/5a4df2edc42a7305f02f52f87773caf4a34fb1dd/HADK-mainline.md) 记录了这条适配方式。
