#!/usr/bin/env python3
"""Publish a separate evidence snapshot. Earlier audits remain immutable."""
from pathlib import Path
import collections,csv,json,os,sys
if not __debug__:sys.exit('assertions required')
here=Path(__file__).resolve().parent
d=Path(sys.argv[1]).resolve()
prior=d.parent/'adaptation-rc1-20261218'
data=json.loads((prior/'matrix.json').read_text())
facts=json.loads((d/'verified.json').read_text())
assert facts['release_accepted'] is False and facts['physical']['boot']==data['boot']
assert facts['boot']['boots']==2 and facts['physical']['hybris_isolated']==[21,21]
a=data['areas'];h=data['hadk'];p=data['project']
features=list(csv.DictReader((here.parents[1]/'parity/features.tsv').open(),delimiter='\t'))
assert len(h)==len({e['line'] for e in h})==25 and len(p)==len(features)==80 and len(a)==19
assert {e['id'] for e in features}=={e['id'] for e in p} and len({e['domain'] for e in features})==18
for row in h+p:
    row['evidence']=os.path.relpath((prior/row['evidence']).resolve(),d)
    assert (d/row['evidence']).is_file(),row['evidence']
rescue=json.loads((d.parent/'rescue-20261219/verified.json').read_text())
pulse=json.loads((d.parent/'heartbeat-20261219/verified.json').read_text())
assert rescue['scenarios']==12 and rescue['ordinary_systemd']['handoffs']==2 and not rescue['physical_usb_test']
assert not pulse['suspend_occurred'] and not pulse['hadk_82_accepted'] and pulse['active_deliveries']==4
assert data['boot']==rescue['existing_phone_boot']==pulse['trials'][0]['boot']==pulse['trials'][1]['boot']
data['usb_rescue_lab']={k:rescue[k] for k in ('scenarios','rebindings','physical_usb_test','production_rollback_accepted')}
data['iphb_confirmed_scope']=pulse['status']
changes={
'82':('部分','真机两轮普通用户收到 4 次主动通知和 2 次被动通知，取消后无残留。屏幕关闭，系统未挂起，仍须验证真正的定时唤醒。','../heartbeat-20261219/RESULT.md'),
'USB-02':('部分','原系统 usb-moded 和 SSH 在用。QEMU 12 个错误场景通过 CDC-ECM 获取地址、执行命令和交互终端。真机救援未触发。','../rescue-20261219/RESULT.md'),
'BOOT-02':('历史','曾完成旧内核正常重启。本轮只在虚拟控制器通过两次 configfs 重绑，soft_connect 出现 -71。真机未重启、关机或拔插。','../rescue-20261219/RESULT.md'),
'UX-07':('部分','普通用户已通过 IPHB 短通知、合并与取消对照。未设闹钟，未触发实体提醒、提示音或振动。','../heartbeat-20261219/RESULT.md'),
'39':('异常','手机隔离 DSME 读到电池 30 °C、CPU 39 °C，屏蔽单一 CPU 测点返回无效。生产 DSME 三项仍为 -9999。','monitor/RESULT.md'),
'48':('异常','0.1-2 已安装。手机隔离进程和 QEMU 均能注册两个 PSI 监听器。当前 MCE 尚未加载，压力等级仍为 unknown。','monitor/verified.json'),
'55':('异常','本次仍无 watchdog 实例，保留对 SCM 与 Gunyah 探测的研究。未启动或测试硬件看门狗。','post-after.log'),
'78':('异常','真机缺唤醒锁和自动休眠接口。hadk2 在 QEMU 识别 MCE，能正确持有和释放唤醒锁。真实挂起与唤醒未验。','../kernel-power-20261219/RESULT.md'),
'98':('异常','光感修正随整合包安装复验通过，当前服务仍未加载。待亮暗变化与屏幕策略联测。','post-next-start.log'),
'103':('待定','原厂 Marble DTBO 有 PM8350C 三色灯通道，与 4 个参考设计相同，不能确定实物焊接。当前仅见闪光灯。','factory-led.json'),
'116':('部分','A 槽前缀、B 槽三个整分区与 GPT 主备校验通过。救援修正版两次进入 systemd 且 12 种故障进入救援。仍缺真机启动和恢复。','../rescue-20261219/RESULT.md'),
'122':('异常','对照前有 178 条 KGSL AHB 报错，控制试验后保留 239 条。Mesa 候选实测无新增，生产图形路径仍能复现。ADC 未上机。','../graphics-handoff-20261219/RESULT.md'),
'DISPLAY-01':('部分','原厂 EGL 离屏绘制仍报 AHB。独立 Mesa 修正版两轮 154 批提交无 AHB 错误，48 帧核对通过。待真机桌面合成及卡片生命周期。','../graphics-handoff-20261219/RESULT.md'),
'DISPLAY-03':('部分','五个缩放、挖孔、圆角、图标与镜头设置和现用系统一致，清洁安装和升级都已核对。待真实界面验收。','display.log'),
'DISPLAY-04':('部分','私有 Qt Quick 16 帧预乘透明度通过。未做真实桌面卡片和应用前后台恢复。','../graphics-handoff-20261219/reproducible.json'),
'BOOT-04':('部分','本次启动记录 82/82 次亮屏，现有内核日志从开机 8.35 秒开始。新判据拒绝陈旧编号、日志截断、GPU 故障和未激活服务。','boot-readiness.json'),
'BOOT-01':('部分','现用手机有旧内核桌面记录。新内核仅在 QEMU 用候选 initramfs 启动到专用 systemd 目标两次。','../boot-candidate-20261219/RESULT.md'),
'BOOT-03':('部分','只读核对 boot_a 已用前缀和 B 槽 3 个保留分区。新启动包尚未进行实机引导、USB 救援和回退。','../rescue-20261219/slots02.log'),
'STORAGE-01':('部分','合成 SCSI 4 KiB 盘用 sda33 激活 sailfish-root 并交给系统，错误分区名被拒绝。未实测用户卷持久化。','../boot-candidate-20261219/revision2/r3/summary.json'),
'FP-01':('部分','指纹后台和普通用户空闲查询通过，未录入、读取或匹配。离线安装还需处理 system 身份的可见范围。','post-probe-fingerprint-readiness.log'),
'RELEASE-01':('异常','整合候选覆盖独立内核、40 个板级包及 libhybris。手机仍用旧包与 1,353 个无归属基础模块，旧差异未迁移。','monitor/refreshed.log'),
'RELEASE-02':('部分','31 个仓库依赖已比对发行元数据，仍缺历史签名密钥，开发者模式包头不同。商店和正式在线升级未验。','lab5-prepare/signatures'),
'RELEASE-03':('部分','47 包升级在私有系统根执行脚本并回退。手机仅模拟与临时根验证。组合启动、断电恢复和生产根回退未通过验收。','RESULT.md')}
roll=json.loads((d.parent/'release-staging-20261220/retained/usb-lab-20261219-rollback/repeated.json').read_text())
usb=json.loads((d.parent/'mtp-20261219/verified.json').read_text())
assert roll['committed_rollback_count']==4 and not roll['physical']
assert usb['boot']==data['boot'] and usb['isolated_phone_runs']==2 and not usb['mode_switched']
data['recovery_repetitions']=roll
data['usb_mode_lists']=usb
vol='../usb-archive-20261220/RESULT.md'
mt='../mtp-20261219/RESULT.md'
changes.update({
'64':('部分','真机 UDC 为 configured，当前和目标均为仅充电，LUN 无后端文件。未进行拔插与充电类型切换。',mt),
'69':('部分','已核对 Buteo、ffs.mtp 和空闲时 FunctionFS 未挂载。真机隔离进程仍列出 MTP，未做当前版本线缆往返和锁屏拒绝验证。',mt),
'116':('部分','A 槽前缀、B 槽保留分区和 GPT 已核对。两张虚拟盘从卷名切换间隙和模块索引损坏各恢复一次。未在实体机启动或回退。',vol),
'125':('部分','当前 adbd 未运行。生产配置含两项开发者模式。手机独立进程去重有效，未验证实体切换、Android 和官方服务完整交接。',mt),
'BOOT-01':('部分','实机仍运行原内核。新候选两张虚拟盘完成 8 次升级与恢复相关系统交接，均为专用目标，未启动实体桌面。',vol),
'BOOT-03':('部分','实机 A/B 状态只读核对。虚拟救援保护 sda33 和直接映射卷，四次恢复成功。未切换实体槽位或执行真实断电试验。',vol),
'STORAGE-01':('部分','QEMU 多卷升级后实际根映射为 dm-2。两块测试盘的 64 MiB 用户卷各 8 次摘要一致。未验证实际用户写入、配额和持久化。',vol),
'USB-01':('部分','真机 USB 仍为仅充电，Buteo 未运行。新包仅验证模式查询，需重新验证实际传输、清理、权限和锁屏。',mt),
'USB-02':('部分','生产仍有两项同名开发者模式。手机临时根两轮依次列出 2、1、2 项，795 份包记录恢复。未激活新服务或切换真实网络。',mt),
'RELEASE-03':('部分','47 包独立事务已回退。两张 QEMU 盘各完成两种卷故障恢复和旧根再启动。未验证真实断电、生产根升级及回退。',vol)})
for code,source in [('INPUT-04','78'),('SENSOR-03','98')]:
    changes[code]=changes[source]
changes['INPUT-04']=('异常','本机缺自动休眠接口。IPHB 在不挂起时可正常发送与取消通知，仍需真实 deep、RTC、输入与恢复实测。','../heartbeat-20261219/RESULT.md')
changes['POWER-04']=('异常','私有 DSME 的 CPU 和电池温度能对齐，生产服务尚未加载。表面温度、调频和热控闭环待验。','monitor/RESULT.md')
changes['STORAGE-02']=('部分','手机隔离 MCE 能读取 11241232 KiB 和正常压力等级。待生产激活、资源回收、About 页面复验。','monitor/nine.log')
changes['POWER-05']=('部分','真机息屏时 Iris 已空闲，未完成整机挂起与空闲功耗测量。MCE 唤醒锁和定时释放仅通过 QEMU。','post-current.log')
sleep='../sleep-20261219/RESULT.md'
data['system_probes']={}
for name,path in [('sleep','sleep-20261219/verified.json'),('timing','sleep-20261219/timing.json'),
                  ('quota','quota-20261219/verified.json'),('filesystems','filesystems-20261219/verified.json'),
                  ('usb_boundary','mtp-20261219/boundary.json')]:
    proof=json.loads((d.parent/path).read_text())
    if 'boot' in proof:assert proof['boot']==data['boot']
    data['system_probes'][name]=path
changes.update({
'78':('异常','实机选择 deep，8 个 CPU 空闲状态可见，挂起计数仍为 0，缺 3 个电源接口。hadk2 仅在 QEMU 通过 s2idle、唤醒锁和自动挂起。',sleep),
'82':('部分','真机清醒时 IPHB 交付有效，当前没有 EPOLLWAKEUP。虚拟机实测 RTC 中断、DSME 通知、MCE 接手和释放，实际 PM8xxx 唤醒仍待验。',sleep),
'125':('部分','两次核查 Android 命名空间和 225 份启动文件。当前 Android 看不到宿主 UDC 绑定路径，sysfs 只读。保留高通 USB 规则，需覆盖启动及拔插。',mt),
'135':('部分','手机原内核缺 CIFS。hadk2 在虚拟机完成 7 个文件系统读写、NFS 4.1 及 SMB 3.1.1 回环挂载和清理。未在实体机测试。','../filesystems-20261219/RESULT.md'),
'STORAGE-01':('部分','真机根、home 和 2 轮匿名文件计费回收通过，当前用户没有硬上限。QEMU 两轮上限拒写及持久化通过。真机跨重启未验。','../quota-20261219/RESULT.md'),
'INPUT-04':('异常','实机原内核缺 3 个电源接口。QEMU 中两版候选可自动挂起并按时钟恢复。真实深睡、RTC、中断源、实体按键及持续待机未验证。',sleep),
'POWER-05':('部分','虚拟机核对 DSME 与 MCE 交接。整秒修正可能增加清醒时间，未实测真实待机功耗。',sleep)})
proof_paths={'empty9':'empty-image-20261219/verified.json',
    'empty9_issues':'empty-image-20261219/deltas.json',
    'empty9_ram':'empty-image-20261219/archive.json',
    'empty9_activation':'empty-image-20261219/activation.json',
    'empty9_layout':'empty-image-20261219/mounts.json',
    'trial9_usb':'paired-trial-20261219/usb.json',
    'trial9_runtime':'paired-trial-20261219/runtime.json',
    'trial9_phone':'paired-trial-20261219/verified.json',
    'trial9_pair':'paired-trial-20261219/archive.json',
    'trial9_reverse':'paired-trial-20261219/reconstructed.json',
    'trial9_rpm':'paired-trial-20261219/db.json',
    'trial9_install':'paired-trial-20261219/clean.json',
    'trial9_layout':'paired-trial-20261219/profile.json',
    'init_runtime':'init-runtime-20261219/verified.json',
    'init_runtime_rpm':'init-runtime-20261219/verified-joint.json',
    'init_runtime_units':'init-runtime-20261219/verified-unit.json',
    'thermal_heartbeat':'power-session-20261219/verified.json',
    'thermal_pair':'power-session-20261219/verified-joint.json',
    'thermal_staged':'power-session-20261219/installed.json',
    'csd_profile':'csd-20261219/verified.json',
    'gallery_index':'gallery-20261219/verified.json',
    'display_rates':'display-rates-20261219/verified.json',
    'wayland_client':'graphics-client-20261219/verified.json',
    'calculator':'graphics-client-20261219/verified-calc.json','calc_picture':'graphics-client-20261219/picture.json',
    'early_reverse':'early-log-20261219/reverse.json',
    'early_kernel':'early-log-20261219/verified.json',
    'display_timeline':'early-log-20261219/timeline.json',
    'held_layout':'confirmation-20261219/held-layout.json',
    'confirmation':'confirmation-20261219/verified.json',
    'init_progress':'init-delivery-20261219/verified-progress.json',
    'init_package':'init-delivery-20261219/verified.json',
    'init_joint':'init-delivery-20261219/verified-joint.json',
    'android_owners':'init-handoff-20261219/verified-roles.json',
    'watchdog':'watchdog-20261219/verified.json',
    'watchdog_hardware':'watchdog-20261219/hardware.json',
    'android_dispatch':'init-handoff-20261219/verified.json',
    'private_ihealth':'init-handoff-20261219/verified-health.json',
    'android_init':'android-init-20261219/verified.json',
    'android_health':'android-init-20261219/health-checks.json',
    'binder_light':'sensor-events-20261219/verified-binder.json',
    'light_channel':'sensor-events-20261219/verified.json',
    'light_policy':'sensor-events-20261219/verified-policy.json',
    'light_joint':'sensor-events-20261219/verified-joint.json',
    'monitor_lifecycle':'monitor-lifecycle-20261219/verified.json',
    'adc_channels':'monitor-lifecycle-20261219/adc.json','adc_transport':'monitor-lifecycle-20261219/board-verified.json',
    'usb_type_c':'usb-supply-20261219/verified.json','charge':'charge-20261219/verified.json','assembly48':'combined-20261219/verified.json','package_trust':'signatures-20261219/complete.json',
    'kernel_reproduction':'clean-kernel-20261219/verified.json','empty_root':'standalone-20261219/receipts.json',
    'defaults':'standalone-20261219/defaults.json',
    'trial_layout':'standalone-20261219/test-layout.json','wake_path':'standalone-20261219/wake.json'}
proofs={k:json.loads((d.parent/ref).read_text()) for k,ref in proof_paths.items()}
assert proofs['assembly48']['new_set']==48 and not proofs['assembly48']['physical_changes']
assert proofs['package_trust']['totals']['combined']['same_headers']==742
assert proofs['empty_root']['handset']['boot']==proofs['wake_path']['boot']==data['boot']
assert proofs['wake_path']['hash_checks']==8 and not proofs['wake_path']['physical_wake_proven']
assert not proofs['empty_root']['graphical_boot'] and not proofs['trial_layout']['full_root_tested']
assert proofs['trial_layout']['exceptions_rolled_back']==35 and proofs['trial_layout']['rollbacks']==2
assert not proofs['kernel_reproduction']['full_rebuild_verified']
data['assembly_records']=proof_paths
assert proofs['charge']['boot']==data['boot'] and not proofs['charge']['actual_charging_boot']
charge='../charge-20261219/RESULT.md'
wakeup='../standalone-20261219/wake.json'
changes.update({
'64':('部分','实机供电在线。UDC 由 configured 变为 default，仍绑定控制器，当前和目标均为 undefined。变化时间与原因不明。',charge),
'69':('部分','已核对 USB 模式列表修正。最近实机 UDC 未进入 configured，存储后端为空，MTP 未运行。传输和锁屏拒绝未验。',charge),
'118':('部分','MCE 接管唤醒，Goodix 允许唤醒，手势 4 对应亮屏，配置比例为 10。未实测单击、双击、遮挡或深睡唤醒。',wakeup),
'129':('部分','Goodix event2 上报能力含多点槽位、位置和跟踪编号。保持息屏只读，按住屏幕、亮灭和多点事件仍待验证。','../standalone-20261219/marble-wake-20261219-052101.log'),
'131':('未验证','已有脚本分支的 16 例离线验证。真机仍处于 USER，缺关机插线的引导参数、充电界面及闹钟证据。',charge),
'POWER-01':('部分','MCE 与内核均报告外接供电和电量 100%。没有电量变化或图标更新的动态证据。',charge),
'POWER-02':('部分','供电在线时 USB 数据控制器仍可能处于 default。未观察实体拔插，没有充电曲线。',charge),
'POWER-03':('未验','原启动候选未传入充电目标。测试脚本识别显式参数并暂时屏蔽 SSH 和普通完成通知。缺实机关机充电、恢复与访问控制证据。',charge),
'USB-01':('部分','早期为仅充电，后两次读到 undefined，未见 FunctionFS 挂载，未运行 MTP。传输及锁屏策略仍待实测。',charge),
'USB-03':('未验','同一手机启动内观察到 USB 从 configured 变成 default，供电仍在线且守护进程未重启。没有受控拔插和重连证据。',charge),
'UX-01':('部分','Sailjail 基础配置与上游包加一条封面环境设置和空行的摘要一致。应用前台及生命周期待逐个验证。','../standalone-20261219/defaults.json')})
empty='../standalone-20261219/RESULT.md'
changes.update({
'72':('通过','原手机的 SSU 型号、品牌、跟踪值、flavour 和 domain 一致。系统版本 5.3.0.26，跟踪值 latest。空根配置还未运行。','../standalone-20261219/device.log'),
'INPUT-03':('部分','手机 MCE 实际程序与候选相同，双击插件和 10 倍坐标配置存在，Goodix 允许唤醒。模式 1 始终启用。手指、遮挡与深睡唤醒未测。','../standalone-20261219/wake.json'),
'EXTRA-04':('隔离','红外服务按条件跳过，未见 ir_spi 模块或 /dev/lirc0。核对了黑名单与服务隔离配置。未发射、未验收。',empty),
'FP-01':('部分','手机普通用户可访问后台。安装期间临时映射身份，消除 3 条账号缺失告警，目录属主在全局校验仍有差异。未录入或匹配。',empty),
'BOOT-01':('部分','整合根完成虚拟系统交接。手机原版挂载 Android 后进入 HWC2。补充的配置仅在测试目录验证。空根尚未启动，hadk2 未上机。',empty),
'RELEASE-01':('异常','空根 794 个 RPM 与 2 个公钥记录安装两次一致，40 行差异已按 39 条路径分类，文件能力和首次启动仍需核对。生产系统 1,353 个基础模块无归属，设备配置使用恢复版。',empty),
'RELEASE-02':('部分','4 个仓库签名和 742 个包已核对，741 个包头与手机相同。旧单包公钥、OBS 和本地签名、商店及 OTA 仍有缺口。','../signatures-20261219/RESULT.md'),
'RELEASE-03':('部分','48 包独立事务两次新装，一次升级，卸载和降级均回退。虚拟机交接 2 次。内核标识有差异，缺新根启动、实机升级及断电回退。','../combined-20261219/RESULT.md')})
tc=proofs['usb_type_c']
assert tc['boot']==data['boot'] and tc['private_transaction_runs']==2 and tc['test_cases']==23
assert tc['mobile_integration']['upgrade']==48 and not tc['activated'] and not tc['physical_replug']
tc_ref='../usb-supply-20261219/RESULT.md'
changes.update({
'64':('部分','真机 UCSI 在线，实际类型 C，受电且数据角色为 host。隔离原程序误判断开，修正版识别供电。现有生产服务仍为 undefined，实体拔插和枚举未验。',tc_ref),
'69':('部分','实机控制器仍为 default，MTP 没有运行。修正后保留 MTP 项和原总线策略。仍须验证实体数据、锁屏和清理。',tc_ref),
'POWER-02':('部分','UCSI 与高通电源均在线，分别报告 C 和 SDP。原程序未处理 C 的问题已复现，候选在隔离进程判定供电。仍缺充电曲线及插拔。',tc_ref),
'USB-01':('部分','生产模式为 undefined。隔离测试保留 MTP，非数据角色回到供电策略。未切换真实模式或测试真实传输。',tc_ref),
'USB-02':('部分','两个手机临时根均将重复开发者项从 2 减至 1，回退后恢复原清单。生产服务仍用旧版。未验网卡、授权和实际重连。',tc_ref),
'USB-03':('未验','同一启动内曾由 configured 变为 default。手机隔离进程两轮各 23 例，包括 6 例延时复查。没有实际重新枚举或拔插验证。',tc_ref),
'RELEASE-03':('部分','第 4 版 48 包在手机临时根完成升级与回退，未运行脚本。第 3 版整合根通过虚拟机交接。新内核实机启动、回退和逐字节复现未通过。',tc_ref)})
light=proofs['light_policy']
joint=proofs['light_joint']
assert light['boot']==joint['boot']==proofs['light_channel']['boot']==data['boot']
assert light['observation_points']==252 and light['private_rpm_upgrades_and_downgrades']==3
assert joint['revision']==6 and joint['assembly']['restored']==[795,754] and joint['assembly']['upgraded']==48
assert not light['hadk98'] and not joint['post']['production_activated'] and not joint['real_rollback']
policy='../sensor-events-20261219/POLICY.md'
changes.update({
'98':('异常','隔离 MCE 的空快照输出由 5 恢复到 55，真实零照度输出仍为 5。生产服务在亮屏、变暗、熄屏的 7 份快照中时间戳均为 0。',policy),
'118':('部分','新 MCE 通过 12 个双击缩放算法对照，错误配置拒绝升级。原服务仍启用 Goodix 手势 4。实体唤醒、遮挡、深睡和单击误触未验。',policy),
'DISPLAY-02':('部分','观测到实际背光 859、84、0，对应亮屏、变暗和熄屏。缺光照因果证据，未验 60/120 Hz 切换和十轮亮灭。',policy),
'INPUT-03':('部分','保留 10 倍触控缩放补丁。12 个内存事件用例通过，未注入实体事件。待 Goodix 实物唤醒、遮挡及误触回归。',policy),
'SENSOR-03':('异常','两次真实 0 lux 和模拟明暗序列在私有亮度策略中有效。现用自动亮度已开，仍无有效光感快照。待 Binder、实体亮暗、距离及唤醒验证。',policy),
'SENSOR-04':('部分','SSC 读取器取得真实样本并关闭。两个 Qt 接口与私有 MCE 已分别核对。现用 HAL 仍需验证按需转发和待机恢复。',policy),
'RELEASE-03':('部分','第 6 版 48 包在临时根回退至 795 和 754 条记录，整组未自动运行脚本。两次打包一致，未验证新内核实机启动、掉电恢复或整机回退。',policy)})
binding=proofs['binder_light']
assert binding['boot']==data['boot'] and binding['handle']==51 and binding['hardware_events']==10
assert not binding['hadk98'] and not binding['full_service_activated']
evidence='../als-binder-20261219/RESULT.md'
changes.update({
'98':('异常','实机 10 个带时间戳的 Binder 零照度样本抵达通道，原版全部跳过发送。私有通道与 Qt、MCE 两轮联合对照通过，生产服务与实物亮暗未验。',evidence),
'SENSOR-03':('异常','原版首零值在通道比较时丢失。真实样本转发到隔离环境后，RPM 私有 Qt 插件与 MCE 正确处理。生产激活、亮暗、距离及唤醒未验。',evidence),
'SENSOR-04':('部分','普通用户临时请求光感，句柄 51 的启停、时间转换和释放有实机证据。默认息屏时未激活。待非零照度、系统正常唤醒及休眠恢复。',evidence)})
lifecycle=proofs['monitor_lifecycle']
assert lifecycle['boot']==data['boot'] and lifecycle['observed_signals']==22 and not lifecycle['production_activated']
assert proofs['adc_channels']['new_iio_inputs']==8 and proofs['adc_transport']['dt']==proofs['adc_channels']['candidate_board_sha256']
sensors='../monitor-lifecycle-20261219/RESULT.md'
changes.update({
'39':('异常','私有 DSME 两轮都能在真实测点延迟出现后读到电池 34 °C、CPU 40 °C，重复标签被拒绝。现有服务三项仍为 -9999，表面温度未确认。',sensors),
'48':('异常','真机私有 MCE 以模拟内存输入产生 22 条通知，与查询顺序一致。另有真实 PSI 监听器记录。生产仍为 unknown，系统回收未实测。',sensors),
'116':('部分','原版实机分区已核对，虚拟卷回退有记录。12 路 ADC 观测候选两次生成相同，旧加载器与新 FIT 错配被拒。未上机。',sensors),
'122':('异常','当前驱动模块已加载，但 ADC7 通道为 0，平台未绑定。新候选离线验证 12 个输入。现用图形路径 AHB 告警与实体开关机回归仍待解决。',sensors),
'POWER-04':('异常','电池与 CPU 晚到及重复测点在隔离环境验证，表面位置和转换未标定。新增 8 路观测输入，未改变或实测温控和调频策略。',sensors),
'STORAGE-02':('部分','两个隔离回合验证 MCE 的警告、临界、无效和恢复，未制造真实压力。待实际生产内存回收和容量页面。',sensors)})
android=proofs['android_init']
health=proofs['android_health']['measured']
assert android['boot']==health['boot']==data['boot'] and not health['ready']
assert not android['changed_running_container'] and not android['automatic_boot_approved']
assert android['after']['events']==12 and health['boot_errors']==14 and android['points_per_trial']==7
rules='../android-init-20261219/RESULT.md'
changes.update({
'116':('部分','保留 A、B 槽与早期救援证据。供体 bootctl 正在等待 IBootControl。容器候选排除自动标记槽位，仅在文件副本上验证回退。',rules),
'122':('异常','Boot HAL 约每秒重启，IPACM 同样反复启动。普通启动检查已能拒绝这类结果。原有 GPU AHB 与 ADC 告警仍需真机复验。',rules),
'BOOT-01':('异常','现有桌面可用，Android 却停在 post-fs-data 的同步命令。修正版挂载验证通过，仍需审查后续服务及验证完整启动。',rules),
'BOOT-04':('部分','七份输入联合核对。宿主报告成功但容器四项失败，早期日志覆盖和 AHB 告警也未通过。', 'boot-readiness-android.json'),
'POWER-05':('部分','息屏时实测启动控制和健康服务在约一秒间隔重试。真实待机功耗与修正后的改善仍未测量。',rules),
'CELL-03':('部分','主线 IPA 已绑定且 rmnet_ipa0 存在，容器 IPACM 重启。已附着，蜂窝独立流量与恢复未验。',rules),
'GNSS-01':('部分','GNSS 进程反复等待 Android IHealth 2.1。未发起新定位请求，按需退出、实际耗电和室外定位仍待验。',rules)})
owners=proofs['android_owners'];power_source=proofs['private_ihealth']
assert owners['boot']==power_source['boot']==proofs['android_dispatch']['boot']==data['boot']
assert owners['matching_actions']==[18,12,8] and not owners['installation_tested']
assert power_source['successful_health_queries']==12 and not power_source['production_activated']
handoff='../init-handoff-20261219/RESULT.md'
changes.update({
'116':('部分','容器候选排除自动槽位标记与恢复脚本。217 份输入已核对。仅文件副本回退，不含实体槽位切换和新内核启动。',handoff),
'122':('异常','当前 Boot HAL 与 IPACM 仍在重启。新规则仅验证选择器、私有服务和挂载，原有 GPU AHB 与 ADC 告警仍需实测。',handoff),
'BOOT-01':('异常','Android 仍卡在启动等待。第 3 版针对后续服务组、管理器恢复和移动数据归属，在两个临时目录各回退 41 份文件。未执行新 init。',handoff),
'POWER-01':('部分','主线电池输入在独立 IHealth 2.1 环境中经 12 次查询核对。实际服务、充放电变化和桌面图标待验。',handoff),
'POWER-05':('部分','隔离服务注册后两次调用均无新启动请求。真实手机仍有重复启动，待实测挂起、唤醒和功耗。',handoff),
'CELL-03':('部分','实测已有两路 QCRIL 和 netmgrd 进程。候选限制重复的属性启动，需测 APN、独立蜂窝流量、IPv4 和 IPv6。',handoff),
'GNSS-01':('部分','原厂 Health 2.1 在私有 Binder 上可注册并读数，实际健康服务未启动。GNSS 的等待解除、按需定位和退出均未验。',handoff)})
receipt=proofs['init_package']
delivery=proofs['init_joint']
assert receipt['boot']==delivery['boot']==data['boot']
assert receipt['sha256']==delivery['policy_sha256'] and receipt['files_assembled']==41
assert delivery['assembly']['packages']==49 and delivery['assembly']['restored']==[795,754]
assert not delivery['android_policy_active'] and not delivery['release_accepted']
wd=proofs['watchdog']
assert wd['boot']==data['boot'] and not wd['release_accepted']
assert wd['registered_devices']==0 and wd['dsme_watchdogs']==0 and wd['candidate_cycles']==768
assert wd['model_passes']==4 and wd['candidate_pings']==1560
assert proofs['watchdog_hardware']['boot']==wd['boot'] and not proofs['watchdog_hardware']['hardware_pass']
watchdog='../watchdog-20261219/RESULT.md'
changes.update({'55':('异常','历史 Lineage 两次初始化成功，主线当前没有看门狗设备，DSME 未持有描述符。768 个模拟恢复周期无漏喂。未验证候选内核启动、实际喂狗和受控复位。',watchdog)})
progress=proofs['init_progress']
assert progress['boot']==data['boot'] and not progress['android_ready']
assert progress['total_waits_per_interface']==29 and len(progress['pending'])==6
delivered='../init-delivery-20261219/RESULT.md'
changes.update({
'116':('部分','候选排除自动确认槽位和恢复脚本。手机临时根已核对 RPM 和配置回退。未验证实机引导、新内核或实体 A/B 分区恢复。',delivered),
'122':('异常','Boot HAL 与 IPACM 仍在重试，Health 无进程。启动规则已打包，实际容器未加载。图形 AHB、ADC 及完整内核日志仍须实机复验。',delivered),
'BOOT-01':('异常','217 个输入已核对，规则包可生成 41 份候选。实际容器两轮仍在同步等待，8 次观察均见固件阶段未完成。未执行新 init。',delivered),
'BOOT-04':('部分','已修正漏报等待脚本的问题。两轮确认容器六项未通过，实际启动仍缺完整早期日志，AHB 告警未解决。','boot-readiness-progress.json'),
'BOOT-03':('部分','保留双槽和救援记录。临时根的包降级、文件撤销已验证，不含真实 B 槽切换、设备启动和分区回退。',delivered),
'RELEASE-01':('异常','42 个板级包、内核和 6 个 libhybris 包完成临时根联合检查。空根原有 40 行文件差异和现用系统 1,353 份无归属基础模块仍未解决。',delivered),
'RELEASE-03':('部分','第 7 版 49 包升级和基础根安装后各 798 条记录，回退至 795 和 754 条。未运行整组脚本，仍缺新内核启动、掉电和整机回退。',delivered)})
confirmed=proofs['confirmation']
assert confirmed['boot']==proofs['held_layout']['source_boot']==data['boot']
assert not confirmed['automatic_confirmation_approved'] and not confirmed['physical_rollback']
assert confirmed['layout_interruptions']==34 and confirmed['existing_service']['result']=='already-successful'
assert confirmed['android_post_data_pid']==progress['post_data_pid']
hold='../confirmation-20261219/RESULT.md'
changes.update({
'116':('部分','现有服务在约 50.6 秒报告 A 槽早已成功，Android 同时仍有进程等待。试验根的禁止条件在实际库内求值为假，未验物理切换、确认或断电恢复。',hold),
'BOOT-03':('部分','现有服务只依赖图形目标和会话。试验根已核对新装与升级时的保护，34 步文件中断均恢复。备用槽、实体恢复及下一次真实启动仍待验。',hold)})
logtrial=proofs['early_kernel'];screenlog=proofs['display_timeline']
assert logtrial['boot']==screenlog['boot']==data['boot']
assert proofs['early_reverse']['input_boot']==logtrial['boot_pair']['boot']
assert proofs['early_reverse']['restored_boot']==proofs['adc_transport']['boot']
assert proofs['early_reverse']['byte_identical'] and not proofs['early_reverse']['physical_rollback']
assert not logtrial['real_early_coverage'] and logtrial['boot_pair']['copies']==2
assert screenlog['prior_retained']==239 and screenlog['new_records']==43 and not screenlog['attributed_to_process']
recent='../early-log-20261219/RESULT.md'
changes.update({
'122':('异常','本次开机内核日志从 8.350173 秒起，已有 282 条 KGSL AHB 记录。新版早期摘要还未随设备启动。Android 服务重试及 ADC 异常待复验。',recent),
'131':('未验证','充电模式的 5 项临时屏蔽在两轮手机副本保留，普通模式没有屏蔽。充电分支进入新的离线引导候选，未实测关机插线或闹钟。',recent),
'BOOT-04':('部分','三次保留日志均缺开机前约 8 秒。三阶段采集器在当前手机上只通过晚期读取，5 组补采均被拒绝。等待真实新启动和早期连续记录。',recent),
'DISPLAY-01':('部分','私有 Mesa 环境中 154 批提交和 48 帧验证通过。原厂桌面仍在运行，较后一次图形复核又出现 43 条 AHB 记录，进程归属待查。',recent),
'DISPLAY-02':('部分','9 个完整的 MCE 亮灭屏区间中，5 个有新增 AHB 记录，4 个未记录。无直接因果证据，实际刷新率、光照和系统恢复仍未通过。',recent)})
client=proofs['wayland_client'];calc=proofs['calculator']
assert calc['boot']==client['boot']==data['boot']
assert client['actual_wayland_connections']==9 and client['actual_surface_commits']==0 and client['compositor_version']==3
assert client['private_v3_frames']==48 and client['live_fbo_pixels']==10617090 and not client['shell_replaced']
assert calc['verified_processes']==11 and calc['private_focus_returns']==6 and calc['ahb']==client['ahb']==0
assert not calc['real_switcher_tested'] and calc['production_state']['retained_ahb']==screenlog['retained']
client_report='../graphics-client-20261219/RESULT.md'
changes.update({
'DISPLAY-01':('部分','9 次实际 Lipstick 连接，19 个未附着缓冲区。应用侧 Mesa 离屏读回通过，私有第 3 版协议对照 48 帧，未测实际合成及实体扫描输出。',client_report),
'DISPLAY-02':('部分','实际 Wayland 输出报告 1080×2400、120 Hz、缩放 1。没有切换刷新率。此前 9 次亮灭屏中 5 次出现 AHB 记录，尚未定位来源。',client_report),
'DISPLAY-04':('部分','原版计算器产生 456×730 半透明卡片，6 次键盘焦点往返后结果保留，运行进程未替换。未验真实 Lipstick 前后台和任务切换。',client_report),
'UX-01':('部分','原版计算器在私有显示服务中完成两组加法、两个数字对照和输入恢复。未通过正常 Sailjail 或桌面启动，其他应用仍需分别验收。',client_report)})
rates=proofs['display_rates']
assert rates['boot']==data['boot'] and rates['history_boots']==11
assert rates['model_round_trips']==256 and rates['model_recoveries']==456
assert not rates['installed'] and not rates['physical_switch'] and not rates['release_accepted']
changes['DISPLAY-02']=('部分','现用连接器只列出一个模式。早期主线 11 次面板同步信号符合约 120 Hz。双模式补丁在手机内存中完成 256 次模拟往返，未实测 60 Hz、亮度和切换。','../display-rates-20261219/RESULT.md')
gallery=proofs['gallery_index']
assert gallery['boot']==data['boot'] and not gallery['release_accepted']
assert [item['missing_response'] for item in gallery['cases']]==['Ready','Failed','Failed','Ready']
assert gallery['model_snapshots']==32 and gallery['post']['audio']==11 and not gallery['app_window']
changes['MEDIA-03']=('部分','实机隔离原版图库模型完成 32 个稳定状态和 36 次索引查询，核对 16 张缩略图。独立 RPM 两次拒绝失效路径并完成撤销，生产仍用原版。正常启动、窗口贴图和权限未验。','../gallery-20261219/RESULT.md')
csd=proofs['csd_profile']
assert csd['boot']==data['boot'] and not csd['launched'] and csd['removed_one_at_a_time']==44
assert csd['official_catalog']==61 and csd['missing_by_step'][-1]==[] and not csd['installed']
changes['110']=('部分','22 项 SSU 能力中 20 项显式、2 项默认。61 个入口已逐项核对，普通 26、老化 28、自动 8 项满足显式条件。三包依赖试验通过，未运行 CSD 或验证最终屏蔽集。','../csd-20261219/RESULT.md')
watch=proofs['thermal_heartbeat']; thermal8=proofs['thermal_pair']; installed=proofs['thermal_staged']
assert watch['boot']==thermal8['boot']==installed['boot']==data['boot']
assert watch['hadk2_rpm']==thermal8['payload']==installed['board_payload']
assert thermal8['revision']==installed['revision']==8 and not installed['hadk39']
assert installed['staging']['activation']=='pending' and installed['joint']['restored']==[795,754]
temp_report='../power-session-20261219/RESULT.md'
changes.update({
'39':('异常','current2 已装入手机，现用 DSME 仍报三项 -9999。隔离进程在第 66 秒开放真实测点后恢复电池读数，CPU 测点恢复后重新采样。表面温度和生产激活未验证。',temp_report),
'POWER-04':('异常','温度包支持启动重试结束后再次发现电池。原版和新版均能识别 CPU 输入丢失。仍缺生产服务、实物校准和热控闭环。',temp_report),
'RELEASE-03':('部分','第 8 版 49 包在更新前后两套基线上分别升级和新装，退回 795 和 754 条记录。只有单包真实升级和私有根完整降级，尚缺整组脚本、启动、物理降级和断电回退。',temp_report)})
runtime9=proofs['init_runtime'];rpm9=proofs['init_runtime_rpm'];units9=proofs['init_runtime_units']
assert runtime9['boot']==rpm9['boot']==units9['boot']==data['boot']
assert runtime9['rpm']==rpm9['rpm'] and rpm9['revision']==9 and not rpm9['real_boot']
assert runtime9['power_queries']==8 and runtime9['lxc_runs']==6 and units9['new_missing']==0
assert not runtime9['production']['ready'] and not rpm9['post']['ready']
launch_report='../init-runtime-20261219/RESULT.md'
changes.update({
'BOOT-01':('异常','6 次独立 LXC 实际挂载全部 41 项，systemd 解析保持启动和停止顺序。现用 Android 两个窗口仍见 post-data 等待 bootctl、Health 未注册、IPACM 重试。未执行整机候选启动。',launch_report),
'POWER-01':('部分','4 次独立 LXC 按需启动原厂 Health，8 个查询各有 12 个字段与内核一致。待真实 Android init 分派、充放电和电池图标。',launch_report),
'GNSS-01':('部分','原厂服务管理器已在独立 LXC 发出 IHealth 请求，私有测试程序按候选接口声明启动服务。生产仍等待，未发起定位或验证权限。',launch_report),
'RELEASE-03':('部分','第 9 版 49 包在升级根和基础根各得到 798 条记录，回退至 795 和 754 条。尚缺整组脚本事务、受控启动、实体回退和断电恢复。',launch_report)})
trial=proofs['trial9_phone'];pair=proofs['trial9_pair'];undo9=proofs['trial9_reverse']
assert trial['boot']==pair['source_boot']==data['boot'] and trial['policy']==rpm9['rpm']
assert pair['identical_builds']==2 and len(pair['stale_pairs_rejected'])==6 and undo9['byte_match']
assert trial['transient_overlay_runs']==4 and not trial['physical_restore'] and not trial['release_approved']
assert proofs['trial9_install']['expected_headers']==797 and proofs['trial9_layout']['interruptions']==35
private9=proofs['trial9_rpm']
assert private9['headers_trial']==797 and private9['boot']==data['boot'] and private9['rollback_headers']==753
assert private9['reverted_entries']==783 and not private9['production_changes']
pair_report='../paired-trial-20261219/RESULT.md'
changes.update({
'116':('部分','UFS 引导固定读 A 槽，六种错配被拒。另有双实现生成的 USB 内存候选匹配历史救援加载器。尚未在手机试验或验证实体恢复。',pair_report),
'BOOT-03':('部分','两轮真机临时根验证保护和撤销。另一个 USB 内存载荷与历史救援文件同大小，主机校验拒绝互换。仍缺完整系统、实际引导与独立恢复验证。','../paired-trial-20261219/RAM.md'),
'RELEASE-03':('部分','第 9 版手机内存根两轮安装 50 个 RPM，逐条核对 797 条记录并恢复 753 条基线。末轮 783 个文件和链接回退通过。仍缺整套脚本安装、引导和实体恢复。','../paired-trial-20261219/INSTALL.md')})
complete9=proofs['empty9']; file9=proofs['empty9_issues']; image9=proofs['empty9_ram']
assert complete9['boot']==data['boot']==file9['boot'] and complete9['installed_headers']==797
assert len(complete9['full_runs'])==2 and complete9['scriptlets'] and complete9['triggers']
assert image9['init']==complete9['init_sha256'] and not image9['device_trial']
ref9='../empty-image-20261219/RESULT.md'
changes.update({
'116':('部分','新 USB 第二阶段双份读回及逆向恢复一致。试验根核对真实挂载层和 home，原系统不能作为试验环境。尚未验证目标内核、实体救援、槽位和掉电恢复。',ref9),
'BOOT-01':('异常','两次从空根启用安装脚本，真实挂载 API 32 目录及校验 217 项输入，生成 41 个文件。未执行试验 Android init。现用 post-data、Boot HAL、IPACM 和 Health 仍未通过。',ref9),
'BOOT-03':('部分','独立的 USB 内存候选只在临时层更新存储检查，能还原旧内存文件。未触发实体引导、槽位变更或实机救援。',ref9),
'RELEASE-01':('异常','新根中 1,393 个内核模块有 RPM 归属。校验 40 行差异仍在，旧公钥缺失。现用系统仍有 1,353 个无包归属的旧模块。',ref9),
'RELEASE-03':('部分','真机临时内存根两轮从零装入 795 个 RPM、导入两条公钥记录，保留脚本和触发器。旧版直降失败，分层撤销恢复 796 和 797 条记录。未做持久安装或物理回退。',ref9)})
gpu=json.loads((d.parent/'graphics-handoff-20261219/reproducible.json').read_text())
assert gpu['boot']==data['boot'] and not gpu['production_changes'] and not gpu['release_accepted']
assert gpu['pixels']==109220352 and gpu['ahb_errors']==0 and gpu['clean_builds']==2
data['gpu_private_test']={k:gpu[k] for k in ('clean_builds','submissions','frames','pixels','alpha_pixels','ahb_errors','rpm')}
daily=json.loads((d.parent/'live-graphics-20261219/verified.json').read_text())
assert daily['boot']==data['boot'] and daily['hybris_new_processes']==[21,21]
assert daily['desktop_original_mapping'] and not daily['mesa_deployed'] and daily['stock_irq_after']==4
assert len(daily['panel_cycles'])==3 and not daily['physical_light_change'] and not daily['physical_rollback']
data['live_phone_20261219']=daily
daily_note='../live-graphics-20261219/RESULT.md'
daily_rows={
 '95':('未验证','普通用户会话看见旧距离值 5，未发生实体遮挡变化。成功挂起次数为 0。'),
 '98':('异常','SensorFW 已启用首样本修正。三次锁屏点亮各有一个新的 0 lux。默认 Qt 暗光等级通知仍漏首值，MCE 新策略和明暗切换未验。'),
 '110':('部分','新增实测环境光声明，实机 SSU 能力从 22 到 23。DeviceInfo 显示条件通过，旧 61 项 CSD 列表和分组计数基于更新前清单，未运行 CSD。'),
 '122':('异常','三次锁屏周期共 6 次 AHB 中断。修正 libhybris 后原厂离屏绘制仍有 4 次。新启动摘要、Android 重试及 ADC 尚待复验。'),
 'DISPLAY-01':('部分','保持原厂 Adreno 和 HWC2。libhybris 新进程 21/21 独立加载，原桌面映射待下一次启动。持续存在 AHB 错误。'),
 'DISPLAY-02':('部分','三轮物理屏亮灭共 36 个活动采样点，背光 0→859→0。未验证 60 Hz、实物照度调节及用户视觉效果。'),
 'SENSOR-03':('异常','生产通道已发出零照度。实体亮暗变化、距离遮挡、MCE 策略切换和系统默认 Qt 首次暗光通知仍待验收。'),
 'SENSOR-04':('部分','实机公布 9 个通道，普通用户光感会话正常释放。锁屏点亮有新样本，待深睡恢复。'),
 'UX-03':('部分','实测已安装的 DeviceInfo 和亮度开关的可见性条件，未打开完整页面核对中文与主题。'),
 'POWER-05':('部分','已定位持续轮询。事件驱动的 IMS 路由包已装，生产仍运行旧脚本。待实测功耗与挂起。'),
 'USB-01':('部分','UDisks2 的媒体链接和积压启动任务已修复，未做 MTP 传输或切换真实模式。'),
 'CELL-03':('部分','原有 IMS 路由规则保留，事件版已装但未激活，实体数据及漫游仍待验证。'),
 'RELEASE-03':('部分','十个增量包在真机临时根按逆序恢复到 795 条，一致性摘要匹配。尚未完成生产根整机回退和掉电恢复。')}
light=json.loads((d.parent/'brightness-20261219/results.json').read_text())
assert light['boot']==data['boot'] and light['previous']==daily['digest'] and light['qt_normal_path']
assert len(light['qt_current_first_events'])==2 and not light['installed_display_module']
data['brightness_20261219']=light
now_light='../brightness-20261219/RESULT.md'
for row in h+p:
    key=row.get('id',row.get('line'))
    if key in changes:
        status,text,path=changes[key];assert (d/path).is_file()
        row.update(result=status,detail=text,evidence=path,origin='integration')
    if key in daily_rows:
        status,text=daily_rows[key]
        row['previous_evidence']=row['evidence']
        row.update(result=status,detail=text,evidence=daily_note,origin='integration')
assert {str(r.get('id',r.get('line'))) for r in h+p if r['evidence']==daily_note}==set(daily_rows)
assert set(changes)<={r['line'] for r in h}|{r['id'] for r in p}
light_rows={
 '98':('部分','首个有效零照度和暗光等级已通过系统默认 Qt 路径。仍需实际明暗切换、MCE 接管和屏幕亮度闭环。'),
 '122':('异常','实机亮屏时 MCE 在 DSI 上电前 6.783 毫秒写背光失败。时序修正只在隔离环境验证。原厂 GPU 总线错误、Android 重试及 ADC 也待处理。'),
 'SENSOR-03':('部分','默认 Qt 首零值通知已修复，独立 SSC 确认上游返回 0 lux。未观察到非零照度和真实遮挡。'),
 'SENSOR-04':('部分','普通用户独立光感会话成功关闭，8 个 Qt 接口均释放。待明暗、运动方向及休眠恢复。'),
 'DISPLAY-02':('异常','23 次亮屏伴随 23 条无效写日志。修正版通过延迟响应与回退验证，实机尚未激活。保留 60 Hz 验收。'),
 'UX-03':('部分','亮度设置开关条件与默认 Qt 的首事件通过，桌面仍映射旧插件。未检查完整页面及中文资源。')}
for row in h+p:
    k=row.get('id',row.get('line'))
    if k in light_rows:
        status,description=light_rows[k]
        row.update(result=status,detail=description,prior_phone_report=row['evidence'],evidence=now_light)
watch=json.loads((d.parent/'supervision-20261219/result.json').read_text())
assert watch['boot']==data['boot'] and watch['original']==light['current'] and watch['pending']==5
assert watch['installed'] and not watch['energy_proven'] and not watch['service_restarts']
data['supervision_20261219']=watch
power,=[r for r in p if r['id']=='POWER-05']
power.update(prior_phone_report=power['evidence'],evidence='../supervision-20261219/RESULT.md',detail='五个服务的监控更新和独立的 IMS 路由更新均已安装但未切换。22 秒同机监控 CPU 时间约 880 对 25 毫秒。待实际启动、功耗及挂起验收。')
import runpy
stage2=runpy.run_path(str(here/'android-init/second-stage/index10.py'))
stage2['extend'](d,data)
runpy.run_path(str(here/'dec20.py'))['extend'](d,data)
runpy.run_path(str(here/'boot-recheck/observed.py'))['extend'](d,data)
# Keep the independent on-device handoffs outside generated text.
field_notes=(d/'field-notes.md').read_text().rstrip()
title=['# Marble 整合验收 · 2026-12-20','',
       '[本次复查](../boot-recheck-20261220/RESULT.md)记录新启动的 14/17 项通过。内核日志缺口、31 条 AHB 错误和 Android 初始化阻塞仍在。[键盘第 4 版](../keyboards-20261220/RESULT.md)仅在手机临时根试装，正常系统保持第 2 版。','',
       field_notes,'',
       '[第 10 版板级修正](../hadk2-fit-refresh-20261220/RESULT.md)保留原有设备树属性，实机使用主线 7.2.8，hadk2 仍待启动。[策略试装清理](../android-init-20261219/recovery/RESULT.md)确认中断后无残留。','',
       '[完整 ConnMan 分流](../connmand-20261220/RESULT.md)通过 10 轮私有网络测试。[HTTP/1](../http-session-20261220/RESULT.md)复核 32 MiB 匿名传输，生产网络未替换。','',
       '[内核离线核对](../kernel-power-20261219/hadk2-offline-gate.json) · [Halium 交接记录](../halium-loops-20261219/hadk2-halium-staging-gate.json) · [七文件早期候选](../android-init-20261219/policy-candidate-gate.json)','',
       '[蓝牙发现和退出](../bluetooth-20261220/RESULT.md)三次实测通过，未配对或操作音频。[WireGuard 双栈](../tunnel-20261220/RESULT.md)在临时网络中完成两次传输和回退，原系统未安装修正。','',
       '[手机已装背光包](../backlight-20261220/RESULT.md) · [原厂 GPU 型号对照](../adreno-20261220/RESULT.md) · [熄屏 Wi-Fi 轮询](../idle-20261220/RESULT.md) · [离线合并与撤销](../halium-loops-20261219/root-session/README.md)','',
       '首次试装时系统有 800 条 RPM 记录，MCE 当时使用旧显示模块。实体挂起计数为 0，音频保留候选 11。下方历史试验使用各自记录的包清单。','',
       '[第 10 版启动和 Health](../halium-loops-20261219/RESULT.md) · [三次空根安装和回退](../halium-loops-20261219/distribution.md) · [Android 目录和属性](../halium-loops-20261219/DONOR.md)','',
       '第 10 版试验时 Android 数据阶段尚未结束。第 10 版验证限于手机内存和离线文件，硬件与发行结论保留未完成。','',
       '[整合结果](RESULT.md) · [实施计划](../../../platforms/xiaomi/marble-sailfish/mainline/release-readiness/plan.md) · [项目清单](../../../docs/marble-v9-parity-plan.md)','',
       '[前次实机记录](../brightness-20261219/RESULT.md)使用 Linux 7.2.8。[五项后台监控更新](../supervision-20261219/RESULT.md)当时尚未激活，现已在上方新启动记录中核对。hadk2 整合版本未上机。单项记录按首轮、RC1 和本轮整合区分，实物未验证的项目保留缺口。','',
       '[从空根开始的实机安装与撤销](../empty-image-20261219/RESULT.md) · [第 9 版发行包回退](../paired-trial-20261219/INSTALL.md) · [USB 内存引导与实际库映射](../paired-trial-20261219/RAM.md) · [第 9 版配对引导与临时根](../paired-trial-20261219/RESULT.md) · [第 9 版容器启动](../init-runtime-20261219/RESULT.md) · [温度和第 8 版回退](../power-session-20261219/RESULT.md) · [CSD 配置与依赖](../csd-20261219/RESULT.md) · [图库与索引](../gallery-20261219/RESULT.md) · [面板 60 与 120 Hz](../display-rates-20261219/RESULT.md) · [Wayland 与计算器](../graphics-client-20261219/RESULT.md) · [开机日志与亮屏时间线](../early-log-20261219/RESULT.md) · [看门狗与 DSME](../watchdog-20261219/RESULT.md) · [槽位确认与试验根保护](../confirmation-20261219/RESULT.md) · [第 7 版 49 包与容器规则回退](../init-delivery-20261219/RESULT.md) · [Health 和容器服务归属](../init-handoff-20261219/RESULT.md) · [Android 初始化与回退](../android-init-20261219/RESULT.md) · [实机 Binder 光感传递](../als-binder-20261219/RESULT.md) · [第 6 版 48 包与光感策略](../sensor-events-20261219/POLICY.md) · [Qt 与 SSC](../sensor-events-20261219/RESULT.md) · [内存通知与温度通道](../monitor-lifecycle-20261219/RESULT.md) · [USB 类型识别与 48 包实机临时回退](../usb-supply-20261219/RESULT.md) · [关机充电与 USB 实测](../charge-20261219/RESULT.md) · [48 包整合](../combined-20261219/RESULT.md) · [空根与启动配置](../standalone-20261219/RESULT.md) · [四仓库来源](../signatures-20261219/RESULT.md) · [内核复现差异](../clean-kernel-20261219/RESULT.md)','',
       '## 硬件适配领域','',
       '[官方指南](https://docs.sailfishos.org/Develop/HW_Adaptation/)共列 19 行。以下将内核、固件与启动单列，其余 18 个硬件领域包括分别列出的振动器和触觉反馈。项目 80 项的 18 个类别另行统计。','',
       '| 领域 | 对应项目 | 清单行号 | 验收条件或适用性 |','|---|---|---|---|']
for area in a:
    if area['area']=='FM 收音机':
        area['extra']='原厂 vendor 含 FM 组件和音频端口。主线未见 radio 节点，射频与天线待核实，不作硬件豁免。'
    if area['area']=='独立指示灯':
        area['extra']='三色通道与参考设计共用，需确认量产实物。白色闪光灯单列。'
    title.append('| '+' | '.join(area[n] for n in ['area','features','checklist','extra'])+' |')
title+=['','[原厂镜像清点](stock-radio-led.log) · [原厂板级树](factory-led.json) · [现用节点](check1-after.log)','',
        '清单行号对应 [HADK 检查](https://hadk.sailfishos.org/ha-checklist/)。工厂专用 USB 诊断保留可选未测，其余缺证据条目不计入已通过。']
for group,rows,name in [('hadk',h,'HADK 25 项'),('project',p,'项目 18 类 80 项')]:
    totals=dict(collections.Counter(r['result'] for r in rows))
    data['totals'][group]=totals
    title+=['','## '+name,'','、'.join(f'{s} {n} 项' for s,n in totals.items()),'','| 项目 | 判定 | 已有证据和剩余工作 | 记录 |','|---|---|---|---|']
    for r in rows:
        label=(r['line']+' '+r['item']) if group=='hadk' else (r['id']+' '+r['name'])
        tag={'audit':'首轮','rc1':'RC1','integration':'整合'}[r['origin']]
        previous=f" · [此前]({r['previous_evidence']})" if 'previous_evidence' in r else ''
        if 'prior_phone_report' in r:previous+=f" · [现用版前次]({r['prior_phone_report']})"
        if 'stage2_evidence' in r:previous=f" · [第 10 版]({r['stage2_evidence']})"+previous
        if 'dec20_evidence' in r:previous=f" · [12 月 20 日]({r['dec20_evidence']})"+previous
        if 'observed_evidence' in r:previous=f" · [新启动]({r['observed_evidence']})"+previous
        title.append(f"| {label} | {r['result']} | {r['detail'].replace('|','／')} | [{tag}]({r['evidence']}){previous} |")
data.update(release_accepted=False,active_kernel=facts['physical']['kernel'],candidate=facts['kernel']['kernel'])
(d/'MATRIX.md').write_text('\n'.join(title)+'\n')
(d/'matrix.json').write_text(json.dumps(data,indent=2,ensure_ascii=False)+'\n')
print(data['totals'])
