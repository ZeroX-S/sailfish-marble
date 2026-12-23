#!/usr/bin/env python3
"""Require consecutive records from kernel start through handoff on hadk2.
This only judges evidence from the early reader. It does not approve a boot."""
import argparse,sys,uuid,re,json
from pathlib import Path
APP='7d34e52527f4242472bd38e99c56b77b01408ae16233e4fdc9bfa6ff2daac804'
UNIT='9f9dce57da65277f316cbb53693064d68e1afd592c44ad2a0b09ffd6744f93c2'
FIELDS='schema boot phase begin_us until_us first last start_us last_us records kernel missing overrun backwards version board panic ahb pm adc watchdog iris blocked high severe'.split()
PHASES=('begin','switch','follow')
ERRORS=('panic','ahb','pm','adc','watchdog','iris','blocked','high','severe')
def need(ok,reason):
    if not ok:raise ValueError(reason)
def parse(row,boot,phase):
    need(len(row)<=768,'record too long')
    pairs=[term.split('=',1) for term in row.split('|')]
    need(all(len(x)==2 for x in pairs) and [k for k,v in pairs]==FIELDS,'malformed or duplicate fields')
    out=dict(pairs)
    need(out['schema']=='marble-kmsg-1' and out['boot']==boot and out['phase']==phase,'phase, schema or boot')
    for k in FIELDS[3:]:
        need(re.fullmatch(r'0|[1-9][0-9]{0,19}',out[k]) and int(out[k])<2**64,k)
        out[k]=int(out[k])
    n=out['records']
    need(0<n<32768 and out['last']+1==out['first']+n+out['missing'],'sequence range')
    need(out['start_us']<=out['last_us']<=out['until_us']+1000000 and
         out['begin_us']<=out['until_us'],'window times')
    need(out['kernel']<=n and out['severe']<=out['high']<=out['kernel'],'priority counts')
    for key in ERRORS+('version','board','backwards'):need(out[key]<=n,key)
    return out
def assess(rows,boot,started,finished):
    need(len(rows)==3 and str(uuid.UUID(boot))==boot,'input shape')
    stages=[parse(row,boot,phase) for row,phase in zip(rows,PHASES)]
    head,pivot,last=stages
    need(0<started<finished,'display handoff')
    for a,b in zip(stages,stages[1:]):
        need(a['until_us']<=b['begin_us'] and a['first']<=b['first'] and a['last']<=b['last'],'order')
        need(a['start_us']<=b['start_us'] and a['last_us']<=b['last_us'],'clock order')
        for k,ts in (('first','start_us'),('last','last_us')):
            if a[k]==b[k]:need(a[ts]==b[ts],'record clock mismatch')
    # Do not add overlapping record counts. An error in any window remains
    # visible. Prefixes dropped before the first sample are not recoverable.
    coverage={
        'from_zero':head['first']==0 and head['start_us']<=500000,
        'kernel_and_board':head['version']==head['board']==1,
        'precedes_display':pivot['until_us']<=started,
        'bounded_snapshots':all(x['until_us']-x['begin_us']<=2000000 for x in (head,pivot)),
        'no_reader_loss':all(x['missing']==x['overrun']==x['backwards']==0 for x in stages),
        'no_gaps':all(b['first']<=a['last']+1 for a,b in zip(stages,stages[1:])),
        'through_handoff':last['begin_us']<=finished<=last['until_us'] and 95000000<=last['until_us']<=100000000,
        'kernel_records':all(x['kernel']>0 for x in stages)}
    problems={x['phase']:{k:x[k] for k in ERRORS if x[k]} for x in stages}
    bad=[name for name,value in coverage.items() if not value]
    return dict(boot=boot,first=head['first'],last=last['last'],coverage=coverage,missing_checks=bad,
        complete=not bad,flagged=problems,clean=not any(problems.values()),ready=not bad and not any(problems.values()))
def evaluate(blob,previous):
    need(str(uuid.UUID(previous))==previous,'previous id')
    lines=blob.splitlines()
    need(len(lines)==12,'missing or extra lines')
    match=re.fullmatch(r'boot=([a-f0-9-]+)\|kernel=7\.2\.8-marble-hadk2\|os=5\.3\.0\.26',lines[0])
    need(match,'wrong device build')
    boot=match[1]
    need(boot!=previous and lines[-1]=='end='+boot,'unchanged boot or mismatched end')
    need(lines[1:3]==[APP+'  /run/marble-early-log/reader',UNIT+'  /run/systemd/system/marble-early-log.service'],'reader or unit drift')
    service=re.fullmatch(r'service=successful\|start=([1-9]\d*)\|stop=([1-9]\d*)',lines[3])
    need(service,'missing service')
    window=parse(lines[6],boot,'follow')
    need(int(service[1])<=window['begin_us']<=window['until_us']<=int(service[2]) and
         int(service[2])-int(service[1])<=104000000,'service clock')
    values={}
    for ln in lines[7:-1]:
        m=re.fullmatch(r'(started_ms|finished_ms|lit_samples|visible_samples)=([1-9]\d{0,14})',ln)
        need(m and m[1] not in values,'display summary')
        values[m[1]]=int(m[2])
    need(values['lit_samples']==values['visible_samples'],'inconsistent scanout')
    return assess(lines[4:7],boot,values['started_ms']*1000,values['finished_ms']*1000)
if __name__=='__main__':
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument('file',type=Path)
    cli.add_argument('--previous',required=True)
    a=cli.parse_args()
    try:report=evaluate(a.file.read_text(),a.previous)
    except (OSError,ValueError) as err:
        print('early_log=invalid|reason='+str(err),file=sys.stderr);sys.exit(2)
    print(json.dumps(report,sort_keys=True,indent=2))
    sys.exit(0 if report['ready'] else 1)
