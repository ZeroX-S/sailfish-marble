# V9 对齐：首批实施结果

2026-12-17最新：候选6与配套音频DT已部署，复位/IRQ归属与当前音频运行期已核对。
本次启动的音频任务未执行，补启动系统及用户音频服务后恢复真实声卡；
**完整自动启动门槛未通过，未试听，不宣称噪声修复**。见[候选6实测](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-v9-lifecycle-20261217/ACTUAL-RESULT.md)。

2026-12-17 后续更新：用户授权跳过新备份，根卷已离线修复，R3 启动画面和
桌面接管实机通过，当前根卷错误计数为 0。见[实测记录](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/boot-feedback-regression-20261217/ACTUAL-R3-RESULT.md)。下文保留首批实施事实。音频候选 5 后续已激活、真实顺序修正生效，但仍复发；
[V9 供电/复位/时钟静默对照](/Users/zerox/Documents/Codex/2026-05-30/new-chat-3/work/marble-mainline/audio-resume-20261216/v9-power-audit-20261216T182400Z/REPORT.md)已完成，未宣称噪声修复。

2026-12-16，首批实施时 Sailfish 5.3.0.26 / Linux 7.2.8，启动 ID
`6668303b-a887-4d6d-a36c-6a7c5da12d39`。
本批已安装并核验音频候选 4，以及三个独立兼容包。完整 80 项计划仍在执行，
不能据此宣称全部 V9 功能通过。

## 实际落地

| 项目 | 实施与验证 | 仍需验收 |
| --- | --- | --- |
| 音频候选 4 | 精确审阅包安装并普通重启一次；实际加载 AW `r56.aw88263s3`、机器驱动 `r56.media-start1`，Q6 `r56.7.lifecycle2` 保持原字节。核心服务、RPM、模块清单、五个 PCM 和 A 槽/GPT 检查通过。 | **用户已确认仍有持续噪声**，候选4没有解决根因。首个约31.6秒的采样窗口未观察到播放，实际操作与采样错开；随后两分钟自然播放跟踪也没有音频事件，不作为声学证据。下一步同步捕获真正异常的播放会话。 |
| 中文拼音 | `pinyin-compat 0.1-1` 恢复五个精确 V9 路径。两个布局通过手机上的原版 LayoutModel、handler 和 TT9 字典契约：nihao→你好、回删、私有编辑器提交及重置。原键盘包与用户布局偏好保持。 | 测试编辑器没有向用户输入框提交；正常 Maliit UI、中英文切换和安全输入待验。 |
| HTTP/1 配置归属 | `http1-compat 0.1-1` 纳管三个与 V9 逐字节相同的原文件，恢复缺少的 environment.d 别名；原内容未改，Lipstick/MCE/PulseAudio PID 未变。 | 新会话/booster/Sailjail 的应用网络与前后台行为仍分别验收。 |
| 指纹与按键声明 | `hardware-capabilities 0.1-1` 恢复 `Fingerprint=1`、`Key=1` 和 V9 三个 Qt 按键码。指纹与三个按键的 SSU 查询由缺失变为存在，原有电池能力保持；普通用户能读到指纹 IDLE。 | 未注册/识别指纹、未改 PIN、未注入按键；实体音量键与指纹正反例仍待用户操作。 |

首批实施后共有 783 条 RPM 记录。标准核心 19、启动准备 2、开机画面 2、原音频/通话包
均保留；本批没有热卸载声卡、重刷启动镜像、切槽、录音、拨号或发送短信。
安装前的回退包、配置与 RPM 数据库备份已保存并校验；各兼容包的临时 RAM
安装状态已在复制后清理。

## 新发现及处理

指纹和音量按键不只是未测试：它们的 CSD/SSU 硬件声明确实在当前路线中遗漏。
已按原 V9 字段补齐为独立单文件包，而不是修改原版 Settings、设备锁或凭据。
字段映射与片段命名依据来自 [ssu-sysinfo 功能表](https://github.com/sailfishos/ssu-sysinfo/blob/master/lib/hw_feature.c)
和 [配置发现实现](https://github.com/sailfishos/ssu-sysinfo/blob/master/lib/ssusysinfo.c)。

完整性检查还发现四个指纹模块仅 mtime 为 epoch 0；内容、权限、属主、大小均与
RPM 匹配。只恢复了 RPM 记录的 mtime，未改变二进制或已加载模块。
原版 encpartition `%ghost` 选择器实际是 root 组的 `encsfa` 符号链接，与 RPM 的
ghost 占位组不同；该精确运行期例外已记录，未改变设备锁权限。
基础相机包既有的三项差异继续保留并追踪，未伪报全量 RPM 干净。

拼音安装过程的键盘 PID 保护检查未通过，但文件、原包和偏好检查均通过；
没有执行键盘重启命令，也没有足够证据归因该进程变化。随后两个实际 handler
契约通过，正常 UI 生命周期仍待验。

## 其它已验证与下一步

- 指纹准备检查包含普通用户 DBus 访问、真实硬件声明、设置页文件和包完整性，
  不读取模板名称或凭据，不能代替注册/匹配通过。
- 当前 wlan0 绑定的 HTTP 204 和启用 TLS 验证的 HTTPS 204 通过，没有更改网络状态；
  新关联、休眠重连和切换网络仍待验。
- MCE 实际持有两个音量键输入节点，真正的 `ohmd.service`、资源/路由 DBus owner
  和 PulseAudio mainvolume 模块均存在。`ohm.service` 是不存在的旧名字，不用于判定
  策略服务状态。这些接线检查仍不能代替实体按键及实际音量效果。
- 下一步先同步捕获候选4的异常会话以继续定位，并补实体音量键结果，再进行指纹注册/匹配、
  正常输入法及其余日常功能。每组声音测试后等待反馈，不自动叠加新的出声组。

[完整功能计划](marble-v9-parity-plan.md) ·
[机器执行记录](../platforms/xiaomi/marble-sailfish/mainline/parity/execution.json) ·
[本批证据清单](../work/marble-mainline/v9-parity-20261216/implementation-wave1/manifest.json)

## Astra 独立分析及后续候选

新的同步正常组确实采到实际音频，用户确认这一组正常；20,042 条事件未报告丢失。
其中四次新扬声器会话仍提前提交两个 buffer，证明候选4的 POST 设置没有挂到
拓扑稍后创建的媒体 FE。该缺口也存在于正常听感，尚不能作为噪声全部根因。
Astra 核实并审阅了 late-probe runtime 修正；候选5的18组注册回归、
GCC/Clang ASan/UBSan 和匹配7.2.8内核编译通过，AW/Q6 保持原字节。
候选5后来已安装，真实顺序修正生效但噪声仍复发。此前采用限时滚动自然使用观察，让用户只标记一次自然异常，
不再反复手动敲击短采样组。参见
[Astra 报告与候选5](../work/marble-mainline/audio-resume-20261216/ASTRA-FINDINGS-AND-CANDIDATE5.md)。
