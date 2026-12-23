"""Reconcile the frozen RC1 audit with the official check list and project IDs."""
import csv,json,sys,collections
from pathlib import Path
if not __debug__:sys.exit('Do not disable assertions')
here=Path(__file__).resolve().parent
root=Path(sys.argv[1]).resolve()
old=root.parent/'hadk-after11-20261218'
base=json.loads((old/'acceptance.json').read_text())
record=json.loads((root/'verified.json').read_text())
features=list(csv.DictReader((here.parent/'parity/features.tsv').open(),delimiter='\t'))
areas=list(csv.DictReader((here/'areas.tsv').open(),delimiter='\t'))
checklist=base['hadk']
rows=base['project']
official={i['line'] for i in checklist}
ids={i['id'] for i in features}
assert len(official)==len(checklist)==25 and len(areas)==19
assert len({i['domain'] for i in features})==18 and len(ids)==len(features)==len(rows)==80
assert ids=={r['id'] for r in rows}
assert record['release_accepted']==False and record['ssu']==22 and len(record['packages'])==7
def amend(row,verdict,text,path):
    assert (root/path).is_file()
    row.update(result=verdict,detail=text,evidence=path,origin='rc1')
for r in rows+checklist:
    r['origin']='audit'
    assert (old/r['evidence']).is_file(),r['evidence']
    r['evidence']='../'+old.name+'/'+r['evidence']
hadk={
'55':('异常','没有实际设备节点。已定位 Gunyah 发现链并试编，未注册或测试真机看门狗。','../kernel-abi-20261218/POWER.md'),
'78':('异常','自动休眠策略开启，内核却缺失 MCE 所需三个接口，挂起次数为零。离线修正未部署。','../kernel-abi-20261218/power/policy.log'),
'39':('异常','真机电池和 CPU 独立读取通过。新 DSME 模块已安装，服务仍返回三个 -9999。表面传感器和调温策略未验。','system/installed-current.log'),
'48':('异常','内存警戒等级在独立总线上可变化、恢复并处理坏值。当前 MCE 仍报 unknown。','system/installed-current.log'),
'98':('异常','芯片可返回零值。已修复首次为零和时间戳丢失，实机服务未加载，亮屏明暗响应待联测。','als/comparison.json'),
'110':('部分','SSU 从 6 项增至 22 项，未宣称全部传感器可用。CSD、工厂用例和老化测试未验。','ssu/install.log'),
'116':('部分','A 槽和 GPT 主备校验通过，未做新一轮启动与救援。','system/rc1-final.log'),
'122':('异常','固件路径已修正并实测编解码，同一次启动的早期失败不能清除。ADC、EGL、Iris HFI 等仍需处理。','video/first.log')}
for r in checklist:
    if r['line'] in hadk:amend(r,*hadk[r['line']])
updates={
'INPUT-04':hadk['78'],
'POWER-05':('部分','内核接口缺口已确认。待做可控的真机休眠、恢复和功耗复验。','../kernel-abi-20261218/POWER.md'),
'DISPLAY-01':('部分','原系统有桌面证据，图形库独立加载 20/21。隔离修正后 21/21 及缓冲回读通过。','../hybris-closure-20261218/RESULT.md'),
'BOOT-03':('部分','本轮 A 槽成功、主备校验通过。保留之前的 B 槽只读基线。','system/rc1-final.log'),
'POWER-04':hadk['39'],
'STORAGE-02':('部分','独立读取内存容量和 PSI，保留 About 页面与内存压力服务复验。','sdk/live-candidate.log'),
'SENSOR-03':hadk['98'],
'SENSOR-04':('部分','现有 SLPI 服务与新 SSC 客户端共存，取得一条息屏真实样本并关闭。','als/ssc-raw.log'),
'CAMERA-05':('待激活','HAL 15 在磁盘，提供进程及 3 个 ISP 仍使用 HAL 14。','system/current-camera.log'),
'MEDIA-01':('部分','H.264 硬件往返、1080p 两条播放路径、跳转与软件回退已验证，图库实际界面及固件告警未闭合。','verified.json'),
'MEDIA-02':('部分','本地无声 MP4 测试覆盖暂停、恢复和重复跳转。未测 FLAC 与网络长流。','video/installed-r2.log'),
'MEDIA-03':('未验','已部署独立图库设置，Qt 后端回归通过。未测真实图库可见播放与 Tracker 索引。','video/cache-r2.log'),
'RELEASE-01':('异常','7 个本轮包和 8 个既有包通过校验。旧包差异和 1353 个未归属内核模块仍待处理。','system/installed-current.log'),
'RELEASE-02':('部分','SSU 硬件声明已更新。未验官方在线升级和商店。','ssu/install.log'),
'RELEASE-03':('部分','7 包隔离卸载及新内核 1393 模块静态检查、QEMU 启动通过。整机安装与回退未验。','../kernel-abi-20261218/README.md')}
priorities={e['id']:e['priority'] for e in features}
for r in rows:
    if r['id'] in updates:amend(r,*updates[r['id']])
    r['priority']=priorities[r['id']]
mapped=set()
for a in areas:
    keys=a['features'].split(',')
    lines=set(a['checklist'].split(','))-{'-'}
    assert lines<=official
    mapped|=lines
    refs=[]
    for key in keys:
        if key=='-':continue
        found=[r['id'] for r in rows if r['id']==key or r['id'].startswith(key+'-')]
        assert found,key
        refs.extend(found)
    a['resolved_ids']=sorted(set(refs))
assert mapped==official
out=['# RC1 真机适配验收索引','',
     '[执行计划](../../../platforms/xiaomi/marble-sailfish/mainline/release-readiness/plan.md) · [本轮成果和证据](RESULT.md) · [历史 V9 与详细判据](../../../docs/marble-v9-parity-plan.md)','',
     '同一启动编号下的阶段记录，未满足整机发布要求。标为“首轮”的证据沿用 12 月 18 日核查。标为“本轮”的行按新证据调整。异步加载尚未发生的项目保留当前运行状态。','',
     '## 硬件领域','',
     '按[官方硬件指南](https://docs.sailfishos.org/Develop/HW_Adaptation/)分别跟踪振动和触觉反馈。项目的 18 类还覆盖系统应用、存储和发布，分类口径不同。未确认硬件是否存在时保留为待定。','',
     '| 领域 | 对应项目 | 清单行号 | 需实测或核实 |','|---|---|---|---|']
for a in areas:
    out.append('| '+' | '.join(a[k] for k in ['area','features','checklist','extra'])+' |')
out+=['','## 官方清单与项目验收','',
      '行号对应[本次采用的 HADK 清单](https://hadk.sailfishos.org/ha-checklist/)。清单单项通过范围只限表列行为。对应多个领域时只计一次。项目表按相同启动编号下的行为结果分组，计划中的用户保留项与历史问题分别记录。']
totals={}
for kind,things,title in [('hadk',checklist,'HADK 25 项'),('project',rows,'项目 80 项')]:
    totals[kind]=dict(collections.Counter(r['result'] for r in things))
    out+=['','### '+title,'','、'.join(f'{s} {n} 项' for s,n in totals[kind].items()),'','| 项目 | 状态 | 依据与剩余条件 | 取证 |','|---|---|---|---|']
    for r in things:
        label=(r['id']+' '+r['name']) if kind=='project' else (r['line']+' '+r['item'])
        link='本轮' if r['origin']=='rc1' else '首轮'
        out.append(f"| {label} | {r['result']} | {r['detail'].replace('|','／')} | [{link}]({r['evidence']}) |")
(root/'MATRIX.md').write_text('\n'.join(out)+'\n')
(root/'matrix.json').write_text(json.dumps(dict(boot=record['boot'],totals=totals,areas=areas,hadk=checklist,project=rows),ensure_ascii=False,indent=2)+'\n')
print(totals)
