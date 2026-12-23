"""Map hashes of all divergent copies to the revision actually used at run time."""
from pathlib import Path
from collections import defaultdict
import sys,json,hashlib

d=Path(sys.argv[1]).resolve()
old=Path(sys.argv[2]).resolve()
def require(ok,m):
 if not ok:raise SystemExit(m)
def key(p): return Path(p).name[:-3].replace('-','_')
def check(n,h):
 data=(old/n).read_bytes()
 require(hashlib.sha256(data).hexdigest()==h,n)
 return data.decode()
files=json.loads(check('module-summary.json','50bd0d5c5794fae0fa6df6d31837c1ed02aabcfaf857ed5b9ff85adbbae9017b'))['modules']
rows=check('modules.log','9b0ea1320d950ccfe831aaa131bb03556391f64cc5d0207489d1717d32a2361f').splitlines()
allpaths={s[66:]:s[:64] for s in rows if s[64:66]=='  ' and s.endswith('.ko')}
live={rec['module']:rec for rec in files}
providers=defaultdict(list)
for line in (d/'current-boundaries.log').read_text().splitlines():
 if line.startswith('payload|'):
  _,name,h=line.split('|')
  require(allpaths.get(name)==h,name)
  providers[key(name)].append((h,name))
issues=json.loads((d/'guards.json').read_text())['divergent_sources']
results={}
for mod in issues:
 r=live[mod]
 active={allpaths[p] for p in r['matching_other_paths']}
 require(len(active)==1 and not r['matched_release'],mod)
 chosen=next(iter(active))
 sources=[path for h,path in providers[mod] if h==chosen]
 require(len(sources)==1,mod)
 chosen_file=sources[0]
 if mod=='ov64b40':prefix='/usr/libexec/marble-native-camera-hal/runtime/modules/'
 elif mod=='snd_soc_lpass_tx_macro':prefix='/usr/share/marble-official/audio/modules/'
 else:prefix='/usr/share/marble-native-aw88263s/'
 require(chosen_file.startswith(prefix),chosen_file)
 results[mod]=dict(build_id=r['build_id'],chosen=chosen_file,sha256=chosen,others=[p for h,p in providers[mod] if h!=chosen])
for path in ('evdev.ko','gpu/msm_kgsl.ko'):
 src='/var/lib/marble-halium/hwc2/assets/'+path
 other='/run/marble-hwc2-prepare/'+path
 require(allpaths[src]==allpaths[other],src)
 require(allpaths[src]==allpaths['./'+live[key(path)]['matched_release']],path)
print(json.dumps(dict(active_providers=results,hwc_paths=2,checked=8,device_changed=False),indent=2))
