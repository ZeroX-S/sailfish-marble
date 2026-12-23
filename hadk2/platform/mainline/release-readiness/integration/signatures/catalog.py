#!/usr/bin/env python3
"""Join the exact adopted SFOS release with four independently signed indexes."""
import sys,hashlib,runpy,json,collections,re
from pathlib import Path
here=Path(__file__).resolve().parent
v=runpy.run_path(str(here/'verify.py'))
v['base'].update(apps='https://releases.jolla.com/jolla-apps/5.3.0.26/aarch64/',hotfixes=v['source']+'hotfixes/aarch64/')
v['index_keys'].update(apps='7bd4b772e4d17111a5ffda4b44c9ba7109430e3e0ea9346136d61beb9196bd1e',hotfixes='10e3563471d6efe6a05d0db798b0ea9f13d7038230967e561e7d4a507bb27497')
need=v['need'];exact=v['exact']
def rows(path,sha):
    data=path.read_bytes()
    need(v['sha'](data)==sha,'manifest '+str(path))
    result={}
    for line in data.decode().splitlines():
        vals=line.split('\t')
        need(len(vals)==6 and tuple(vals[:5]) not in result,'NEVRA')
        result[tuple(vals[:5])]=vals[5]
    return result
def catalog(d):
    log=(d/'signed-all.log').read_text()
    exact(log,'trusted_primary='+v['anchor'],'signatures=verified|pinned_phone_key=1|repos=4|rejected=5|new_keys=0')
    need(log.count('[GNUPG:] VALIDSIG ')==4,'signature count')
    need('key_sha256='+v['sha']((d/'known.asc').read_bytes()) in (d/'device.log').read_text().splitlines(),'anchor hash')
    repos={};by_key=collections.defaultdict(list)
    for name,prefix in v['base'].items():
        need((d/(name+'.base')).read_text().strip()==prefix,'origin')
        feed,repos[name]=v['read_index'](d,log,name)
        for url,(evr,h,size) in feed.items():by_key[evr].append((url,name,h,size))
    combined=rows(d.parent/'combined-20261219/reports/lab10-install/installed.tsv','0dddf4736d9d4f14537e8b5d50db84783dc0a2d2c23768101eca4e0193e2364d')
    phone=rows(d.parent/'integration-20261219/installed.tsv','804a9d738832860dfb6db3977b3cb7e8a9a0b98e1af08c85d462b98cd4bfcbb1')
    chosen=[];other=[]
    for key in sorted(set(combined)|set(phone)):
        arr=by_key.get(key,[])
        row=dict(nevra=list(key),combined=combined.get(key),handset=phone.get(key))
        if not arr:
            other.append(row);continue
        need(len(arr)==1,('ambiguous',key,arr))
        url,name,h,size=arr[0]
        need(re.fullmatch(r'[a-zA-Z0-9_+%/.:~-]+',url) and url.startswith(v['base'][name]) and 0<size<=100_000_000,'invalid url or size: '+url)
        row.update(source=url,repo=name,sha256=h,size=size)
        chosen.append(row)
    need(len({x['sha256'] for x in chosen})==len(chosen),'duplicate payloads')
    return dict(repos=repos,release='5.3.0.26',coverage={kind:sum(x[kind]!=None for x in chosen) for kind in ('combined','handset')},
                total_bytes=sum(x['size'] for x in chosen),packages=chosen,unmatched=other)
if __name__=='__main__':print(json.dumps(catalog(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
