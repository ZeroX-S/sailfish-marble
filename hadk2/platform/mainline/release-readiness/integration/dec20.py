"""Keep the trace device, the staged display package and the unbooted root distinct."""
from pathlib import Path
import json,sys

HERE=Path(__file__).resolve().parent
ROOT='halium-loops-20261219/root-session/'
GPU='adreno-20261220/'
IDLE='idle-20261220/'
DISPLAY='backlight-20261220/'
BT='bluetooth-20261220/'
WG='tunnel-20261220/'
FIT='hadk2-fit-refresh-20261220/'
CM='connmand-20261220/'
HTTP='http-session-20261220/'
FIX='android-init-20261219/recovery/'
LABELS={ 'CM20':(CM+'RESULT.md','完整 ConnMan 网络对照','report'),
 'FIT20':(FIT+'RESULT.md','保留第十版完整板级树的离线引导','report'),
 'FIT20-READ':(FIT+'verified.json','两次生成、独立封装及反向恢复','offline'),
 'FIT20-PAIR':(FIT+'pair2/record.json','第二份 v4 传输文件摘要','offline'),
 'INIT-UNDO':(FIX+'RESULT.md','临时挂载残留和撤销','report'),
 'INIT-UNDO-LOG':(FIX+'isolated1.log','中断与正常撤包实机试验','device'),
 'INIT-UNDO-AFTER':(FIX+'after.log','试验后系统、挂载与音频状态','device'),
 'CM20-BUILD':(CM+'verified.json','ConnMan 完整进程和回退复核','offline'),
 'CM20-73':(CM+'case11/run.log','重新检查 IPv6 地址前缀','device'),
 'CM20-APP':(HTTP+'RESULT.md','HTTP/1 重连及用户会话','report'),
 'CM20-HTTP':(HTTP+'verified.json','四次 8 MiB 读回复核','device'),
 'CM20-POST':(CM+'final.log','试验后实机状态','device'),
 'BT20':(BT+'RESULT.md','普通用户蓝牙发现与电源恢复','report'),
 'BT20-FIRST':(BT+'discovery2.log','同一客户端停止发现并关闭电源','device'),
 'BT20-EXIT':(BT+'release1.log','客户端退出时 BlueZ 自动结束发现','device'),
 'BT20-AGAIN':(BT+'discovery3.log','重新发现及撤销','device'),
 'BT20-CHECK':(BT+'verified.json','三次发现、状态复查和 51 项反例','device'),
 'BT20-END':(BT+'end.log','电源、配对、rfkill 和音频核验','device'),
 'WG20':(WG+'RESULT.md','WireGuard 双栈路由、DNS 和断开恢复','report'),
 'WG20-BASE':(WG+'stack9/run.log','原系统 IPv4 临时网络对照','device'),
 'WG20-FAIL':(WG+'stack8/run.log','原版双栈失败样本','device'),
 'WG20-A':(WG+'fixed9/run.log','第二份 RPM 的双栈传输和回退','device'),
 'WG20-B':(WG+'fixed10/run.log','第一份 RPM 的双栈传输和回退','device'),
 'WG20-DNS':(WG+'dns1/build.log','DNS 回调独立 GLib 对照','device'),
 'WG20-POST':(WG+'final.log','模块集合、网络和 800 条包头恢复','device'),
 'D20':(DISPLAY+'RESULT.md','背光修正安装、退出及实际映射','report'),
 'D20-TEMP':(DISPLAY+'private.log','安装前检查、临时根卸载和私有亮屏','device'),
 'D20-PKG':(DISPLAY+'install.log','生产安装和完整包头摘要','device'),
 'D20-READ':(DISPLAY+'fromdisk.log','从手机已装模块运行受控显示','device'),
 'D20-LIVE':(DISPLAY+'module.log','当前实际模块和 9 项待生效条件','device'),
 'D20-END':(DISPLAY+'boundary.log','新清单、模拟前后和音频 11 核对','device'),
 'D20-HAL':(DISPLAY+'android.json','800 条记录时 Android 启动阻塞的复查','device'),
 'D20-MCE':(DISPLAY+'condition.log','加载条件未通过，禁止误报实机生效','device'),
 'G20':(GPU+'RESULT.md','GPU 名称与 AHB 实测','report'),
 'G20-DT':(GPU+'device-tree.json','两份同机来源和引导树副本修正','offline'),
 'G20-CARD':(GPU+'model1.log','原厂卡片尺寸 730、725 和 730 对照','device'),
 'G20-FULL':(GPU+'panel1.log','原厂全屏尺寸 725、730 和 725 对照','device'),
 'G20-CHECK':(GPU+'metrics.json','原厂 IRQ、渲染器、属性及像素','device'),
 'I20':(IDLE+'RESULT.md','熄屏监控、无线驱动和回放限制','report'),
 'I20-TIMER':(IDLE+'timers1.log','内核定时器和挂起计数','device'),
 'I20-RING':(IDLE+'rings.json','同机两轮 WCN6855 状态环计数','device'),
 'I20-ARM':(IDLE+'run1/build.log','候选逻辑 ARM64 隔离回放','device'),
 'I20-LUX':(IDLE+'ambient1.log','TCS3701 独立光感事件','device'),
 'R20':(ROOT+'README.md','完整合并归档及有限文件系统恢复','report'),
 'R20-RAM':(ROOT+'audit.json','手机未启动系统根与事务撤销','device'),
 'R20-FS':(ROOT+'restored.json','离线 ext4 启动子集还原','offline'),
 'R20-READ':(ROOT+'verified1.json','私有组合归档逐项读回','offline')}
CHANGES={
 'BT-01':('BT20,BT20-FIRST,BT20-EXIT,BT20-AGAIN,BT20-CHECK,BT20-END','同一普通用户客户端保持发现并显式停止，扫描中退出可自动释放。三次 Qt 与 BlueZ 峰值分别为 8、11、10，均已恢复电源、配对标志和软硬开关。配对与音频单列'),
 'WIFI-04':('CM20,CM20-BUILD,CM20-RPM,CM20-73,CM20-POST','完整修正版在实机私有网络通过 10 轮连接、解析、传输与断开，分流不再引入 IPv6 默认路由，断开无 GLib 断言。两次试装已撤回。待外部对端、生产网络与其他协议'),
 'UX-06':('CM20-APP,CM20-HTTP','实机两个普通用户测试进程各自跨两轮连接共读完 32 MiB，四次摘要一致，断开后解析均撤回。待真实桌面应用前后台和 TLS 协商'),
 'BOOT-01':('D20-HAL,S210-RUN,S210-LIVE','安装背光包后原有启动编号不变。14.09 秒仍见 15 次 BootControl 和 Health 等待。隔离 init 完成数据阶段，正常整机启动仍待复验'),
 'DISPLAY-01':('FIT20,G20,G20-DT,G20-CARD,G20-FULL,G20-CHECK,FIT20-READ','原厂 EGL 在同机正确识别 725 后仍出现 AHB 中断。两种型号共 12 次提交、12 次 AHB 中断。离线板级树只新增型号，保留 4,570 个属性。桌面和实体引导待验'),
 'DISPLAY-02':('D20,D20-TEMP,D20-PKG,D20-READ,D20-LIVE,D20-MCE','背光包 1.122.7-2 已装。手机隔离面板四次亮屏均无提前预写，真实 MCE 仍加载旧模块。待验证真实亮灭、自动亮度和刷新率'),
 'POWER-05':('I20,I20-TIMER,I20-RING,I20-ARM,D20-END','熄屏两轮共 1,479 次状态环轮询，1,459 次无描述符。限频仅在内存模型回放。服务优化待生效，深睡和功耗仍未验收'),
 'WIFI-01':('I20,I20-RING,I20-ARM','现用 wlan0 保持在线。已验证接口网络往返并定位空轮询，未换无线驱动。原驱动两轮均有丢弃计数增加，须复验关联、负载和重连'),
 'SENSOR-03':('D20,D20-READ,I20-LUX','独立 TCS3701 仍报告 0 lux。已安装背光时序包，MCE 未切换。首事件已有实测，非零光感、真实自动调光和距离变化待验'),
 'RELEASE-01':('R20,R20-RAM,R20-READ,D20-PKG','候选合并根的 37,236 个路径及 7,861 个属性读回一致。运行系统有 800 条包头。候选的 40 行 RPM 差异、增量组合和旧内核模块来源仍需核对'),
 'RELEASE-03':('INIT-UNDO,INIT-UNDO-LOG,INIT-UNDO-AFTER,FIT20-READ,R20,R20-RAM,R20-FS,D20-TEMP,D20-END','已清除失败试装的临时挂载。独立挂载空间的中断和正常撤包均无残留。184 项启动子集回退后本机测试盘逐字节一致。待完整解包、签名、实体启动和掉电恢复'),
 'BOOT-03':('FIT20,FIT20-READ,FIT20-PAIR,R20,R20-FS','第 10 版板级修正保留 19 个早期模块，独立封装一致，逆向还原旧文件，184 个根路径完成有限恢复。仍需独立救援、匹配备份和真实启动回退')}
HADK={
 '116':('FIT20','新板级树完整保留原属性。两份 33,562,624 字节的内存传输包相同，可逆向还原。配套试验根未部署，实体启动和回退仍待验证。'),
 '78':('I20','实机选择 deep，挂起成功计数 0。已找到熄屏 1,459 次空轮询。无线候选仅做回放。缺少 3 个电源接口，仍需实体唤醒、网络恢复和功耗证据。'),
 '98':('D20','Qt 首零值已通过，独立 SSC 又报告 0 lux。已装背光包仍待真实 MCE 加载。未证明非零样本与实际亮度对应。'),
 '122':('G20','原厂两种型号对照均出现 AHB 中断。背光补丁已装待启。原 Android 数据阶段未结束，仍有 BootControl 和 Health 等待。ADC 与关机日志仍待验证。')}
def load(path):return json.loads(path.read_text())
def snapshot(w):
    records={key:load(w/f) for key,f in {'backlight':DISPLAY+'verified.json','adreno':GPU+'metrics.json',
             'idle':IDLE+'verified.json','combined':ROOT+'reconciled.json','boot_subset':ROOT+'restored.json',
             'fit':FIT+'verified.json','connman':CM+'verified.json','http':HTTP+'verified.json','init_recovery':FIX+'verified.json',
             'bluetooth':BT+'verified.json','vpn':WG+'verified.json'}.items()}
    a,b,c,e=(records[k] for k in ['backlight','adreno','idle','combined'])
    f=records['boot_subset']
    if not (a['boot']==b['boot']==c['boot']==e['boot'] and
            a['prior']==load(w/'supervision-20261219/result.json')['current'] and
            a['headers']==800 and a['rpm_before']==e['unchanged_live_headers']==799 and a['installed'] and not a['active'] and
            a['audio']==b['audio']==e['tree']['audio']==11 and not b['ahb_solved'] and not c['kernel_built'] and
            e['tree']['archive']==f['source'] and f['whole_fixture_identical'] and not f['complete_root'] and
            not any(i['release_accepted'] for i in (a,b,c,e))):
        raise ValueError('different baselines')
    bt,vpn=records['bluetooth'],records['vpn']
    if not (bt['boot']==vpn['boot']==a['boot'] and bt['feature']=='BT-01' and bt['discovery_passed']
            and [x['mode'] for x in bt['tests']]==['inspect','discovery','release','discovery']
            and all(x['qt_peak']==x['device_objects_peak']>0 and x['radio_restored'] and x['rssi_windows']>=7
                    and x['witnessed_seconds']>=4 for x in bt['tests'][1:])
            and not any(bt[k] for k in ('final_powered','final_pairable','audio_tested','release_approved'))
            and vpn['headers']==a['headers'] and vpn['feature']=='WIFI-04' and vpn['temporary_install_cycles']==2
            and not vpn['production_installed'] and not vpn['release_accepted']):
        raise ValueError('connectivity evidence')
    fit,cm,http,ipa=[records[k] for k in ('fit','connman','http','init_recovery')]
    candidate=fit['candidate']
    if not (candidate['exact_reverse'] and candidate['preserved_properties']==4570 and
            candidate['usb_bytes']==33562624 and len(fit['rejected'])==28 and fit['independent_android_v4']
            and not fit['hardware_tested'] and not fit['release_accepted'] and cm['boot']==http['boot']==ipa['boot']==a['boot']
            and cm['fixed_cycles']==10 and cm['temporary_install_cycles']==2 and not cm['deployed']
            and http['bytes']==33554432 and http['transfers']==4 and not http['real_desktop_resume']
            and ipa['remaining_mounts']==0 and ipa['prior_failed_trial_cleaned'] and ipa['host_digest']==a['current']
            and not ipa['production_install']):
        raise ValueError('board, network or private transaction scope')
    return records
def extend(d,data):
    data['iteration_20261220']=snapshot(d.parent)
    touched=set()
    for row in data['project']+data['hadk']:
        k=row.get('line') or row.get('id')
        if k not in CHANGES and k not in HADK:continue
        names,detail=(CHANGES if k in CHANGES else HADK)[k]
        row['dec20_evidence']='../'+(DISPLAY+'RESULT.md' if k=='BOOT-01' else LABELS[names.split(',')[0]][0])
        row['detail']=detail.rstrip('。')+'。'
        if k=='BT-01':row['result']='通过'
        if k in ('WIFI-04','UX-06'):row['result']='部分'
        touched.add(k)
    if touched!=CHANGES.keys()|HADK.keys():raise ValueError('rows')
def register(w):
    parity=HERE.parents[1]/'parity'
    values=snapshot(w)
    live=values['backlight']
    records=load(parity/'execution.json')
    if records['boot_id']!=live['boot'] or records['rpm_count'] not in [live['rpm_before'],live['headers']]:
        raise ValueError('different running system')
    records.update(iteration_20261220=values,state='7.2.8-active-als-display-and-supervision-pending',
                   rpm_count=live['headers'],unique_package_names=live['unique'])
    sources=load(parity/'sources.json')
    for name,(rel,title,kind) in LABELS.items():
        path=w/rel
        if not path.is_file():raise FileNotFoundError(path)
        sources[name]=dict(path=str(path),title=title,kind=kind)
    lines=(parity/'features.tsv').read_text().splitlines()
    changed=set()
    for i,line in enumerate(lines):
        fields=line.split('\t')
        key=fields[0]
        if key not in CHANGES:continue
        ids,detail=CHANGES[key]
        if key=='BT-01':fields[4]='verified-current'
        elif key=='WIFI-04':fields[4]='partial'
        fields[6]=','.join(dict.fromkeys((fields[6]+','+ids).split(',')))
        fields[7]=detail
        changed.add(key);lines[i]='\t'.join(fields)
    if changed!=CHANGES.keys() or len(lines)!=81:raise ValueError('feature count')
    for name,o in [('sources.json',sources),('execution.json',records)]:
        (parity/name).write_text(json.dumps(o,ensure_ascii=False,indent=2)+'\n')
    (parity/'features.tsv').write_text('\n'.join(lines)+'\n')
if __name__=='__main__':
    if sys.argv[1:]!=['--register']:raise ValueError('--register')
    register(HERE.parents[5]/'work/marble-mainline')
