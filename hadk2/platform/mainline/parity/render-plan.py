#!/usr/bin/env python3
"""Render the evidence-backed V9/current inventory and ordered execution plan."""
import collections
import csv
import json
from pathlib import Path

here = Path(__file__).resolve().parent
repo = here.parents[4]
rows = list(csv.DictReader((here / "features.tsv").open(), delimiter="\t"))
sources = json.loads((here / "sources.json").read_text())
providers = json.loads((here / "providers.json").read_text())
snapshot = json.loads((repo / "work/marble-mainline/v9-parity-20261216/current-baseline.json").read_text())
execution_file = here / "execution.json"
execution = json.loads(execution_file.read_text()) if execution_file.exists() else None
labels = {
    "verified-current": "本轮实机通过", "partial": "部分证据／仍有缺口",
    "retest": "已有当前路线证据／本轮待复验", "gap-confirmed": "明确差距",
    "unverified": "缺功能验收", "known-issue": "已知问题未解决",
    "blocked-physical": "需实体睡眠/唤醒", "blocked-accessory": "需测试配件",
    "blocked-user": "需用户实体操作", "blocked-environment": "需定位环境",
    "isolated": "隔离／禁止直接重试",
}
v9_basis = {
    "BOOT-01": "历史同机启动；新状态画面为本轮扩展",
    "BOOT-02": "历史同机与 Recovery 来宾，非完整冷启矩阵",
    "BOOT-03": "历史回退/哈希；Recovery ZIP 为来宾验收",
    "BOOT-04": "历史日志；失败画面为本轮扩展",
    "DISPLAY-01": "同机 GPU/内屏历史", "DISPLAY-02": "同机亮灭及刷新率历史",
    "DISPLAY-03": "v9 打包/来宾；部分同机历史", "DISPLAY-04": "同机 Cover 修复历史，完整矩阵不足",
    "INPUT-01": "同机触控和桌面历史", "INPUT-02": "同机按键/显示历史",
    "INPUT-03": "下游 DT2W 实现及同机历史", "INPUT-04": "s2idle 来宾；实体深睡未完整验收",
    "POWER-01": "电量图标同机修复；完整电量曲线不足",
    "POWER-02": "历史充电属性；最终插拔矩阵不足",
    "POWER-03": "actdead/SSH 目标策略来宾验收",
    "POWER-04": "旧 WALT/调度配置已交付；主线路线不同",
    "POWER-05": "s2idle 配置与部分历史，无完整实体功耗矩阵",
    "STORAGE-01": "v9 绑定挂载；当前 LVM2 是路线变化",
    "STORAGE-02": "容量来宾/同机历史；v9 原生 12 GB 读数缺证据",
    "STORAGE-03": "打包和部分同机恢复历史",
    "UX-01": "220 官方 UX 包/来宾；部分同机应用",
    "UX-02": "真实字典来宾输入契约及同机键盘历史",
    "UX-03": "打包/来宾与部分同机设置历史",
    "UX-04": "向导/设备锁主要为来宾验收",
    "UX-05": "官方终端/开发模式打包及历史", "UX-06": "v8 真实用户/Sailjail/booster 环境验收",
    "UX-07": "官方 Clock/NGFD 交付，完整实体通知矩阵不足",
    "UX-08": "中文/笔画/TT9 交付及来宾验证",
    "WIFI-01": "同机真实连接历史", "WIFI-02": "同机连接及配置；完整恢复矩阵缺失",
    "WIFI-03": "优先级实现/来宾；无完整无缝切换验收", "WIFI-04": "VPN provider 打包，非真实隧道通过",
    "CELL-01": "双槽/换卡同机历史；精确 v9 矩阵不足",
    "CELL-02": "LTE 同机历史；5G 实体数据缺证据", "CELL-03": "LTE 数据同机历史",
    "CELL-04": "通话/IMS 同机历史，非完整 carrier 矩阵",
    "CELL-05": "媒体/通话历史；有线路由主要为来宾",
    "CELL-06": "QTI SMS 扩展已交付；精确 v9 双向终态不足",
    "AUDIO-01": "PAL 同步设备启动实现和历史媒体行为",
    "AUDIO-02": "历史媒体行为及 PAL 实现", "AUDIO-03": "同机媒体/通话历史",
    "AUDIO-04": "麦克风接入；精确 v9 声学矩阵不足",
    "AUDIO-05": "TRS/TRRS 主要为 HVF，实体闭环不足",
    "AUDIO-06": "同机音量键/OHM 修复历史", "AUDIO-08": "同机音量键历史，边界矩阵不足",
    "AUDIO-09": "角色/路由实现及部分同机历史", "AUDIO-07": "NGFD/快门反馈与历史行为",
    "BT-01": "同机扫描历史", "BT-02": "配对/OBEX 未统一实机验收", "BT-03": "配对音频缺实体结果",
    "SENSOR-01": "历史同机七/八通道", "SENSOR-02": "方向样本，完整 UI 联动不足",
    "SENSOR-03": "ALS/距离样本，完整策略联动不足", "SENSOR-04": "SSC/SLPI 接入与同机历史",
    "CAMERA-01": "前后 Camera3 帧历史；v9 完整三镜矩阵不足",
    "CAMERA-02": "方向/EXIF 实现及部分历史，完整矩阵不足",
    "CAMERA-03": "Camera3/MP4 实现，完整矩阵主要为 HVF",
    "CAMERA-04": "Camera3 crop/zoom 协议已交付",
    "CAMERA-05": "vendor focus 控制已实现，实体 AF 证据不足",
    "CAMERA-06": "预热/恢复实现和部分历史", "CAMERA-07": "授权/MDM/闪光实现与来宾验收",
    "FP-01": "Goodix/Gatekeeper/KeyMint 与 RPMB 打包/历史",
    "FP-02": "早期同机注册恢复确认；精确 v9 ZIP 仍不完整",
    "FP-03": "历史指纹支持，完整匹配正反例不足",
    "FP-04": "PIN/首次解锁来宾；完整实体矩阵不足",
    "EXTRA-01": "控制器接入，标签事务缺统一实机结果",
    "EXTRA-02": "灯控实现/历史，光学验收不完整", "EXTRA-03": "同机振动恢复与 NGFD 插件",
    "EXTRA-04": "IR 模块/配置，外置接收闭环不足",
    "GNSS-01": "v8 mock Binder 生命周期通过", "GNSS-02": "没有新版实体定位通过证据",
    "MEDIA-01": "Droidmedia/软件回退实现，VPU 实体矩阵不足",
    "MEDIA-02": "媒体实现；QQ Music 停滞曾修环境", "MEDIA-03": "Tracker 历史修复及 Gallery 扩展来宾",
    "USB-01": "MTP/设备锁模拟 UDC 来宾，真实 ECM 可用",
    "USB-02": "开发者模式/SSH 来宾及 ECM 同机历史",
    "USB-03": "实体 USB 历史；最终矩阵不足",
    "RELEASE-01": "23 适配包/763 RPM 的发布清单",
    "RELEASE-02": "正式源/离线开发工具交付及来宾",
    "RELEASE-03": "可复现/Recovery 来宾通过；完整实机资格 false",
}
assert rows and len(rows) == len({r["id"] for r in rows})
assert set(v9_basis) == {r["id"] for r in rows}
for row in rows:
    assert len(row) == 9 and None not in row and all(row.values()), row
    assert row["status"] in labels and row["priority"] in {"P0", "P1", "P2", "P3", "P4", "P5"}
    for key in row["v9_evidence"].split(",") + row["current_evidence"].split(","):
        assert key in sources
    row["v9_scope"] = v9_basis[row["id"]]
    row["status_label"] = labels[row["status"]]
    row["v9_evidence"] = row["v9_evidence"].split(",")
    row["current_evidence"] = row["current_evidence"].split(",")
for key, source in sources.items():
    assert Path(source["path"]).is_file(), (key, source["path"])
old_rpms = {p.name for p in Path("/Users/zerox/WorkSpace/Sailfish OS/work/builds/marble-rpms-v9/repo").glob("*.rpm")}
assert {r["v9_rpm"] for r in providers} == old_rpms
ids = {r["id"] for r in rows}
assert all(set(p["feature_ids"]) <= ids for p in providers)

def md_link(text, path):
    return f"[{text}](<{path}>)" if " " in path else f"[{text}]({path})"

def refs(keys):
    return "、".join(f"[{key}]" for key in keys)

out = ["# Marble 日常可用性与 V9 功能对照", "",
       f"2026-12-20 更新，共 {len(rows)} 项验收，覆盖 {len(set(r['domain'] for r in rows))} 类功能。每项由真实使用结果决定是否通过。", "",
       "## 当前状态", "",
       "- [B20] 新启动编号 361a4524-f25c-4ebe-bd66-08807873c80c，实机仍为 Linux 7.2.8。启动检查通过 14/17，内核最早日志缺失、31 次 GPU AHB 错误和 Android 数据阶段阻塞仍在 [B20-GATE]、[B20-INIT]。hadk2 未在手机启动。",
       "- 桌面已加载新版 libhybris 和 Qt 光感插件 [B20-MAPS]，五个监控进程、IMS 事件脚本与相机 HAL 15 生效 [B20-WATCH]、[B20-IMS]、[B20-CAM]。电池和核心温度有效，表面估温仍为 -9999 [B20-TEMP]。音频固定 11 [B20-AUDIO]。",
       "- [K20] 笔画和编辑器切换修正已在实机临时根通过两次第 2 版到第 4 版再回退的试验 [K20-A]、[K20-B]。生产键盘仍为第 2 版，未做桌面输入测试 [K20-END]。",
       "- [B20-USB] 工作区归档后两个虚拟盘的回退摘要仍可核对，原始串口日志已缺失。",
       "", "## 此前各轮记录", "",
       "- [FIT20] 现用主线为 7.2.8，hadk2 仅离线验证。两次生成和撤销保持 4,570 个原属性及全部 19 个早期模块 [FIT20-READ]。错误基础树已隔离。",
       "- [INIT-UNDO] 之前一次失败试装留下的挂载已清理。新测试的中断和正常撤包均无残留 [INIT-UNDO-LOG]、[INIT-UNDO-AFTER]。",
       "- [CM20] 完整修正版在隔离网络通过 10 轮，已复核 /73 [CM20-73]。应用另有 4 次 8 MiB 读取 [CM20-HTTP]。生产服务未替换 [CM20-POST]。",
       "- [BT20] 现用手机通过 BT-01。两次显式停止和一次客户端退出均恢复原开关与配对标志 [BT20-CHECK]、[BT20-END]。未进行配对、传文件或蓝牙音频测试。",
       "- [WG20] 原版双栈导致隔离 ConnMan 退出 [WG20-FAIL]。修正包两次双栈连接、应用解析、传输及临时根回退通过 [WG20-A]、[WG20-B]。早期 DNS 清理补丁当时只通过手机回调测试 [WG20-DNS]。现用网络未切换 [WG20-POST]。",
       "- [D20] 手机已装背光修正，包头从 799 增至 800 [D20-PKG]。四次隔离唤醒通过 [D20-TEMP]、[D20-READ]。真实 MCE 仍用旧模块，亮度偏好 95，系统失败服务 0，音频 11 保持原样 [D20-LIVE]、[D20-END]。",
       "- [G20] 新构建写入原厂 GPU 型号 Adreno725v1。同机临时切回正确型号后 AHB 中断依然出现，两个尺寸均能复现 [G20-CHECK]。未改变手机内核、原厂驱动或桌面。",
       "- [I20] 熄屏时 1,479 次无线接收状态轮询有 1,459 次无描述符 [I20-RING]。内核候选已在手机用户态回放 [I20-ARM]，未加载。深睡及功耗仍待实测。",
       "- [R20] 私有系统根归档已逐项读回 37,236 条 [R20-READ]。184 个启动相关路径在本机 ext4 撤销后测试盘摘要一致 [R20-FS]，未执行手机安装或分区恢复。",
       "- [S210] 手机正在运行原版 7.2.8。Android 的 post-data 仍阻塞，背光包安装前后都见 bootctl 等待 [S210-LIVE]、[D20-HAL]。私有第二阶段 init 已实际处理 Health 请求 [S210-RUN]，原声明的失败可复现 [S210-STOCK]。",
       "- [S210-DIST] 第 10 版有三次完整内存根安装，两个首次启动任务对照和两轮启动策略版本切换 [S210-TX]、[S210-LOG]。USB 候选已反向重建 [S210-USB]，没有实体引导。原系统和音频候选 11 未变 [S210-END]。",
       "- [S210-DONOR] 手机 Android 目录中 6,700 个文件内容与参考一致，链接所属组和扩展属性有差异。新私有安装归档保留原始信息 [S210-META]，未部署。",
       "- [SUP19] 五个服务监控脚本的优化包已安装。22 秒同机对照中，旧脚本及子进程约用 880 毫秒 CPU 时间，新程序约 25 毫秒 [SUP19-CPU]。实际仍运行旧脚本 [SUP19-END]，尚无续航结论。",
       "- [QALS] 背光包安装前，默认 Qt 插件已在手机安装。两个新进程均收到同一事件的照度和暗光等级 [QALS-ON]、[QALS-REP]。亮屏时背光预写失败已定位 [QALS-PANEL]，修正已安装，效果仅在独立环境通过 [QALS-SIM]、[QALS-TX]。手机仍使用旧 MCE 和桌面插件 [QALS-END]。",
       "- [NOW19] 记录此前的增量更新。[NOW19-STATE] 当时记录 798 条 RPM，音频保留候选 11。新进程 libhybris 独立加载 21/21，桌面仍为原映射。原厂驱动 AHB 错误仍在。系统未安装 Mesa。",
       "- 已启用修正后的 SensorFW 和环境光能力声明。三轮锁屏亮灭收到了带新时间戳的 0 lux，非零光照和距离遮挡待验。已修好 UDisks2 链接。IMS 仍运行旧轮询器。见 [NOW19-LCK]、[NOW19-ALS]、[NOW19-MTP] 和 [NOW19-IMS]。",
       "- [NOW19-REV] 复核本轮十个包在实机内存根内的撤销。下列各次发行候选、隔离测试和旧系统清单按当时状态记录。",
       "", "## 分阶段记录", "",
       "- [完整适配目标与五阶段验收](../platforms/xiaomi/marble-sailfish/mainline/release-readiness/plan.md)按官方指南单列内核并覆盖另 18 个硬件领域、HADK 清单 25 项以及项目 18 类 80 项。见[最新验收明细](../work/marble-mainline/integration-20261219/MATRIX.md)。",
       "- [FULL9] 真机两轮从空根安装 795 个 RPM，开启脚本和触发器。升级与撤销见 [FULL9-FIRST]、[FULL9-REPEAT]。40 行差异见 [FULL9-DELTA]。USB 第二阶段已修正临时根检查 [FULL9-USB]，未实际引导。生产系统保持原样 [FULL9-END]。",
       "- [RPM9] 先前两次私有 RPM 事务均得到 797 条记录，见 [RPM9-RUN]、[RPM9-CHECK]。末次核对 783 个文件和链接的恢复见 [RPM9-UNDO]。手机现有包未改动 [RPM9-END]。该试验关闭了安装脚本，后续完整安装单列。",
       "- [PAIR9] 第 9 版 UFS 引导只面向 A 槽布局。[RAM9] 单独封装到内存，离线复核见 [RAM9-CHECK]。实际仍加载旧图形库 [RAM9-GL]，Android 仍等待 [RAM9-JOBS]。两套离线文件相同，反向还原见 [PAIR9-FIT]、[PAIR9-REV]。真机临时根执行与撤销见 [PAIR9-EXEC]、[PAIR9-CHECK]。795 个 RPM 和独立配置见 [PAIR9-ROOT]、[PAIR9-PROFILE]。未安装整套系统或验证实体回退。",
       "- [LAUNCH9] 真机 LXC 的 41 个挂载和原厂 Health 分派见 [LAUNCH9-VIEW]、[LAUNCH9-API] 和 [LAUNCH9-CHECK]。第 9 版选择与回退见 [LAUNCH9-UNIT] 和 [LAUNCH9-PKG]。原有 Android 启动仍在等待 [LAUNCH9-AFTER]。",
       "- [TEMP8] 对比了原版超时 [TEMP8-BEFORE] 和包内修正版 [TEMP8-AFTER]。手机已更新至 current2 [TEMP8-DISK]，另 794 条记录未变。两次回退分别见 [TEMP8-PAIR] 和 [TEMP8-CHECK]。生产服务仍待激活 [TEMP8-END]。",
       "- [CSD19] 配置对照见 [CSD19-HW] 和 [CSD19-TEST]。手机临时库中三包依赖通过 [CSD19-TRIAL]，82 个证据反例均被拒绝 [CSD19-CHECK]。未安装或执行 CSD [CSD19-END]。",
       "- [GAL19] 中原版与两个独立 RPM 的对照见 [GAL19-ORIG]、[GAL19-FIX]、[GAL19-AGAIN] 和 [GAL19-ROLL]。四轮查询及缩略图像素复核见 [GAL19-CHECK] 和 [GAL19-PIX]。现用系统保持原版 [GAL19-END]。",
       "- [HZ19] 的 0b 双模式开关默认关闭。早期 11 次启动的同步信号见 [HZ19-TE]，现用单模式见 [HZ19-LIVE]。临时树与模拟故障恢复通过 [HZ19-DT]、[HZ19-RUN]。当前未换内核 [HZ19-END]。",
       "- [WL19] 当前 Lipstick 连接见 [WL19-CTRL] 和 [WL19-GL]。原版计算器的私有应用卡片与 6 次焦点恢复见 [WL19-CALC]、[WL19-COVER]。原厂桌面仍在运行，历史错误未增加 [WL19-END]。未验真实任务切换与正常 Sailjail 启动。",
       "- [KMSG19] 最近三次保留的内核日志都从约 8 秒起，见 [KMSG19-LOG]。手机副本已验证普通和充电配置 [KMSG19-POWER]，两份新镜像一致 [KMSG19-ARCH]，逆向重建与上一版完全一致 [KMSG19-UNDO]。尚未开机。后续 9 个亮屏区间中的 5 个有新增 AHB 日志，见 [KMSG19-GPU] 和 [KMSG19-RAW]。",
       "- [WDT19] 历史 Android 记录显示 Gunyah 看门狗曾成功初始化，见 [WDT19-BOARD]。主线没有已注册设备，见 [WDT19-LIVE] 和 [WDT19-OWNER]。两次单核构建共 768 个模拟恢复周期无漏喂，见 [WDT19-MODEL]。未实测看门狗。",
       "- [HOLD19] 实机约 50.6 秒已报告 A 槽原本成功，见 [HOLD19-STATE]。两轮隔离验证见 [HOLD19-NATIVE]。计入已有的真实启用链接后，临时根的 34 步异常恢复见 [HOLD19-LAYOUT]。未触发真实槽位切换。",
       "- [INIT19-JOBS] 修正 Android ps 把等待脚本显示为 sh 造成的漏报。两轮都看到启动标记未清除，普通启动仍未通过，见 [INIT19-READY]。",
       "- [PKG19] 已按实机启动器归属 [PKG19-HOST] 校验 41 份候选规则 [PKG19-TRIAL]。第 7 版 49 包在两个临时根完成安装和回退，见 [PKG19-RPM]、[PKG19-49]。现用系统仍在重试，见 [PKG19-END]。",
       "- [HWAPI19] 原厂 Health 2.1 在独立 Binder 中通过 12 次电池数据对照，见 [HWAPI19-HAL]。两个版本的启动规则和 41 个候选文件的临时回退见 [HWAPI19-CLASS]、[HWAPI19-RADIO]。真实系统仍未加载候选，见 [HWAPI19-END]。",
       "- [INIT19] 现有 Android 供体在启动时等待 BootControl，GNSS 进程等待 IHealth，见 [INIT19-POST]。候选的 7 个文件在手机独立副本中分别验证回退，见 [INIT19-ROLL]。仍有后续服务风险，见 [INIT19-CLASS]。普通启动判据已扩大到七份输入，实机未通过，见 [INIT19-WATCH]。",
       "- [BINDER19-IN] 临时订阅时，10 个带有效时间戳的光感零值抵达现用 SensorFW，原通道跳过发布。转发到隔离环境后，两个 Qt 接口和 MCE 同时收到有效样本，见 [BINDER19]、[BINDER19-OUT] 和 [BINDER19-AUDIT]。当时尚未切换 [BINDER19-POST]，后续已启用 [NOW19-CHAN]。",
       "- [ALS19] 与 [ALS19-CHECK] 在真机私有环境验证了真实零照度和空快照的区别。[ALS19-ACT] 记录切换前无有效光感时间戳。第 6 版 48 包临时根回退见 [ALS19-48] 和 [ALS19-POST]。生产服务与候选 11 未变，见 [ALS19-AUDIO]。整机仍待验收。",
       "- [THERM19] 真机私有 MCE 的受控输入产生 22 条与查询匹配的通知，DSME 在真实测点延迟出现后恢复温度，见 [THERM19-SIG]。生产仍未激活。另有 [THERM19-ADC] 的 8 路热敏输入，离线配对两次一致，见 [THERM19-FIT]。尚未实机启动或确认测点位置。",
       "- [TYPEC19-IN] 实机供电在线，UCSI 报 C，高通接口报 SDP。原程序在手机隔离环境中把 C 误判成断开。第 2 版 USB 包两次原生构建一致，设备隔离试验两轮各 23 例通过，见 [TYPEC19] 和 [TYPEC19-RPM]。第 4 版 48 包完成手机临时根升级与回退，见 [TYPEC19-48]。生产服务仍为原版，候选 11 未变，见 [TYPEC19-POST]。",
       "- [CHARGE19] 实机处于普通会话，MCE 和内核一致报告满电。两次读取 USB 为 default，当前和目标模式均为 undefined。数据角色变化的原因待查。关机充电启动分支通过 16 例本地测试，未在手机切换。",
       "- [V3PACK19] 在已有基础根上验证 48 包的安装、旧版升级、卸载、降级及两次虚拟系统交接。[REPOS19] 核对四个仓库的签名与 742 个 RPM。正式发行仍缺历史密钥、工程签名、商店和 OTA 验证。",
       "- [ROOT19] 两次空根安装的 796 条记录一致。新根尚未启动，文件校验的 40 行差异涉及 39 条路径，见 [DEFAULTS19]。较早的 [LAYOUT19] 记录 35 步，包含当时夹具额外创建的目录。尚无实机断电回退证据。",
       "- [CLEAN19] 内核有 1,393 个模块，58,501 个内核导入 CRC 全部匹配。镜像和 1,382 个模块的构建标识不同。Mac 在重建期间两次崩溃，保留现场并关闭了构建实例。三阶段重建未完成。",
       "- [DT2W19] 与 [DT2W19-CHECK] 确认 MCE 接管双击唤醒，手势 4 动作为亮屏，配置比例为 10。遮挡、手指和深睡仍待实测。[IR19] 确认红外继续隔离。",
       "- [SLEEP19] 验证虚拟机中 MCE 自动挂起、RTC 唤醒、DSME 交付和释放。真机实际定时器没有唤醒保护，见 [WAKETIMER19]。额外的整秒修正减小样本迟延，仍有清醒时间与功耗风险，见 [WAKEFIX19]。",
       "- [QUOTA19] 真机两次核对 1 MiB 匿名文件的分配和回收。上限拒写、跨启动、七种本地文件系统与 NFS、SMB 往返仅在虚拟机验证，见 [FS19]。Android 当前看不到 USB 控制路径，见 [USBNS19]。",
       "- [USBLVM19] 在两张独立 QEMU 磁盘上各完成系统根切换，每盘从卷名切换中断、模块索引损坏两种状态恢复。用户卷各 8 次摘要一致，见 [USBLVM19-REP]。未实际断电或更换手机内核。",
       "- [MTP19] 真机生产服务仍列出两次开发者模式。新包在手机隔离进程复验两轮，开发者项由 2 减至 1，切回原版恢复 2，MTP 和仅充电均保留。见 [MTP19-RAW]。未切换实体模式。",
       "- [RESCUE19] 在 QEMU 验证 12 种启动失败可进入 USB 救援，正确根两次进入 systemd。手机只读核对 A 槽已用前缀和 B 槽三个分区，见 [SLOTS19]。真机 IPHB 已验证清醒状态下的定时通知与取消，未实际挂起，见 [IPHB19]。",
       "- [12 月 19 日整合](../work/marble-mainline/integration-20261219/RESULT.md)已完成 47 个包的私有系统安装与回退，手机临时根也通过升级和降级。hadk2 在 QEMU 两次通过 LVM、systemd 和 795 条清单核对。未改变手机启动路径。见 [MERGE-BOOT]、[MERGE-ROLL] 和 [MERGE-PM]。",
       "- [RC1 实机结果](../work/marble-mainline/adaptation-rc1-20261218/RESULT.md)记录 7 个增量包。内存插件已单独升级至 0.1-2，真机隔离 MCE 注册的监听器从 0 个恢复到 2 个，生产进程仍待激活。见 [MERGE-PSI]。SSU 当时识别 22 项，新增环境光后为 23 项。Iris 已通过 H.264 往返和 1080p 合成视频跳转测试。图库可见界面、早期启动、温度、内存和光感的完整验收仍待完成。",
       "- [HADK 与 libhybris 实机核查](../work/marble-mainline/hadk-after11-20261218/RESULT.md)和[逐项结果](../work/marble-mainline/hadk-after11-20261218/ACCEPTANCE.md)记录发布门槛。现用内核检查仍有 21 个错误。新 ABI 候选已在 QEMU 启动，尚未上机。见 [RC1-BUILD] 和 [RC1-LOAD]。",
       f"- 当前系统为 Sailfish OS 5.3.0.26、Linux 7.2.8、Halium 12.1，使用官方 LVM2。安装清单共 {execution['rpm_count']} 条。历史 V9 为 Sailfish OS 5.3.0.22 和 GKI 5.10.245，包含 23 个板级 RPM。",
       "- 原厂 Adreno 路径已安装六个 libhybris 包和 EGL 入口修正，见 [NOW19-LIB]、[NOW19-EGL]。原始隔离对照见 [MERGE-GPU]。实际 AHB 中断仍能复现 [NOW19-GPU]。",
       "- [KGSL19] 的独立 Mesa 修正通过真机 EGL、Wayland 和 Qt Quick 测试。第 2 版两次清洁编译一致。两轮私有 RPM 事务共 154 批命令、48 帧、109,220,352 个像素，无 AHB 错误或错色。原厂图形路径仍有错误，未改变生产桌面。见 [KGSL19-RAW] 和 [KGSL19-FINAL]。",
       "- **按用户要求保留音频候选 11。** 六个音频模块和加载参数保持不变，没有新增试音或录音。此前十轮分声道对照未见 0x0184。见 [TOP11-MANUAL]、[DAILY11-AUDIO] 和 [RC1-AUDIO]。",
       "- **相机 HAL 15 已安装，当前运行 HAL 14。** 实机六次通过算法确认的扫描中位耗时 1.097 秒。已修正首帧对比度异常和锁焦重复扫描，实拍结果待新服务加载后验证。基础包 56.5.1 已消除三处历史差异。见 [DAILY11-AF]、[DAILY11-CAM] 和 [DAILY11-BASE]。",
       "- 拼音兼容包 2 已安装，两个布局通过隐藏文本切换、延迟选词、直接字母和提交测试。实际屏幕输入待验。见 [DAILY11-PY]。",
       "- 启动记录已保存本次亮屏、桌面接管和图形错误摘要，最多保留八次。系统级失败服务为零，用户邮件账户检查失败和 GPU AHB 告警仍有记录。见 [DAILY11-BOOT]、[DAILY11-VERIFY] 和 [DAILY11]。",
       "- 主卡已注册 NR，第二卡槽为空。Wi-Fi 的 HTTP 与 HTTPS 往返通过。指纹服务具备普通用户访问条件，实际匹配尚未验收。选择 deep 后仍没有成功休眠记录，红外继续隔离。",
       "- [上次实施记录](marble-v9-parity-implementation-wave1.md)保留早期候选 4 和兼容包的历史结果。下方证据索引按时间区分各次检验。", "",
       "## 完善顺序", "",
       "| 阶段 | 工作 | 验收依据 |", "| --- | --- | --- |",
       "| P0 | 引导提示、启动记录、显示初始化、温控、内存压力、根卷和回退 | 正常启动到桌面，显示准备无失败，温度与内存状态有效，文件系统和槽位健康 |",
       "| P1 | 对焦速度、中文输入、实体按键和指纹准备，保持音频候选 11 | 按键有界面反馈，焦点有读回及清晰度确认，文本可提交 |",
       "| P2 | 指纹、PIN、手势、传感器、三镜头和媒体 | 硬件、界面和生命周期逐项通过 |",
       "| P3 | Wi-Fi、蜂窝、电话、短信、蓝牙、USB 与软件源 | 有真实对端或数据证据，测试后能恢复原状态 |",
       "| P4 | 深睡、定位、标签、配件和红外 | 实际环境下测试，红外先解决复位风险 |",
       "| P5 | 合并发布 | 载荷可追溯，可升级回退，完成组合重启和各项回归 |", "",
       "## 当前覆盖", ""]
counts = collections.Counter(row["status"] for row in rows)
out.extend(f"- {labels[key]} {n} 项" for key,n in counts.items())
out += ["", "## 功能对照与逐项验收", "",
        "历史同机记录、当前服务状态和本轮功能测试分开记录。只凭安装包、节点或服务可用，不能证明日常操作已经通过。", ""]
for domain in dict.fromkeys(r["domain"] for r in rows):
    out += [f"### {domain}", "", "| ID / 优先级 | 功能 | V9 证据范围 | 当前结论 | 下一步与验收 |", "| --- | --- | --- | --- | --- |"]
    for r in rows:
        if r["domain"] != domain: continue
        out.append(f"| {r['id']} · {r['priority']} | {r['feature']} | {r['v9_scope']} {refs(r['v9_evidence'])} | {r['status_label']} {refs(r['current_evidence'])} | {r['next_action']}。**验收：**{r['acceptance']}。 |")
    out.append("")
out += ["## 23 个旧适配包的当前承接", "", "这张表解释实现归属变化；包存在不表示行为通过。旧 GKI 模块和 .22 RPM 不直接移植到 7.2.8/.26。", "",
        "| V9 包 | 当前承接 / 差异 | 对应验收 |", "| --- | --- | --- |"]
for p in providers:
    out.append(f"| {p['v9_rpm']} | {p['current']} | {'、'.join(p['feature_ids'])} |")
out += ["", "## 需要实体条件的项目", "",
        "- 已知蓝牙配件/对端、TRS/TRRS 耳机、NFC 标签和红外接收端；第二 SIM 与 VPN 配置仅在用户愿意提供测试条件时使用。",
        "- 指纹/PIN 由用户操作，不采集模板/密码；定位需要窗边或室外，深睡需要允许 USB 断开及备用恢复。先前暂缓的深睡与定位安排继续保留。",
        "- 电话、短信、录音、每组出声、可能断开访问的操作，沿用用户此前逐轮确认要求；其它只读检查、源码修正、离线构建和可审阅候选持续推进。", "",
        "## 证据索引", ""]
for key, source in sources.items():
    out.append(f"- [{key}]：{md_link(source['title'], source['path'])}（{source['kind']}）。")
out.append("")
for key, source in sources.items():
    target = f"<{source['path']}>" if " " in source["path"] else source["path"]
    out.append(f"[{key}]: {target}")
doc = repo / "docs/marble-v9-parity-plan.md"
doc.write_text("\n".join(out) + "\n")
data = {"date": "2026-12-20", "scope": "historical-v9-to-current-mainline", "feature_count": len(rows),
        "domains": list(dict.fromkeys(r["domain"] for r in rows)), "initial_baseline": snapshot, "current_baseline": {**execution["dec18"], "rpm_count": execution["rpm_count"], "unique_package_names": execution["unique_package_names"], "ssu_feature_count": execution["live_phone_20261219"]["ssu_count"], "rc1_pending": ["mce-memory", "dsme-temperature", "mce-als", "mce-display", "camera-hal-15"], "new_process_hybris": [21,21], "current_rpm_fingerprint": execution["iteration_20261220"]["backlight"]["current"], "pending_service_watchers": execution["supervision_20261219"]["pending"], "qt_sensor_plugin": "5.6.3+git4-1.6.6.jolla.marble1", "original_lipstick_mapping": True, "current_boot_id": execution["latest_observed_boot_id"], "audio_candidate_installed":int(execution["audio_installed"].rsplit("-",1)[1]), "Sailfish":"5.3.0.26", "kernel":"7.2.8"},
        "execution": execution, "statuses": labels, "features": rows, "providers": providers, "sources": sources}
active=execution["observed_20261220"]["ordinary_boot"]
data["current_baseline"].update(camera_hal_running=15, camera_activation_pending=False,
    rc1_pending=[], original_lipstick_mapping=False, pending_service_watchers=0,
    ordinary_reboots_after_audio11=1, boot_history_crossboot_verified=True,
    hadk2_booted=False, runtime_pressure=active["pressure"], surface_temperature_valid=False,
    boot_checks_passed=active["startup_pass"], boot_checks_pending=active["pending"],
    pinyin_compat_candidate=4, keyboard_production_upgrade=False)
(here / "plan.json").write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
print(f"v9_parity_plan=ready|features={len(rows)}|domains={len(data['domains'])}|legacy_packages={len(providers)}|evidence_sources={len(sources)}")
