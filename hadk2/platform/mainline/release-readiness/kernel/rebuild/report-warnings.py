"""Read-only reconciliation of old HADK diagnostics without waiving a check."""
import json,sys,re,csv,collections
from pathlib import Path
n=Path(sys.argv[1])
cfg=(n/'obj/.config').read_text()
check=(n/'check.log').read_text()
assert not re.findall('^ERROR',check,re.M)
warnings=re.findall(r'^WARNING: (CONFIG_\w+) is invalid',check,re.M)
notes=list(csv.DictReader(Path(__file__).with_name('config-notes.tsv').open(),delimiter='\t'))
assert len(warnings)==len(set(warnings))==len(notes)==26
assert sorted(warnings)==sorted(r['name'] for r in notes)
opts=dict(re.findall(r'^(CONFIG_\w+)=(.+)$',cfg,re.M))
for k in ('ARM64','64BIT','MEMCG','AUTOFS_FS','NFS_V4','SWAP','PSI','OVERLAY_FS','MODVERSIONS'):
    assert opts.get('CONFIG_'+k)=='y',k
assert opts['CONFIG_RTC_DRV_PM8XXX']=='m'
for r in notes:
    name=r['name']
    val=opts.get(name,'n' if '# '+name+' is not set' in cfg else '无对应已解析配置')
    if r['group']=='模块': assert val=='m',r
    r['value']=val
groups=collections.Counter(r['group'] for r in notes)
out=['# 新 ABI 候选的 26 项配置警告','',
     '检查范围为 7.2.8-marble-hadk1 的已解析配置。当前设备运行配置仍为 21 个错误和 59 个警告。[原始检查结果](check.log)中的警告全部保留，以下是工程分析，没有修改检查器或作整机豁免。','',
     '、'.join(f'{k} {v} 项' for k,v in groups.items()),'',
     '| 内核选项 | 解析值 | 分类 | 结论和剩余验证 |','|---|---|---|---|']
for r in notes:out.append('| {name} | {value} | {group} | {note} |'.format(**r))
(n/'WARNINGS.md').write_text('\n'.join(out)+'\n')
(n/'warnings.json').write_text(json.dumps(dict(groups=groups,items=notes),indent=2,ensure_ascii=False)+'\n')
print(dict(groups))
