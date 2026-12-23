"""Prove a single child commit on the existing Lipstick socket with no parent commit."""
import sys,os,fcntl,re,subprocess,shlex
from pathlib import Path
from region import nt,local
def run(d,tag,binding,mode):
    nt.check(d.name=='live-graphics-20261219' and re.fullmatch(r'nested[0-9]+',tag),'tag')
    log=d/tag
    log.mkdir()
    src=d/'compare2/run.sh'
    nt.check(nt.digest(src)=='e08d2c91321453f1944715dc87450fb82504e287db5a5096df5eeabffc3245dd','harness')
    app=d/'child2/client'
    nt.check(nt.digest(app)=='fd343cdc09b1223a3bcc444ada28196a8a826343107bb6f960fdae9daf9f4854','client')
    nt.check(nt.digest(app.parent/'wayland.c')==nt.digest(local/'sync-client.c'),'source')
    release=d.parent/'graphics-handoff-20261219/rpm4/adaptation-marble-private-turnip-26.1.0-2.aarch64.rpm'
    nt.check(nt.digest(release)=='3ecde7d0cbdd362d288ab38696a4b32d5a01671ae02a5ca85b1980142103ec75','icd')
    s=src.read_text().replace('22e00fd6c32a5ff6cc722bce809846330801894f102dcc60979851c12bb4bd4d  frames',nt.digest(app)+'  frames')
    s=s.replace('EGL_PLATFORM=surfaceless','WAYLAND_DEBUG=client EGL_PLATFORM=wayland MESA_VK_WSI_DEBUG=sw')
    s=s.replace(' cat "$t/tracing_on"', ''' stat -c %d:%i /run/display/wayland-0
 awk '{print $22}' /proc/14607/stat
 cat "$t/tracing_on"''')
    s=s.replace('before=$(state)', '''[ "$boot" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(pidof lipstick)" = 14607 ] && [ "$(awk '{print $22}' /proc/14607/stat)" = 4401 ]
[ "$(stat -c %d:%i /run/display/wayland-0)" = 27:5340 ]
[ "$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_tklock_mode)" = 's "locked"' ]
before=$(state)''')
    s=s.replace('for step in tiny tile cover panel coverds panelds panelclear recheck;','for step in '+{'tiny':'tiny','normal':'cover panel'}[mode]+';')
    s=s[:s.index(' cat "$step.log";head')]+r''' cat "$step.log"
 grep -E 'client_error=| wl_(subcompositor|subsurface|surface|shm_pool)[@#][0-9]+[.](get_subsurface|set_sync|set_desync|create_buffer|attach|damage|commit|destroy)' "$step.err" |cut -c1-179|head -32
 echo "step=$step|rc=$rc"
 if [ "$rc" -ne 0 ] && [ "$rc" -ne 26 ];then grep -viE 'wl_|registry|callback' "$step.err" |tail -7|cut -b1-130;exit 10;fi
 parent=$(sed -n 's/.*|parent=\([0-9]*\)|child=.*/\1/p' "$step.log")
 child=$(sed -n 's/.*|child=\([0-9]*\)|role=.*/\1/p' "$step.log")
 [ -n "$parent" ] && [ -n "$child" ] && [ "$parent" != "$child" ]
 [ "$(grep -Ec "wl_surface[@#]${child}[.]commit" "$step.err")" = 1 ]
 [ "$(grep -Ec "wl_surface[@#]${child}[.]attach" "$step.err")" = 1 ]
 if grep -Eq "wl_surface[@#]${parent}[.](commit|attach)|set_desync|wl_shell_surface|xdg_surface" "$step.err";then exit 35;fi
 grep -Fq 'child=withdrawn|parent_commits=0|screen_capture=0' "$step.log"
 size=$(sed -n 's/.*|size=//p' "$step.log")
 buffer=$(sed -n "s/.*wl_surface[@#]${child}[.]attach(wl_buffer[@#]\([0-9]*\),.*/\1/p" "$step.err")
 [ -n "$buffer" ] && [ -n "$size" ]
 wpx=${size%x*}; hpx=${size#*x}
 grep -Eq "create_buffer\(new id wl_buffer[@#]$buffer, 0, $wpx, $hpx, $((4*wpx)), 0\)" "$step.err"
 echo "wire=$step|size=$size|buffer=$buffer|parent=not-submitted|child=committed|display=off"
 if [ "$rc" = 26 ];then echo "native_attached_size=failed|case=$step";fi
'''+s[s.index(' [ -z "$(tr -d'):]
    subprocess.run(['sh','-n'],input=s,text=True,check=True)
    (log/'run.sh').write_text(s)
    cmd=nt.build.transport(binding)+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','3','55','taskset','-c','0','nice','-n','19','sh','-c',s])]
    with Path(nt.build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        r=nt.build.send_paced(cmd,{'renderer.rpm':release,'frames':app},log)
    t=(r.stdout+r.stderr).decode(errors='replace')+ 'trace_exit='+str(r.returncode)+'\n'
    (log/'run.log').write_text(t)
    print('\n'.join(x for x in t.splitlines() if not re.match(r'^[0-9]+[.]',x))[-2400:])
    print('irq_errors='+str(t.count('AHBERROR')))
    if r.returncode==0 and 'native_attached_size=failed' in t:return 26
    return r.returncode
if __name__=='__main__':
    os.umask(0o077)
    sys.exit(run(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]),sys.argv[4]))
