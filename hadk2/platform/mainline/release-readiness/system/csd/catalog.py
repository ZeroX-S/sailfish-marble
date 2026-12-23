#!/usr/bin/env python3
"""Data-only projection of the official test catalog. No CSD code is run."""
from trial import *
import csv,configparser,collections
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def once(txt,pat):
    rows=re.findall(pat,txt,re.M)
    need(len(rows)==1,pat)
    return rows[0]
def feature_names(d):
    ref=d.parent/'hadk-after11-20261218/ref'
    impl=check(ref/'ssusysinfo.c','ae9b6b7e0ea4cca6ef55edbeda03cd41f744d7acbbd5c538a815adfecb940c91').decode()
    need('glob("/usr/share/csd/settings.d/*hw-settings*.ini"' in impl and
          'inifile_get(self->cfg_ini, "features", key, 0)' in impl and 'supported = hw_feature_get_fallback(id);' in impl,'ssu behavior')
    raw=check(ref/'hw_feature.c','2e2e26ac06535ca7b85c1f34b85afa2ef747bc461e2079729a94c0a8801ddfc8').decode()
    def body(n):
        t=raw.split('hw_feature_'+n+'_lut[Feature_Count] =\n{')
        need(len(t)==2,n)
        return t[1].split('};',1)[0]
    lookup={v:k for k,v in re.findall(r'\[(Feature_\w+)\]\s*=\s*"(\w+)"',body('csd_key')) if k!='Feature_Invalid'}
    truth=re.findall(r'\[(Feature_\w+)\]\s*=\s*true',body('fallback'))
    default={key for key,value in lookup.items() if value in truth}
    need(default=={'Reboot','Suspend'},'fallback')
    explicit=[]
    for raw in textfiles(d):
        cfg=configparser.ConfigParser()
        cfg.optionxform=str
        cfg.read_string(raw)
        need(all(value=='1' for value in cfg['features'].values()),'explicit values')
        explicit.append(list(cfg['features']))
    flags=set(sum(explicit,[]))|default
    need(len(flags)==22 and flags<=set(lookup),'SSU features')
    return lookup,default,explicit
def verify_view(d,log):
    lookup,defaults,sources=feature_names(d)
    flags=set(sum(sources,[]))|defaults
    keys='Key_PowerOff,Key_VolumeDown,Key_VolumeUp,'
    def names(fs):return ''.join(s+',' for s in sorted(lookup[x] for x in fs))
    need(once(log,'^expected=(.+)$')==names(flags)+'|keys='+keys,'baseline')
    need(once(log,'^empty=(.+)$')==names(defaults)+'|keys=','fallback only')
    active=set(defaults)
    full=[]
    for i,(file,group) in enumerate(zip(FILES,sources)):
        active.update(group)
        need(once(log,r'^merge='+re.escape(file)+r'\|features=(.+)$')==names(active)+'|keys='+(keys if i else ''),'merge')
        full.append(len(active))
    need(len(re.findall(r'^(?:minus|fallback)=',log,re.M))==22 and full==[4,6,22],'steps')
    for f in flags:
        tag='fallback' if f in defaults else 'minus'
        need(once(log,'^'+tag+'='+f+r'\|features=(.+)$')==names(flags-{f})+'|keys='+keys,f)
    need('view_replay=pass|edited_production=0|explicit=20|fallback=2' in log.splitlines(),'finish')
    return sorted(lookup[x] for x in flags)
def read_models(d):
    path=tool(d)
    def from_rpm(file,h):
        txt=subprocess.check_output(['tar','-xOf',str(path),'./usr/share/csd/pages/'+file],timeout=6)
        need(sha(txt)==h,file);return txt.decode()
    s=from_rpm('TestCaseListModel.qml','4a240e62fe32ae9dc587be36a64c43140ded61a98becb3a96c90c583efe321a9')
    other=from_rpm('RunInTestPage.qml','4d584e535209e41e54ed878229b2bd62de2ddd77b64d7b13a434e19c92b96444')
    need('DisabledRunInTests' in other and 'Features.runInTestEnabled(url)' in s and 'Features.factoryTestEnabled(url)' in s,'native filters')
    def field(name):
        raw=once(s,'property var '+name+r': ([\[\{][\s\S]*?\n    [\]\}])')
        return json.loads(re.sub(r',\s*}', '}',raw.replace('undefined','null')))
    names=field('urls');regular=field('mapping');runin=field('alternativeMapping');automatic=field('autoMapping')
    need(len(set(names))==len(names)==61 and set(names)==set(regular)|set(runin),'test coverage')
    need(len(automatic)==16 and set(automatic)<=set(regular) and set(automatic.values())=={'1'},'auto')
    need(len(regular)==59 and len(runin)==3 and len(set(names)-set(regular))==2,'variants')
    files=subprocess.check_output(['tar','-tf',str(path)],timeout=6)
    need(files==check(d/'files.txt','9cda1b1c210f8befc1e60ab957f2fdcb611da62134765fa7f091a3bc2e3804ad'),'inventory')
    for t in names:need(('./usr/share/csd/pages/testToolPages/'+t+'.qml') in files.decode().splitlines(),t)
    need('/settings.d/' not in files.decode(),'unexpected shipped policy')
    return names,regular,runin,automatic
def match(requirements,flags):
    if not requirements:return False
    need(len(requirements) in (1,2),'arity')
    every=requirements[0] or []
    either=requirements[1] if len(requirements)>1 else []
    need(every or either,'empty')
    return set(every)<=flags and (not either or bool(flags & set(either)))
def detail(d):
    lookup,defaults,sources=feature_names(d)
    cfg=set(sum(sources,[]))
    groups={}
    ids={row['id'] for row in csv.DictReader((here.parents[2]/'parity/features.tsv').open(),delimiter='\t')}
    need(len(ids)==80,'project')
    for group in csv.DictReader((here/'groups.tsv').open(),delimiter='\t'):
        for key in group['tests'].split():
            need(key not in groups and set(group['project'].split(','))<=ids|{'-'},key)
            groups[key]=(group['project'],group['condition'])
    names,regular,runin,automatic=read_models(d)
    rows=[]
    def desc(expr):
        if not expr:return '-'
        return ' & '.join(expr[0]) if expr[0] else ' / '.join(expr[1])
    for t in names:
        key=t.removeprefix('Verification')
        targets,condition=groups.pop(key)
        primary=regular.get(t);alternative=runin.get(t)
        possible=match(primary,cfg)
        alt=match(alternative,cfg)
        row={'test':key,'project':targets,'requires':desc(primary),'alternative':desc(alternative),
             'explicit':possible,'ssu_default_only':not possible and match(primary,cfg|defaults),
             'runin_if_enabled':possible or alt,'auto_if_enabled':possible and t in automatic,
             'action':'hold','reason':condition}
        rows.append(row)
    need(not groups,'leftover groups')
    return rows
def emit(rows):
    lines=['# Marble CSD 配置对照','',
       '仅供配置审阅。未加载 CSD，没有工厂、老化或自动执行授权。系统 SSU 中的两项默认值单列。每行均暂停执行。','',
       '以下使用包内测试短名，& 表示全部满足，/ 表示任一满足。普通列只看设备的显式声明。老化列允许备用条件，自动列还需在自动清单中。已声明的条件不代表 CSD 实际启用，也不代表检测通过。','',
       '| 测试 | 项目参考 | 普通条件 | 老化备用 | 普通 | 老化 | 自动 | 试验条件和保留原因 |',
       '|---|---|---|---|---|---|---|---|']
    for r in rows:
        flags=['满足' if r[k] else '默认' if r['ssu_default_only'] and k!='auto_if_enabled' else '—'
               for k in ('explicit','runin_if_enabled','auto_if_enabled')]
        lines.append('| '+' | '.join([r['test'],r['project'],r['requires'],r['alternative']]+flags+[r['reason']])+' |')
    return '\n'.join(lines)+'\n'
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    rows=detail(d)
    if sys.argv[2:]==['--md']:sys.stdout.write(emit(rows))
    else:print(json.dumps(rows,sort_keys=True,indent=2,ensure_ascii=False))
