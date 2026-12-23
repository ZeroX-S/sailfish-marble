# V9 → 当前主线版本的功能计划

[新启动复核](../release-readiness/integration/boot-recheck/README.md)和[键盘升级与回退](../pinyin-compat/keyboards/README.md)已按启动编号分开记录。

[蓝牙发现](../bluetooth/discovery/README.md)已按 BT-01 实机验收。[WireGuard 双栈](../wifi-control/tunnel/README.md)已补充 CM20 后续的 DNS、IPv6 前缀和分流默认路由实机隔离证据，仍是部分验证。

[12 月 20 日整合验收](../../../../../work/marble-mainline/integration-20261219/MATRIX.md) · [RC1 早期验收](../../../../../work/marble-mainline/adaptation-rc1-20261218/MATRIX.md) · [首轮 HADK 与项目验收对照](../../../../../work/marble-mainline/hadk-after11-20261218/ACCEPTANCE.md)

按历史 V9 逐项验证。当前保留音频候选 11，优先完善其他功能。
当前清单为 18 类、80 个独立验收项，覆盖全部 23 个 V9 板级 RPM 的承接关系。
指纹注册/取消/删除、匹配正反例、PIN 回退分别列项；实体音量键单按、长按、
边界和媒体/通话/耳机/蓝牙角色恢复也分别列项。

- [完整功能表和执行计划](../../../../../docs/marble-v9-parity-plan.md)
- [功能数据](features.tsv) / [机器可读计划](plan.json)
- [V9 包承接](providers.json) / [历史与当前证据](sources.json)

编辑 `features.tsv`、`providers.json` 或 `sources.json` 后运行：

```sh
python3 platforms/xiaomi/marble-sailfish/mainline/parity/render-plan.py
```

生成器核对唯一 ID、状态、证据文件、全部 23 个旧包及功能引用，随后更新文档和 JSON。
它不连接手机，也不改变验收状态。不能用“包存在”“服务活动”“节点存在”替代实际行为。

2026-12-18 的[后台验收记录](../../../../../work/marble-mainline/usable-20261218/RESULT.md)包含新会话绑定、已安装版本和未验证项。使用 probe-daily-readiness.sh 收集状态，不发起拨号、发声或取景。

早期实机只读快照位于 `work/marble-mainline/v9-parity-20261216`。
原被动探针 `halium/parity/probe-runtime.sh` 已增加当前 GNSS official backend 的识别，
避免将旧 bridge 缺失或 GeoClue 按需空闲误判为功能失败。

[候选 11 后的日常功能更新](../../../../../work/marble-mainline/daily-after11-20261218/RESULT.md)记录相机基础包、对焦、拼音和启动摘要。按用户要求保持音频候选 11，使用 probe-preserved-audio11.sh 只读核对该版本。当前 HAL 15 已安装，原相机进程仍使用 HAL 14。

[完整 ConnMan 分流、重连及临时 RPM 回退](../wifi-control/tunnel/daemon/README.md)已完成隔离验证，现用网络未切换。
