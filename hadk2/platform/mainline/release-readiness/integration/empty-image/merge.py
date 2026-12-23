"""Map the installed files onto the verified trial configuration."""
from receive import *
from material import ETC,SLOT,HAL,LAUNCH,HOLD
from rpmfiles import read_package, files as rpm_files
def extra(d):
    t=directory(d)
    plan=json.loads(checked(t/'trial-layout.json','9159b50c5cd15333664a4a3eaa8c6d4f9960e5c942b7285b1909943dcdba92fc'))
    raw=checked(t/'manifest.json','cd088ba1f32bd73539b435b675e17dae140f7aeef74a85f2636fc124c72d8dbf')
    controls=json.loads(raw)
    profile=plan['profile']
    data={f:(here/f).read_bytes() for f in ['combined.sh','prepare-files.sh','validate.sh','android.sh']}
    def sums(values):
        return ''.join(v+'  '+p[1:]+'\n' for p,v in sorted(values.items())).encode()
    data['before.sha256']=sums({**plan['payload_sha256'],**plan['required_targets']})
    data['links']=''.join(k[1:]+' '+v+'\n' for k,v in sorted({**profile['mask'],**profile['wants']}.items())).encode()
    data['regular']=''.join(k[1:]+'\n' for k in sorted(profile['files'])).encode()
    for k,v in profile['files'].items():data['settings'+k]=v.encode()
    need(len(profile['files'])==4 and len(profile['wants'])==14 and len(profile['mask'])==13,'profile contents')
    data['after.sha256']=sums({k:v['digest'] for k,v in controls['root_files'].items()})
    data['guard']=checked(t/'derived/guard','f12b1c9e0b067e19fe04430c2b5f7c875332b9adfd3e054e2802068e4d6277c0')
    data['cmdline']=cmdline(t)+b'\n'
    data['bootargs']=cmdline(t)+b'\0'
    data['defaults.sha256']=sums(json.loads(checked(d.parent/'standalone-20261219/defaults.json','85a1aa94821da477464277beb7e26e77938a59d18016cce4467969d81921d02f'))['expected_new_root'])
    from storage import derived
    extra,report=derived(d)
    for k,v in extra.items():
        need(v==(d/'storage'/k).read_bytes(),'validated revision')
        data[k]=v
    for f in ['layers.sh','publish-test.sh','test-storage.sh','configure.sh']:
        data[f]=(here/f).read_bytes()
    data.update(roundtrip(d))
    return data

def roundtrip(d):
    import stat
    t=directory(d);w=d.parent
    old=json.loads(checked(w/'standalone-20261219/inventory.json','2a410b71ed446357eeeee205076917ba1e2d128ee8d2fced05cbd87f2d556e56'))
    current=json.loads(checked(t/'clean-inputs/inventory.json',PIN))
    def index(items):return {r['name']:r for r in items['assembly']}
    a,b=index(old),index(current)
    fresh={'adaptation-marble-'+v for v in ['dsme-temperature','usb-modes','sensorfw-als','init-policy']}
    need(set(b)-set(a)=={'adaptation-marble-init-policy'} and len(a)==794 and len(b)==795,'recipe membership')
    need({k for k in b if b[k]['header']!=a.get(k,{}).get('header')}==fresh,'changes')
    prior=checked(w/'standalone-20261219/results/standalone/root3-report/installed.tsv','dd66de7a3044ace1324c96cf44e1a4d8507281a5f877cbdd74be023199e2a3bf')
    data={'previous.tsv':prior,'roundtrip.sh':(here/'roundtrip.sh').read_bytes()}
    oldsum=[];updates=[]
    for mode,records in [('previous',a),('installed',b)]:
        hashes=[]
        for k in sorted(fresh&set(records)):
            r=records[k]
            f=checked(w/r['relative'],r['sha256'])
            if mode=='previous':
                data['previous/'+k+'.rpm']=f
                oldsum.append(sha(f)+'  '+k+'.rpm\n')
            else:updates.append('/packages/'+sha(f)+'.rpm\n')
            tags=read_package(w,r)
            for path,m,link,h,flags in rpm_files(tags):
                if stat.S_ISREG(m) and not flags&64:
                    need(len(h)==64 and path.startswith('/'),path)
                    hashes.append(h+'  '+path[1:]+'\n')
        data[mode+'.digests']=''.join(sorted(hashes)).encode()
    data['update.lst']=''.join(updates).encode()
    data['previous.sha256']=''.join(oldsum).encode()
    return data
