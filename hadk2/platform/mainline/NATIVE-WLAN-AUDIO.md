# Marble 主线 WLAN 与音频检查

在实体 Marble 的 Sailfish 5.3.0.26、Linux 7.2.8 RAM 会话中运行以下命令。探针记录同一轮启动的 ID、PCIe WLAN、ADSP、ALSA 声卡和相关模块状态。保存标准输出即可与上一轮比较。

```sh
sh phone-native-wlan-audio.sh --check
```

`marble_native_wlan=interface-ready` 要求 `17cb:1103` 绑定 `ath11k_pci`，且设备下已有网络接口。`missing-endpoint` 表示应先检查 PCIe0 和 `phy_qcom_qmp_pcie`。此前实机日志在 `1c00000.pcie` 报告时钟获取失败。`marble_native_audio=alsa-ready` 要求加载指定 `adsp2.mdt` 的 ADSP 正在运行，且 ALSA 已注册 `SM8475-Xiaomi-Marble`。无线扫描、连接及实际音频播放和采集各自需要验收。[PCIe 实机日志](../../../../work/marble-halium/parity-v9/phone-mainline-halium-marked-r2/kernel.log)

要在 RAM 开发会话中验证并暂存材料，以 root 运行以下命令。`BUNDLE_DIRECTORY` 中包含固件及 UCM 两个归档。探针从私有副本核对固定 SHA-256，并将文件解包在输出报告所列的 `/run/marble-native-wlan-audio.*` 目录。该目录随 RAM 会话结束而释放。驱动路径和已加载模块沿用原会话。 [归档校验](../../../../work/marble-mainline/native-wlan-audio/SHA256SUMS) · [来源记录](../../../../work/marble-mainline/native-wlan-audio/SOURCE)

```sh
sh phone-native-wlan-audio.sh --stage "$BUNDLE_DIRECTORY"
```

## 可选的 RAM 驱动验收

确认当前 Marble RAM 开发会话的 USB ECM 已连接后，可单独选择 WLAN 或音频。执行器复用上述验收和归档校验，只将所选固件发布到当前 tmpfs 根。已有同名文件须逐字节一致。每次模块加载和就绪轮询都检查当前 ECM 是否仍配置在 `a600000.usb`，并使用生产启动脚本的 `192.168.231.1/30` 地址。

```sh
sh phone-native-wlan-audio-run.sh --wlan "$BUNDLE_DIRECTORY"
sh phone-native-wlan-audio-run.sh --audio "$BUNDLE_DIRECTORY"
```

WLAN 路径先加载 PCIe PHY、WCN 电源时序和 PCI 电源管理模块，等待 PCI 端点 `17cb:1103`。加载 QRTR 和 QRTR MHI 后，`ath11k_pci` 才能与固件通信并注册 WLAN 接口。音频路径首先加载 QRTR、QRTR SMD、PD mapper 和 PAS，等待板载 ADSP 进入 `running`。随后加载 SoundWire、LPASS、WCD938x、功放和 `q6apm-dai` 前端，核对 ALSA 声卡和 PCM。

就绪表示 WLAN 已注册接口或音频已注册 ALSA 声卡。R5 RAM 根自带的 BusyBox 和 Jolla kmod 29 无法按常规方式解析这份构建的 `.ko.zst`。实机试验使用同一内核归档中逐项核验后解压的 ARM64 模块，在 RAM 私有树运行 `depmod`，再由 Jolla kmod 的 `modprobe -d` 读取。ADSP 曾因缺少 QRTR 无法绑定，加载 QRTR 后只针对 `3000000.remoteproc` 重试。 [模块校验日志](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-wlan-audio/module-closure.log) · [ADSP 启动日志](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-wlan-audio/audio-qrtr-activation.log)

## 2026-12-10 真机结果

- Wi-Fi 在同一启动 ID `032350a7-48c6-45fa-a40a-ea2042a2f600` 上通过原生 nl80211 被动扫描。WCN6855 hw2.1 固件提供的 MAC 为全零，因此为 RAM 会话临时设了本地管理地址。扫描找到 17 个 BSS，2.4 GHz 有 15 个，5 GHz 有 2 个。关联、DHCP、DNS 和联网仍待已知测试 AP 验收。 [扫描日志](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-wlan-audio/wlan-regdb-mac-and-scan.log)
- 音频在同一启动 ID 上注册 `SM8475-Xiaomi-Marble`，列出两个播放和一个采集 PCM。按随包 HiFi 路由设置扬声器和底部麦克风，播放 421 Hz、733 Hz 两段测试音。麦克风采集顺序一致，幅度分别达静音对照与邻频上限的 9.01 倍、12.76 倍。播放与采集退出码均为 0，混音器设置已恢复。只保留频谱摘要。PulseAudio、听筒和有线音频仍待验收。 [PCM 枚举](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-wlan-audio/audio-frontend-and-pcm.log) · [双频验收](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-wlan-audio/audio-loop-tone-summary.log) · [混音器回读](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T192118/native-wlan-audio/audio-loop-tone-runtime.log)

## 普通座席音频权限

RAM 10 的实体试验中，隔离的原厂 PulseAudio 17.0 会话完成了真实扬声器到麦克风的双频回环。普通座席的同版服务只枚举出空输出。声卡节点的所有权和模式与原 v9 一致，均为 `root:audio 0660`。v9 原厂配置和既有实机日志包含 `defaultuser` 的 `audio` 组成员资格，RAM 10 的原厂座席进程只有 `users` 和 `mtp`。实体试验里 `uaccess` 已打标签，针对性调用成功后普通用户仍无法读写声卡。上游 systemd 238 在无法查询活动座席用户时也可能返回成功，因此退出码不足以证明设备 ACL 生效。 [隔离回环](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/native-wlan-audio-10/pulse-loop-tone-summary.log) · [普通座席日志](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T205305-10/native-wlan-audio-10/pulse-stock-seat-activation.log) · [原 v9 组配置](../../../../work/marble-halium/peripherals-input/droid-config-marble/usr/share/marble-config/defaultuser-groups.conf#L3) · [上游 uaccess 实现](https://github.com/systemd/systemd/blob/v238/src/udev/udev-builtin-uaccess.c#L30-L76)

开发启动只对已确认的 Sailfish 5.3.0.26、7.2.8、tmpfs RAM 根执行 `/marble-debug/audio-group`。它使用随系统提供的 `usermod -a -G audio defaultuser`，要求账户 UID 为 100000 并且用户会话尚未创建。原始归档尚未创建该账户时，启动日志记录 `deferred`，可由实体座席准备器在正常创建账户后、启动 logind 前执行同一辅助程序。该程序保留已有组成员资格和设备节点模式，不新增其他组。QEMU 验证了普通进程继承 `audio`，重复执行没有再次修改。真实桌面 PulseAudio 的 HiFi 配置与实际输出仍需验收。 [辅助程序](phone-halium-audio-group.sh) · [座席准备器](../../../../work/marble-mainline/phone-graphics-support/prepare-real-sailfish-seat-audio-next.sh#L14) · [QEMU 组回读](../../../../work/marble-mainline/phone-halium-5326-dev/rootmode-qemu-clean/ordinary-audio-membership.log) · [离线防护测试](../../../../work/marble-mainline/phone-halium-5326-dev/ram10-wlan-audio-preflight/audio-group-authorization-fixtures.log)

RAM 10 的标准 `/usr/share/alsa/ucm2` 路径缺少配置。先在 `/run` 展开 UCM 包，再以开发 RAM 会话的 root 执行下一条命令。发布器核对四个固定文件的 SHA-256，仅补齐当前 tmpfs 根中缺少的文件。内容相同的已有文件会保留其 inode、权限和时间。有冲突或符号链接时，发布器会在写入前停止。通用查找器来自已核验的 `alsa-ucm-conf 1.2.10-1ubuntu5.16`，声卡配置沿用 RAM 10 实机验证过的 Marble HiFi 数据。 [UCM 解包材料](../../../../work/marble-mainline/native-wlan-audio/stock-ucm-default-fixture/marble-stock-ucm.tar) · [来源校验](../../../../work/marble-mainline/phone-halium-5326-dev/ram10-wlan-audio-preflight/alsa-ucm-base-source.log)

```sh
sh phone-native-wlan-audio.sh --publish-ucm "$STOCK_UCM_BUNDLE_DIRECTORY"
```

隔离的 R5 用户态未设置 `ALSA_CONFIG_UCM2`。UID 100000 的 `alsaucm` 从标准路径打开了根查找器、Marble 声卡条目和 HiFi 文件，并列出 `HiFi quality Music`。该夹具只回放真机记录的声卡识别字段，PCM 和混音器未参与。真机普通座席的 PulseAudio 路由仍待验收。 [默认路径与保存策略夹具](../../../../work/marble-mainline/native-wlan-audio/stock-ucm-default-fixture/default-lookup-fixture.log)

## RAM 13 真机普通座席

同一真机 boot ID `b35eb783-3dfa-4206-a964-09299f3050b9` 上，普通 `seat0` 用户的原厂 PulseAudio 17.0 进程继承了 `audio` 组，在标准 UCM 路径选择了原生 `alsa_card.platform-sound` 的 HiFi Profile，默认使用内置扬声器和麦克风。系统未设置 `ALSA_CONFIG_UCM2`。测试创建的音频单元和混音器设置随后恢复。 [标准路径声卡识别](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/ucm-stock-default.log) · [正常服务与 HiFi](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/pulse-stock-seat-inventory.log)

对 stock 服务发出 1103 Hz 和 1571 Hz 测试音后，软件 sink monitor 按顺序检出两个频率。两点采样之间实际 PCM0 的 `hw_ptr` 从 83999 推进至 112799，对应 48 kHz 下的 600 ms。实体麦克风的同一组对照捕获了规定帧数，未检出两段测试音的声学回传。暖机状态下的 ALSA 播放链和实际扬声器至麦克风回环分别记录。 [软件 monitor 频谱](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/monitor-diagnostic/pulse-stock-tone-summary.log) · [PCM 运行状态](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/monitor-diagnostic/pulse-stock-tone-runtime.log) · [实体麦克风对照](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/pulse-stock-tone-summary.log)

在同一普通用户守护进程中重新加载真实声卡后，实际 `module-alsa-card` 使用 `tsched=no`，实体麦克风按顺序检出两段测试音，信号分别超过静音和邻频对照 12.71 倍。之后用正常服务启动方式做同一 boot ID 的独立 A/B。先核对原厂 `/etc/pulse/default.pa` 的 SHA-256 为 `96a84be0bfa703879f35e5dc82e9c8beba9fae9e698fc17f6e012dc47d9b0f9c`，再仅在 RAM 中给唯一的 `load-module module-udev-detect` 行添加 `tsched=no`。两次启动都核实实际声卡模块参数，分别为 `yes` 和 `no`，普通实体麦克风回环均未检出两段测试音。原文件原子恢复后，inode、权限、mtime、链接计数和哈希复核通过。 [重载后的声学结果](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/stock-tsched-off-verified/pulse-stock-tone-summary.log) · [正常启动 A/B](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/stock-startup-config-ab/runtime.log) · [A/B 频谱结论](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/stock-startup-config-ab/summary.log)

后续应把声卡启动顺序与定时调度拆成独立因素。构建适配以 `xiaomi,marble` 设备身份和 `SM8475-Xiaomi-Marble` 实际 ALSA 卡共同限定，发行配置保留原厂通用 `default.pa` 的检测行。PulseAudio 17.0 的检测模块把同一个 `tsched` 参数传给所枚举的声卡；已验证的板级例外应由构建管理，并限制到对应的 `module-alsa-card`。如需给已识别的板载卡单独装载模块，可只对该卡使用 `PULSE_IGNORE` 排除重复自动检测，其他声卡仍由原厂模块处理。实体回环在正常冷启动可重复通过前，调度实验保留为诊断对照。 [PulseAudio 17.0 声卡枚举实现](https://github.com/pulseaudio/pulseaudio/blob/v17.0/src/modules/module-udev-detect.c#L373-L437)

### 独立复测声卡枚举顺序

用同一个 RAM 镜像和模块包启动两次，分别执行 `stock-startup` 和 `detector-reload`。每次启动都要重新验证 USB ECM 和 boot ID，只准备原生声卡、标准路径 UCM、普通 `seat0` 和用户总线，先完成音频测量再启动媒体客户端。若 PAM 已创建座席但其 VT 仍未前台显示，先用 `loginctl activate` 激活核对过的 `defaultuser` 座席，再用 `loginctl show-seat seat0 -p ActiveSession` 检查。脚本验证 PulseAudio 服务和 socket 都未启动，且该用户服务还没有进程启动时间。每个 boot ID 只运行一组。

两组都由原厂 socket 启动 PulseAudio 17.0，均核实声卡实际模块参数为 `tsched=yes`。重载组仅在同一进程中移除并重新装载无额外参数的 `module-udev-detect`，要求系统中唯一的 ALSA 卡是板载 Marble 卡。两组在同一稳定时间点复核原始声卡模块参数、HiFi 输出和实体麦克风端口，再播放静音和双频样本。结束时脚本停止它启动的 PulseAudio 单元，逐项回读混音器恢复值，并核对原厂配置的 SHA-256。 [手机端探针](phone-native-pulse-reprobe.sh)

在已验证的 RAM 会话中，从 R13 音频预检归档解包 `amixer` 和两个 `pulse-test-*.raw` 到私有 `/run` 路径。执行时让 `phone-native-wlan-audio.sh` 与手机端探针位于相同目录。以下示例中的 `marble_ram_ssh` 是用该次试验的已验证 SSH 主机密钥与连接参数配置的非 TTY SSH 调用。每次运行仅流式传输两段 PCM，主机保存频谱摘要和运行日志。 [R13 归档哈希](../../../../work/marble-mainline/phone-halium-5326-dev/ram13-wlan-audio-preflight/SHA256SUMS)

```sh
# Bash 或 zsh。每轮设置独立的 run_dir 和实际 boot_id。
set -o pipefail
arm=stock-startup  # 下一次新启动使用 detector-reload
marble_ram_ssh "sh '$ram_payload/phone-native-pulse-reprobe.sh' --$arm '$boot_id' '$ram_payload'" \
    2>"$run_dir/runtime.log" |
    python3 analyze-native-pulse-reprobe.py capture "$arm" "$boot_id" >"$run_dir/capture.json"
python3 analyze-native-pulse-reprobe.py verify "$arm" "$run_dir/runtime.log" "$run_dir/capture.json"
python3 analyze-native-pulse-reprobe.py compare \
    "$startup_dir/runtime.log" "$startup_dir/capture.json" \
    "$reload_dir/runtime.log" "$reload_dir/capture.json"
```

比较要求不同的 boot ID、一致的内核版本字符串、配置、声卡参数和路由音量，还要求两组的播放和采集 PCM 硬件指针都前进。仅重载组检出两段测试音，表明原厂调度下该次重载影响了声学结果。两组均未检出时，仍需单独研究重载与定时调度的交互。 [主机分析器](analyze-native-pulse-reprobe.py) · [离线对照](../../../../work/marble-mainline/phone-halium-5326-dev/stock-card-reprobe-preflight/offline-fixtures.log)

2026-12-10 22:51:02，R14 在 boot ID `8b92d104-58f4-40d3-808c-eb651c1c6e07` 完成了原厂启动组。实体麦克风依次在 1300 ms 和 1800 ms 检出 1103 Hz 和 1571 Hz，峰值分别是静音或邻频对照上限的 12.86 倍和 12.75 倍。播放和采集硬件指针均有前进，声卡模块保持相同的 `tsched=yes` 参数，混音器和 PulseAudio 单元恢复检查通过。这次验证了普通座席的原厂调度可以完成实机声学回环。 [频谱摘要](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/native-audio-sequencing-stock-startup/summary.json) · [实机日志](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T224529-14/native-audio-sequencing-stock-startup/runtime.log)

R13 在同一守护进程中重载声卡并关闭定时调度时检出了两个频率，随后正常服务重启中的 `tsched=yes` 和 `tsched=no` 两组都未检出。2026-12-10 23:18，R15 的独立新启动 `5caba92f-b177-4cb2-bce7-7283d11dc9a5` 完成了同参数 `detector-reload` 组。两个频率在 1400 ms、1900 ms 依次检出，分别为对照的 12.83 和 12.79 倍，PCM 前进和状态恢复检查通过。比较器确认 R14 原厂启动与 R15 同参数重载均通过，两组都使用原厂 `tsched=yes`，PCM 周期和缓冲尺寸相同。继续使用原厂调度，R13 的间歇失败仍待复现。 [R13 重载结果](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/stock-tsched-off-verified/pulse-stock-tone-summary.log) · [R14/R15 真机 A/B](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T231524-15/r14-r15-native-audio-ab.json) · [R15 恢复日志](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T231524-15/native-audio-sequencing-detector-reload/runtime.log)

原生 WLAN 再次扫描到 16 个 BSS。ConnMan 正在运行，其 Wi-Fi 技术项的电源、连接和共享均为关闭。USB ECM 在只读查询后保持 `configured`。网卡声明支持 managed 和 AP，关联、DHCP 和 DNS 仍需独立的已授权测试接入点。 [WLAN 扫描](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/wlan-activation-scan.log) · [ConnMan 技术状态](../../../../work/marble-halium/parity-v9/phone-mainline-dev-20261210T220639-13/native-wlan-audio-13/wlan-connman-dbus-readonly.log)
