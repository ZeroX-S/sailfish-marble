# Marble 主线基带检查

在实体 Marble 的 Sailfish 5.3.0.26、Linux 7.2.8 RAM 会话中运行以下命令。输出记录同一轮的启动 ID、MPSS 状态、IPA 绑定、RMTFS 字符设备、相关模块及 oFono 的 D-Bus 名称所有权。固件字段仅表示文件是否存在。

```sh
sh phone-native-modem.sh --check
```

当前设备树启用了 `/soc@0/remoteproc@4080000` 和 `/soc@0/ipa@3f40000`，分别请求 `qcom/sm8475/xiaomi/marble/modem.mdt` 与 `qcom/sm8475/xiaomi/marble/ipa_fws.mdt`。7.2.8 的 SM8450 MPSS PAS 描述使用 `auto_boot=false`。模块归档包含主线 `qcom_q6v5_pas`、`qcom_glink_smem`、`rmtfs_mem`、`ipa`、`qrtr`、`qrtr_smd` 和 `rmnet`。后续先核对 RMTFS 隔离及完整签名固件集合，再进行基带启动试验。

与固定的 Pmaports `v20261008` Git 文件树比较，旧的完整本地 modem 集合仅有 31 项中的 8 项一致，IPA 集合有 6 项中的 4 项一致，差异包含两个 `.mdt` 和 `ipa_fws.b04`。另有 424 个 `modem_pr` 条目需要随对应版本核对。应把旧本地固件和固定版本各当作完整候选集合。[固定的 Pmaports 固件配方](https://github.com/iLtanaka/pmaports/blob/c8dafb0aedb685b61387c879c246fc46bc49b98c/device/testing/firmware-xiaomi-marble/APKBUILD#L78-L85)

本地 arm64 `rmtfs` 用户态识别主线 `/dev/qcom_rmtfs_memN`，其旧目录还包括 GKI 设备和模块。后续 RMTFS 验收需要只读持久化种子、RAM 写入副本、独立设备白名单，以及所选运行时对这些路径的验证。当前探针只检查字符设备类型，不打开其共享内存。v9 的两个 oFono modem 证明旧 Android RIL/Binder 控制面。上游在相同硬件通过主线 IPA 验证的是 LTE 数据、短信及信号。当前主线 QRTR/QMI 与 Android RIL 需要分别取证。[v9 基线](../../../../work/marble-halium/parity-v9/phone-mainline-preflight/v9-parity-passive.log) · [ALT Mobile 实机记录](https://github.com/iLtanaka/alt-mobile-marble/blob/9c5315d38445283ba0677d6bfd3012c9b028574e/README.md#hardware-status)

主线 7.2.8 的 `qrtr_create()` 将 `AF_QIPCRTR` 限定在 `init_net`。R5 Android 配置使用 `lxc.net.0.type=empty`，实机 LXC 日志也确认了 `CLONE_NEWNET`。因此当前容器中的 RIL 无法直接打开原生 QRTR，宿主 QRTR/QMI 是当前最直接的验证路径。R5 包含 oFono 守护进程，v9 的厂商 Binder 扩展仍需单独适配。[R5 实机 LXC 日志](../../../../work/marble-halium/parity-v9/phone-mainline-halium-marked-r2/halium.log)

已运行的 MPSS 可用以下可选命令执行限时 QRTR 服务发现。归档仅含旧本地已校验的 arm64 `qrtr-lookup` 和私有加载依赖。命令在 RAM 开发会话中复验归档后执行，报告 DMS、NAS、WMS 和 WDS 的服务计数。结果可用于确认控制面入口，注册、呼叫和数据传输另做实机验收。[查询工具归档](../../../../work/marble-mainline/native-modem-diagnostics/mainline-qrtr-lookup.tar.gz) · [查询工具校验](../../../../work/marble-mainline/native-modem-diagnostics/SHA256SUMS)

```sh
sh phone-native-modem.sh --lookup mainline-qrtr-lookup.tar.gz
```
