"""Extend the historical evidence rows without changing acceptance thresholds."""
from pathlib import Path
import re,sys,json,os
def require(ok,msg):
    if not ok:raise ValueError(msg)
def load(path):return json.loads(path.read_text())
def collect(folder):
    report=load(folder/'summary.json')
    trees=load(folder/'donor.json')
    require(report['boot']==trees['boot'] and report['revision']==10 and report['audio']==11,'phone')
    require(report['direct_upgrade']==[10,9,10,9,10] and report['first_start_trials']==2,'transaction')
    require(not report['production']['ready'] and report['production']['boot_errors']==15 and report['production']['health_wait']==15,'live')
    require(not report['real_boot_tested'] and not report['physical_rollback'] and not report['release_approved'],'no boot')
    require(trees['files']==6700 and trees['archive_extattrs']==7858 and not trees['live_metadata_match'],'private archive')
    return dict(boot=report['boot'],capture=report,donor=trees,hardware_accepted=False)
def extend(root,data):
    folder=root.parent/'halium-loops-20261219'
    obj=collect(folder)
    require(obj['boot']==data['boot'],'different boot')
    data['init_20261220']=obj
    paths={'service':'../halium-loops-20261219/RESULT.md','image':'../halium-loops-20261219/distribution.md',
           'files':'../halium-loops-20261219/DONOR.md'}
    updates={
        '116':('image','第 10 版两种内存引导均双份匹配并可恢复上一版文件。未启动新内核，槽位与实体恢复仍待验证。'),
        '122':('service','生产容器 14.08 秒内有 15 次 Boot HAL 错误和 15 次 Health 等待。独立 init 已通过数据阶段。仍需解决图形总线错误、背光时序、ADC 和关机日志。'),
        'BOOT-01':('service','两轮私有第二阶段 init 实际完成 post-fs-data 和 Health 分派。原生产容器仍等待 bootctl，候选未启动。'),
        'BOOT-03':('image','保留启动确认拦截，并从扩展候选逐字节还原两版内存文件。实机未验证备份、引导、断电或槽位恢复。'),
        'POWER-01':('service','独立 init 发起请求后约 0.67 和 0.69 秒观测到 Health 注册。四次 IHealth 查询均有 12 个字段与内核一致。未测充放电及 UI。'),
        'GNSS-01':('service','验证了定位后端等待的 IHealth 服务在独立 init 下按需注册。当前定位后端仍在等待，定位、撤权与恢复未测。'),
        'UX-04':('image','在两份完整临时根中实测首次启动任务。仍未验收首次向导、PIN、设备锁及教程。'),
        'UX-07':('image','此前短 IPHB 事件与取消已有证据。新根启动队列设置了 timed 的文件能力，未设闹钟或触发提醒。'),
        'USB-01':('image','生产媒体别名已有修正。第 10 版临时根的新建账号两轮加入 MTP 组，晚期任务成功。未做实体 MTP 传输或锁屏测试。'),
        'RELEASE-01':('files','三个 Android 树 6,700 份文件内容一致。实机少 403 条链接组归属和 7,858 个扩展属性。私有归档已恢复，未部署。新根全库校验仍有 40 行差异，旧内核的模块归属也未解决。'),
        'RELEASE-03':('image','三次在手机内存从空库安装 795 包。两次带首次任务，正常触发器下启动策略切换 10→9→10→9→10 通过。未完成签名、实体安装、掉电恢复和整机回退。')}
    touched=set()
    for row in data['hadk']+data['project']:
        key=row.get('line') or row.get('id')
        if key in updates:
            label,detail=updates[key]
            require((root/paths[label]).is_file(),key)
            row.update(stage2_evidence=paths[label],detail=detail)
            touched.add(key)
    require(touched==set(updates),'all mapped')
    guide=data['areas']
    require(guide[0]['area']=='内核、固件与启动' and len(guide[1:])==18,'guide order')
    data['hardware_domains']=[row['area'] for row in guide[1:]]
    data['kernel_area']=guide[0]['area']
    return data
def register(d,parity):
    state=collect(d)
    labels={'S210':('第二阶段与原厂 Health 注册','RESULT.md','report'),
       'S210-RUN':('实际 init 分派、服务映射及硬件读数','cap3/run.log','device'),
       'S210-STOCK':('供体原声明下两次按需请求均被拒绝','test20/run.log','device'),
       'S210-LIVE':('生产容器仍在等待','finish.log','device'),
       'S210-DIST':('全新安装与首次启动','distribution.md','report'),
       'S210-TX':('正常脚本和触发器下的升级与回退','switch10.json','device'),
       'S210-LOG':('完整安装、首次任务与两层回退的原始记录','case4/run.log','device'),
       'S210-USB':('首次启动版 USB 文件与逆向重建','first-image.json','offline'),
       'S210-END':('试验目录清理和音频 11 核验','cleanup.log','device'),
       'S210-DONOR':('供体目录差异和私有归档','DONOR.md','report'),
       'S210-META':('供体属性与文件清单核对','donor.json','offline')}
    refs={
       'BOOT-01':('S210,S210-RUN,S210-LIVE','独立 init 已完成同步脚本及固件阶段。生产容器仍阻塞，待授权后验收完整启动与桌面接管'),
       'BOOT-03':('S210-DIST,S210-USB','第 10 版的两套内存文件已完成逆向校验。仍需独立实体救援、启动、断电和分区回退'),
       'POWER-01':('S210,S210-RUN,S210-STOCK','通过实机私有 init 交付四组 Health 读数。待生产调度、充放电和图标核对'),
       'GNSS-01':('S210,S210-LIVE','原厂 init 已在独立环境启动 IHealth。生产客户端仍在等待，定位请求、权限及退出待验'),
       'UX-04':('S210-DIST,S210-LOG','新建临时账号的 9 个首次任务完成。待验首次向导、PIN、设备锁及教程，保留用户现有凭据'),
       'UX-07':('S210-LOG','已核对 IPHB 短事件和首次启动的 timed 文件能力。闹钟与各类提醒仍需真实测试及相应授权'),
       'USB-01':('S210-LOG,S210-DIST','新账号 MTP 组及媒体链接在两轮临时安装通过。待实体传输、锁屏限制和断连恢复'),
       'RELEASE-01':('S210-DONOR,S210-META,S210-DIST','私有归档恢复了供体属性。仍需核对目标解包、40 行 RPM 差异和现用系统 1,353 个模块的归属'),
       'RELEASE-03':('S210-TX,S210-DIST,S210-END','真机临时根验证了正常脚本安装和两轮启动规则升降级。仍须实体安装、启动、掉电及分区恢复')}
    sources=load(parity/'sources.json')
    for key,(title,rel,kind) in labels.items():
        dest=d/rel;require(dest.is_file(),dest)
        sources[key]=dict(title=title,path=str(dest),kind=kind)
    rows=(parity/'features.tsv').read_text().splitlines()
    edited=set()
    for i,row in enumerate(rows):
        vals=row.split('\t')
        if vals[0] in refs:
            more,action=refs[vals[0]]
            vals[6]=','.join(dict.fromkeys((vals[6]+','+more).split(',')))
            vals[7]=action
            rows[i]='\t'.join(vals);edited.add(vals[0])
    require(edited==set(refs) and len(rows)==81,'feature coverage')
    execs=load(parity/'execution.json')
    before=execs.get('iteration_20261220',{}).get('backlight',{}).get('rpm_before',execs['rpm_count'])
    require(execs['boot_id']==state['boot'] and before==state['capture']['current_headers'],'existing baseline')
    execs['init_20261220']=state
    for k,obj in [('execution.json',execs),('sources.json',sources)]:
        (parity/k).write_text(json.dumps(obj,ensure_ascii=False,indent=2)+'\n')
    (parity/'features.tsv').write_text('\n'.join(rows)+'\n')
if __name__=='__main__':
    folder=Path(sys.argv[1]).resolve()
    require(sys.argv[2:] == ['--register'] and folder.name=='halium-loops-20261219','--register')
    register(folder,Path(__file__).resolve().parents[4]/'parity')
