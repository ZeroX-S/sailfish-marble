#!/usr/bin/env python3
"""Reconcile one bound boot. Input files contain counters, not sensor payloads."""
import csv,hashlib,json,re,subprocess as sp,sys
from pathlib import Path
from collections import Counter
here=Path(__file__).resolve().parent
d=Path(sys.argv[1]).resolve()
def text(f):return (d/f).read_text()
def read(f):return json.loads(text(f))
def rows(f,delimiter='|'):return [l.split(delimiter) for l in text(f).splitlines()]
def save(f,obj):(d/f).write_text(json.dumps(obj,ensure_ascii=False,indent=2)+'\n')
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def require(ok,msg):
    if not ok:raise ValueError(msg)
def counts(items):return dict(Counter(items))
boot=read('module-summary.json')
b=re.search('boot=([0-9a-f-]{36})',text('initial.log'))[1]
for name in ['system','stack','profile','coverage','libhybris','link-check','device-gaps','boot-proof','sensor-health','sensor-chain','hidl-list','sensor-reads','sensor-awake','sensor-live2','probe-running-camera','probe-fingerprint-readiness','hadk-items','modules','final-state','live-notes','package-check','module-rpm-test']:
    require('boot='+b in text(name+'.log'),name)
require('end_boot='+b in text('coverage.log'),'incomplete bus inventory')
require(sha(d/'running-config.log') in text('system.log'),'wrong config')
require(sha(d/'ref/mer_verify_kernel_config')==sha(d/'ref/tree-check')=='107198ef6f46624491e3407cbad47719f4fca9ba6ca6f48f66da2f415b33edb5','checker')
require(not text('reference/diff').strip(),'lost existing kernel options')
profiles={}
for variant in ['running','candidate','extended','new-abi']:
    path=d/('running-config.log' if variant=='running' else variant+'/.config')
    def findings(s):
        return sorted(re.findall(r'(?m)^(ERROR|WARNING): (CONFIG_\w+) is invalid',s))
    check=sp.run(['perl',d/'ref/mer_verify_kernel_config',path],text=True,capture_output=True)
    if variant=='running':require(findings(check.stdout)==findings(text('reference/result')),'reference not equivalent')
    else: require(findings(check.stdout)==findings(text(variant+'/result')),variant)
    project=sp.run([sys.executable,here.parents[1]/'halium/validate-kernel-config.py','--cgroup-v2',path],text=True,capture_output=True)
    info={'mer_exit':check.returncode,'errors':[],'warnings':[],'project_exit':project.returncode,
          'project_result':(project.stdout+project.stderr).strip(),'sha256':sha(path)}
    for severity,k in findings(check.stdout):info[severity.lower()+'s'].append(k)
    require(bool(info['errors'])==bool(check.returncode),'mer checker execution')
    profiles[variant]=info
require([(len(e['errors']),len(e['warnings'])) for e in profiles.values()]==[(21,59),(0,59),(0,26),(0,26)],'kernel counts')
require(profiles['new-abi']['project_exit']==0 and 'checks=25' in profiles['new-abi']['project_result'],'new ABI')
require('compiled_count=25' in text('compile-objects.log'),'compile')
save('kernel-status.json',profiles)
lines=rows('coverage.log')
def group(g):return [q[1:] for q in lines if q[0]==g]
devices=group('device');services=group('service')
assert len(devices)==496 and not any(len(x)!=5 for x in devices)
verify=dict(group('verify'))
meta={'count':len(devices),'direct_driver_symlinks':sum(r[2]!='none' for r in devices),'buses':counts(r[0] for r in devices),
      'platform_without_driver':[r[1] for r in devices if r[0]=='platform' and r[2]=='none'],
      'rpm_checked':len(verify),'rpm_mismatches':[k for k,v in verify.items() if v!='0'],
      'service_states':counts(x[2] for x in services)}
require('available=yes' in text('missing.log') and '=deferred\n=modules' in text('coverage.log'),'deferred')
require(boot['installed']==boot['archived']==boot['identical']==1357 and boot['rpm_owned']==4,'kernel file counts')
require(boot['loaded']==138 and boot['matched_release']+boot['other_only']==138 and not boot['unmatched'],'loaded modules')
require('module_rpm_test=pass|installed=0' in text('module-rpm-test.log'),'module package')
require(len(verify)==61 and len(meta['rpm_mismatches'])==11,'rpm counts')
apps=group('desktop')
visible=[app for app in apps if app[-1]=='no']
meta.update(desktop_files=len(apps),visible_entries=len(visible),visible_exec=sum(a[1]=='ok' for a in visible),
            visible_jail_sections=sum(a[2]=='yes' for a in visible))
require(len(visible)==21 and len(apps)==36 and all(x[1:3]==['ok','yes'] for x in visible),'desktop inventory')
packages=re.findall(r'(?m)^package=(libhybris[^|]*)\|verified=1$',text('libhybris.log'))
elf={p:(name,digest) for kind,name,p,digest,rc in (row for row in rows('libhybris.log') if row[0]=='elf')}
mapped=[r[1:] for r in rows('libhybris.log') if r[0]=='mapped']
results={r[1]:int(r[2]) for r in rows('link-check.log') if r[0]=='result'}
libs=sorted(p for p in elf if p.startswith('/usr/lib64/'))
providers=[r for r in rows('link-check.log') if r[0]=='provider']
require(len(packages)==6 and len(libs)==21 and len(elf)==23,'libhybris inventory')
require([p for p in libs if results[p]]==['/usr/lib64/libhybris-platformcommon.so.1.0.0'],'dynamic binding')
for name in ['eglplatform_wayland.so','eglplatform_hwcomposer.so','/platforms/libhwcomposer.so']:
    found={r[2] for r in providers if r[1].endswith(name) and r[3].endswith('libgralloc.so.1')}
    require(len(found)==5 and not any(results[k] for k in results if k.endswith(name)),name)
props={k:v for k,v in re.findall(r'(?m)^property=([^|]+)\|(.+)$',text('libhybris.log'))}
require(len(props)==5 and all(k+'='+v+'\n' in text('stack.log') for k,v in props.items()),'Android properties')
require('rgba=255,64,128,255' in text('boot-proof.log') and 'readback=114477ff' in text('boot-proof.log'),'GPU readback')
librows=[{'path':p,'owner':elf[p][0],'sha256':elf[p][1],'direct':results[p]==0,
    'observed':sorted(set(q[0] for q in mapped if q[2]==p))} for p in libs]
save('libraries.json',dict(packages=packages,executables=[p for p in elf if p.startswith('/usr/bin/')],libraries=librows,
     property_matches=props,provider_bindings=providers))
observations={}
for test in ['sensor-reads','sensor-awake','sensor-live2']:
    raw=rows(test+'.log')
    values={r[1]:dict(t.split('=',1) for t in r[2:]) for r in raw if r[0]=='sensor'}
    require(len(values)==8 and all(x['catalog']==x['matched']==x['started']=='1' and x['active_after']=='0' for x in values.values()),test)
    observations[test]=values
    if test!='sensor-reads':require('display_before=0' in text(test+'.log') and 'display_after=0' in text(test+'.log'),test)
fresh=[k for k in observations['sensor-awake'] if all(int(observations[t][k]['increasing'])>=2 for t in ['sensor-awake','sensor-live2'])]
require(len(fresh)==6 and text('sensor-chain.log').count('lux=(tu) 0 0')==3,'light')
require('count=52' in text('hidl-list.log'),'sensor hal')
save('sensors.json',observations)
require('isolated_verification=pass|before=6|trial=22|production_unchanged=1' in text('package-check.log'),'trial')
checklist=list(csv.DictReader((here/'checklist.tsv').open(),delimiter='\t'))
basis=list(csv.DictReader((here.parent/'parity/features.tsv').open(),delimiter='\t'))
features=list(csv.DictReader((here/'features.tsv').open(),delimiter='\t',fieldnames=['id','result','detail','evidence']))
require([r['id'] for r in basis]==[r['id'] for r in features] and len(features)==80,'feature IDs')
require(len(checklist)==len({r['line'] for r in checklist})==25,'HADK rows')
for f,t in zip(features,basis):f.update(name=t['feature'],category=t['domain'],priority=t['priority'],criteria=t['acceptance'])
require(all((d/r['evidence']).is_file() for r in features+checklist),'missing references')
require('717ffe79' in b and 'system_failed=0' in text('final-state.log') and 'top_flag=Y' in text('final-state.log'),'end state')
meta.update(boot=b,modules={k:v for k,v in boot.items() if k!='modules'},mer={k:[len(v['errors']),len(v['warnings'])] for k,v in profiles.items()},
            libhybris_packages=len(packages),libhybris_objects=len(libs),direct_load=sum(r['direct'] for r in librows),
            fresh_qt_sensors=fresh,checklist=counts(r['result'] for r in checklist),project=counts(r['result'] for r in features))
save('summary.json',meta)
save('acceptance.json',dict(hadk=checklist,project=features))
def pipe(row):return '| '+' | '.join(str(x).replace('|','／') for x in row)+' |'
def table(labels,items):return '\n'.join([pipe(labels),pipe(['---']*len(labels))]+[pipe(r) for r in items])
def link(r):return '[记录]('+r['evidence']+')'
results=['# Marble 当前验收明细','[回到结论](RESULT.md)','## HADK 发布前清单',
 '逐项对照 [Jolla HADK 清单](https://hadk.sailfishos.org/ha-checklist/)。范围限本次系统和现有证据。通过表示满足表中列出的检查范围，未验证项不计作通过。',
 table(['顺序','检查项','状态','实机证据或缺口','日志'],[(i,r['item'],r['result'],r['detail'],link(r)) for i,r in enumerate(checklist,1)]),
 '## 已安装的 libhybris 共享对象',
 '独立解析使用普通用户、全新进程、RTLD_NOW。进程列仅包含采样时匹配的文件路径。未观察到映射不等于不可用。插件功能须另做端到端验证。',
 table(['共享对象','单独加载','观察到加载的进程'],[(r['path'].split('/usr/lib64/')[1],'通过' if r['direct'] else '缺外部符号','、'.join(r['observed']) or '未观察到') for r in librows]),
 '## Qt 传感器新样本',
 '数字是接收回调中时间戳非零且大于前次的次数，未记录用户动作原始值。两轮亮屏均约 6 秒。',
 table(['传感器','熄屏','亮屏一','亮屏二'],[(k,*(val[k]['increasing'] for val in observations.values())) for k in observations['sensor-awake']]),
 '## 项目原有 80 项','每行是本轮证据的边界。历史表示只有旧记录，保留表示按要求不调整音频。每项完整验收标准见[功能计划](../../../docs/marble-v9-parity-plan.md)。',
 table(['编号','功能','本轮状态','结论','证据'],[(r['id'],r['name'],r['result'],r['detail'],link(r)) for r in features]),
 '## 存在 RPM 校验差异的软件包','[完整差异分类](missing.log)。包括旧开发启动链接、打包元数据和运行期文件权限，需要逐项判断来源。',
 '\n'.join('- `'+k+'`' for k in meta['rpm_mismatches'])]
(d/'ACCEPTANCE.md').write_text('\n\n'.join(results)+'\n')
print(meta['checklist'],meta['project'])
