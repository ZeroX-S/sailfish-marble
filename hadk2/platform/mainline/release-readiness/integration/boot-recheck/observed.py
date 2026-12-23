"""Keep the prior installation and the separately observed service activation distinct."""
from pathlib import Path
import json,sys
HERE=Path(__file__).resolve().parent
PRE='boot-recheck-20261220/'
KEY='keyboards-20261220/'
LABELS={
 'B20':(PRE+'RESULT.md','7.2.8 新启动的复查记录','report'),
 'B20-GATE':(PRE+'readiness.json','新启动的 17 项逐项检查','offline'),
 'B20-CHECK':(PRE+'verified.json','实际模块、温度趋势和诊断复核','offline'),
 'B20-SLOT':(PRE+'post-current.log','GPT、A 槽、文件系统和服务','device'),
 'B20-BOOT':(PRE+'post-boot-boundary.log','启动画面扫描和前台交接','device'),
 'B20-SCREEN':(PRE+'scanout.log','DRM 交接、桌面和屏幕锁定状态','device'),
 'B20-PROCS':(PRE+'post-next-start.log','新进程实际加载的组件','device'),
 'B20-TEMP':(PRE+'trend1.log','四次生产 DSME 与 MCE 读数','device'),
 'B20-DISPLAY':(PRE+'post-display.log','真实背光模块和内存压力监听器','device'),
 'B20-MAPS':(PRE+'mapped1.log','桌面图形库映射和完整性','device'),
 'B20-GPU':(PRE+'post-gpu-events.log','新启动原厂驱动 AHB 事件','device'),
 'B20-CAM':(PRE+'post-probe-running-camera.log','相机服务及三个 ISP 库摘要','device'),
 'B20-INIT':(PRE+'post-android-progress.log','Android 服务与进程链四次采样','device'),
 'B20-IMS':(PRE+'ims.log','IMS 事件监听器和路由','device'),
 'B20-WATCH':(PRE+'post-watch.log','五个服务实际监控和父子进程','device'),
 'B20-MAIL':(PRE+'session.log','邮件启动条件日志汇总','device'),
 'B20-AUDIO':(PRE+'audio-finish.log','候选 11 最终只读核对','device'),
 'B20-USB':('usb-archive-20261220/RESULT.md','USB 回退历史材料的保留范围','report'),
 'K20':(KEY+'RESULT.md','原版键帽、横竖候选与焦点切换','report'),
 'K20-CHECK':(KEY+'verified.json','键盘升级与回退核对','offline'),
 'K20-CONTROL':(KEY+'test5/run.log','早期候选发生跨编辑器误提交','device'),
 'K20-A':(KEY+'rpm3/run.log','首份第 4 版键盘包试装及恢复','device'),
 'K20-B':(KEY+'rpm4/run.log','另一份第 4 版键盘包试装及恢复','device'),
 'K20-END':(PRE+'keyboard-finish.log','正常系统仍在用第 2 版键盘','device')}
HADK={
 '39':('通过','B20-TEMP','按官方 DSME 电池接口检查，实机四次读到 30 °C，电池节点均为 29.5 °C，核心四次为 35 °C。只通过该温度接口项，表面估温仍无效，调频和热控另验'),
 '48':('部分','B20-DISPLAY','生产 MCE 已加载 PSI 模块，两个内核监听器，四次返回 normal。使用 PSI 替代旧 memnotify 接口，未实测系统受压、临界和回收'),
 '98':('部分','B20-PROCS','真实 SensorFW、MCE 和 Qt 模块均已加载，熄屏样本时间和值均为 0。须有新鲜非零照度及实际亮度响应'),
 '116':('部分','B20-SLOT','7.2.8 新启动 A 槽成功，GPT 主备 CRC 通过，仍需 B 槽保全与实体回退。未验证 hadk2 的手机启动'),
 '122':('异常','B20','内核日志从 7.953579 秒起，保留 31 条 GPU AHB 错误。Android 仍有 BootControl 重试与 Health 等待。不能排除早期缺口内的错误')}
PROJECT={
 'BOOT-01':('partial','B20,B20-GATE,B20-BOOT,B20-SCREEN,B20-INIT','新启动中 81 次扫描均亮，50.083 秒完成显示交接。MCE 报告锁定，尚无独立可见锁屏证据。Android 仍阻塞在 post-data'),
 'BOOT-02':('partial','B20,B20-SLOT','一次新启动后 Wi-Fi SSH 已恢复，桌面进程及 800 条包记录正常。仍需冷启、关机和实体 USB 拔插'),
 'BOOT-03':('partial','B20-SLOT,B20-USB','A 槽成功且 GPT 主备校验通过，未动 B 槽。两份历史虚拟回退摘要仍可比对，原始串口日志已缺失。第 10 版离线可逆，实体恢复待验'),
 'BOOT-04':('partial','B20-BOOT,B20-GPU','本次新启动再次缺失最早约 8 秒内核日志。保留 31 次 AHB 错误，启动记录跨重启可读，仍需验证候选早期日志完整性'),
 'DISPLAY-01':('partial','B20-MAPS,B20-SCREEN,B20-GPU','桌面现已映射新版 libhybris、Qt 插件与 HWC。DSI 1080×2400，活动 CRTC 交接成功，仍有 31 次 AHB 错误'),
 'DISPLAY-02':('partial','B20-DISPLAY,B20-TEMP,B20-SCREEN','MCE 已使用新背光模块，检查时 31 条 MCE 日志未见背光错误。未做真实多轮亮灭、刷新率切换与明暗对照'),
 'POWER-04':('partial','B20-TEMP,B20-PROCS','生产 DSME 已加载 current2，电池和 CPU 温度恢复。表面估温仍为 -9999，调频和温控闭环尚未验收'),
 'POWER-05':('partial','B20-WATCH,B20-IMS','五项服务监控和 IMS 事件脚本都已启用。真实挂起计数 0，续航和功耗仍待测量'),
 'STORAGE-01':('partial','B20-SLOT,B20-TEMP','新启动保留根卷与 home，六个 ext4 错误计数均为 0。未实测真实用户配额上限、卷切换与恢复'),
 'STORAGE-02':('partial','B20-SCREEN,B20-DISPLAY','MemTotal 11,241,232 KiB，MCE 识别两个 PSI 监听器并报告 normal。待核对真实容量页面、内存回收及临界通知'),
 'UX-01':('partial','B20-MAIL','邮件预检查按未启用账户分支退出 1，保留失败单元记录。其余官方应用仍需逐项正常启动、前后台、动作和退出复验'),
 'UX-02':('partial','K20,K20-CHECK,K20-A,K20-B,K20-END','新包在手机临时根通过两套原版拼音键帽、横竖候选、英文与焦点切换。生产仍用 0.1-2，待实际桌面触控及语言切换'),
 'UX-03':('partial','B20-MAPS','新桌面实际加载匹配的 Qt SensorFW 插件。设置页完整性、中文和开关行为仍需实测'),
 'UX-08':('partial','K20,K20-CONTROL,K20-A,K20-B','临时根中原版笔画可提交中国和你好，数字、两页符号和通配符通过。0.1-4 清理跨框候选，未启用于现用桌面'),
 'CELL-03':('partial','B20-IMS,B20-WATCH','已从轮询切换到事件脚本，路由与规则各一条。未据此判定 IMS 注册、通话、移动数据或漫游'),
 'SENSOR-03':('partial','B20-PROCS,B20-DISPLAY','光感、Qt 和 MCE 各层已加载，熄屏返回时间戳 0 的零值。非零光照、遮挡及真实背光变化仍待验证'),
 'CAMERA-05':('partial','B20-CAM','HAL 15 的运行库与磁盘摘要一致，1 个提供进程和 3 个 ISP 均匹配。未取景，选点、近远切换和成像清晰度待验')}
def load(f):return json.loads(f.read_text())
def snapshot(w):
    b=load(w/PRE/'verified.json')
    k=load(w/KEY/'verified.json')
    old=load(w/'backlight-20261220/verified.json')
    if not (b['boot']==k['boot']!=b['previous']==old['boot'] and b['digest']==old['current'] and
            b['startup_pass']==14 and b['audio']==k['audio']==11 and b['display_active'] and b['hal15_mapped']
            and b['qt_sensor_active'] and b['hybris_active'] and b['watchers']==5 and b['psi_monitors']==2
            and len(k['tests'])==2 and k['production']=='0.1-2' and k['trial']=='0.1-4'
            and not any((b['release_accepted'],k['production_install'],b['physical_rollback'],b['hadk2_booted']))):
        raise ValueError('wrong observed boot or activation state')
    return {'ordinary_boot':b,'keyboard':k}
def extend(d,data):
    values=snapshot(d.parent)
    data['observed_20261220']=values
    data['current_boot']=values['ordinary_boot']['boot']
    data['integration_source_boot']=data['boot']
    for row in data['project']+data['hadk']:
        k=row.get('line') or row.get('id')
        if k in PROJECT:status,refs,detail=PROJECT[k];verdict='部分'
        elif k in HADK:verdict,refs,detail=HADK[k]
        else:continue
        row.update(result=verdict,detail=detail+'。',observed_evidence='../'+LABELS[refs.split(',')[0]][0])
def register(w):
    parity=HERE.parents[2]/'parity'
    values=snapshot(w)
    b=values['ordinary_boot']
    execution=load(parity/'execution.json')
    if execution['latest_observed_boot_id'] not in (b['previous'],b['boot']) or execution['rpm_count']!=b['headers']:
        raise ValueError('another phone revision exists')
    execution.update(latest_observed_boot_id=b['boot'],observed_20261220=values,
                     state='7.2.8-services-active-android-post-data-blocked')
    sources=load(parity/'sources.json')
    for k,(name,title,kind) in LABELS.items():
        path=w/name
        if not path.is_file():raise FileNotFoundError(path)
        sources[k]=dict(title=title,path=str(path),kind=kind)
    rows=(parity/'features.tsv').read_text().splitlines()
    changed=set()
    for i,line in enumerate(rows):
        fields=line.split('\t');key=fields[0]
        if key not in PROJECT:continue
        fields[4],ids,fields[7]=PROJECT[key]
        fields[6]=','.join(dict.fromkeys((fields[6]+','+ids).split(',')))
        changed.add(key);rows[i]='\t'.join(fields)
    if changed!=PROJECT.keys() or len(rows)!=81:raise ValueError('row count')
    for k,obj in [('sources.json',sources),('execution.json',execution)]:
        (parity/k).write_text(json.dumps(obj,indent=2,ensure_ascii=False)+'\n')
    (parity/'features.tsv').write_text('\n'.join(rows)+'\n')
if __name__=='__main__':
    if sys.argv[1:]!=['--register']:raise ValueError('--register')
    register(HERE.parents[6]/'work/marble-mainline')
