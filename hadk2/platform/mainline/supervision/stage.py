from trial import *
def render_stage(d,mode):
    need(mode in ('check','stage','undo','verify'),'mode')
    raw,script=render(d)
    need((d/'trial2.tar').read_bytes()==raw and (d/'trial2.sh').read_text()==script,'private transaction')
    run=(d/'trial2.log').read_text()
    for key in ['guard=modem|normal=1|reversions=3|restored=3','exit_cases=passed','invalid_role=rejected','restored=798|actual_install=0|tests=0','cleanup=0|screen=4','phone_probe_exit=0']:need(key in run,key)
    need(run.count('guard=')==5 and run.count('lifecycle=')==9,'cases')
    originals={}
    group=build(d)
    for name in unitmap:
        for ln in group[name+'.sha256'].decode().splitlines():
            h,k=ln.split('  ')
            if not k.startswith(prefix+'/'):originals[k]=h
    hardware=(d/'providers-20261219-200331.log').read_text()
    for u in unitmap.values():
        path='/etc/systemd/system/'+u+'.service'
        h,=re.findall(r'^([0-9a-f]{64})  '+re.escape(path)+'$',hardware,re.M)
        originals[path]=h
    need(len(originals)==14,'pins')
    files='\n'.join(sorted([prefix,*paths(group)]))
    stamps='\n'.join(h+'  '+k for k,h in sorted(originals.items()))
    s=(here/'common.sh').read_text().replace('done_test(){\n rc=$?','done_test(){\n rc=${1:-$?}')
    s+=(here/'stage.sh').read_text().replace('CHOOSE_MODE',mode).replace('EXPECTED_PATHS',files).replace('EXPECTED_ORIGINAL',stamps)
    need(not re.search(r'systemctl\s+(?:stop|start|restart|reload|daemon-reload)|\b(?:insmod|rmmod|reboot)\b',s),'only stage')
    checksh(s)
    return s
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(d.name=='supervision-20261219','folder')
    print(render_stage(d,sys.argv[2] if len(sys.argv)>2 else 'check'),end='')
