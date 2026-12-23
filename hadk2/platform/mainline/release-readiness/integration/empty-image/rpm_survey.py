"""Capture the exact private inputs. Ordinary outputs are small and replayable."""
from assemble import *
def source_review(d):
    entries,pins,order,records=catalog(d)
    tags=(1023,1024,1151,1152,1065,5066,5076)
    scripts=[]
    for r in records.values():
        t=read_package(d.parent,r)
        for tag in tags:
            try:parts=t(tag)
            except ValueError:continue
            if not parts or not isinstance(parts[0],str):continue
            for number,part in enumerate(parts):
                if part:scripts.append((r['name']+'.'+str(tag),number,part))
    need(scripts==[tuple(r) for r in json.loads((d/'hooks.json').read_text())],'archive changed')
    need(len(scripts)==187,'reviewed package tags')
    checks={}
    for name in ['dsme-temperature','mce-memory','sensorfw-als','iris-firmware-path']:
        s,=[body for key,i,body in scripts if key=='adaptation-marble-'+name+'.1023']
        checks[name]=dict(script_sha=sha(s.encode()),content_tests=s.count('sha256sum -c -'))
    need(checks['sensorfw-als']['content_tests']==9,'light plugin')
    need(next(s for k,i,s in scripts if k=='adaptation-marble-native-aw88263s.1024')=='systemctl daemon-reload || :','audio hooks changed')
    assert len([1 for k,i,v in scripts if k.startswith('adaptation-marble-init-policy.')])==0
    return dict(bootstrap=29,packages=sum(map(len,order.values())),input_total=sum(v['bytes'] for v in records.values()),
                reviewed_nonempty_script_bodies=len(scripts),header_tags=list(tags),source_table=sha((d/'hooks.json').read_bytes()),
                preinstall=checks,expected_states={k:dict(rows=len(v.splitlines()),sha256=sha(v)) for k,v in entries.items() if k.endswith('.tsv')})
if __name__=='__main__':
    print(json.dumps(source_review(Path(sys.argv[1]).absolute()),sort_keys=True,indent=2))
