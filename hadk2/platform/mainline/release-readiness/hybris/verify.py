"""Check physical-device A/B isolation and gralloc roundtrip evidence."""
from pathlib import Path
import hashlib,json,sys,re
def require(value,msg):
    if not value:raise ValueError(msg)
def verify(d):
    def lines(path):
        return (d/path).read_text().splitlines()
    raw=lines('ab1.log')
    boot=next(x for x in raw if x.startswith('boot='))
    target='/usr/lib64/libhybris-platformcommon.so.1.0.0'
    results={}
    refs={'hybris_gralloc_'+x for x in ('lock','unlock','allocate','import_buffer','release')}
    qt='/usr/lib64/qt5/plugins/platforms/libhwcomposer.so'
    previous=None
    for mode in ('stock','baseline','fixed'):
        start=raw.index('mode='+mode)
        end=next(i for i,x in enumerate(raw) if x.startswith('summary='+mode+'|'))
        s=raw[start:end]
        failed=0 if mode=='fixed' else 1
        require(f'missing={5*failed}|ldd_rc=0' in s,mode+' relocations')
        entries=[x.split('|')[1:] for x in s if x.startswith('result|')]
        require(len(entries)==len(dict(entries))==21,mode+' count')
        if previous:require(previous==set(dict(entries)),mode+' inventory')
        previous=set(dict(entries))
        require(all(int(rc)==(failed if path==target else 0) for path,rc in entries),mode)
        require('load|'+qt+'|ok' in s,mode+' qt')
        providers={qt,'/usr/lib64/libhybris/eglplatform_hwcomposer.so','/usr/lib64/libhybris/eglplatform_wayland.so'}
        if not failed:providers.add(target)
        for parent in providers:
            seen=[l.split('|')[2:] for l in s if l.startswith('provider|'+parent+'|')]
            require({sym for sym,lib in seen if lib.startswith('/usr/lib64/libgralloc.so.1')}==refs,(mode,parent,seen))
        require(raw[end]==f'summary={mode}|ok={21-failed}|failed={failed}',mode+' summary')
        results[mode]=dict(ready=21-failed,errors=failed,missing_gralloc_symbols=5*failed)
    require('dispatch=pass|cycles=64|window_size=192|buffer_size=168|destroyed=128' in raw,'dispatch')
    require('stock_restoration_rc=0' in raw and 'isolated_libhybris=ready|real_packages_unchanged=6' in raw,'isolation')
    test=lines('buffer.log')
    require(boot in test and 'buffer_provider=libgralloc|entry=platformcommon|resolved=7' in test,'buffer')
    require('clean_exit=0' in test and sum(l.startswith('buffer=pass|') for l in test)==2,'buffer count')
    cases=[(64,64,64),(103,67,128)]
    for w,h,p in cases:
        require(f'buffer=pass|dims={w}x{h}|stride={p}|pixels={w*h}|releases=2' in test,'buffer content')
    before,after=[set(lines(n+'.so.needed')) for n in ('baseline','fixed')]
    require(after==before|{'libgralloc.so.1'} and len(before)+1==len(after),'link delta')
    require(len(lines('fixed.so.exports'))==56,'exports')
    for path in ('ab1.log','buffer.log'):
        require(any(x.startswith('phone_probe_exit=0|') for x in lines(path)),path)
    return dict(boot=boot[5:],tests=results,window_cycles=64,exports=56,additional_needed=sorted(after-before),
                pixels_checked=sum(w*h for w,h,_ in cases),isolated=True,installed=False,
                production_unresolved=5,new_display_started=False,full_abi_acceptance=False)
if __name__=='__main__': print(json.dumps(verify(Path(sys.argv[1])),indent=2))
