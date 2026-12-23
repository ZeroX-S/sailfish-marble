"""Prepare or verify a locked-panel observation after a separately approved MCE start.
Never remotely execute anything. The default is an offline negative control.
"""
from pathlib import Path
import sys,re,json,subprocess,os
from private import src,need,sha,rep
from check import BOOT,items,timing
from offset import offset

HERE=Path(__file__).resolve().parent
CANDIDATE='a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d'
def command(d):
    elf=(d.parent/'sensor-events-20261219/build14/mce-private').read_bytes()
    need(sha(elf)==CANDIDATE,'binary provenance')
    writer=offset(elf)
    need(writer=='0x4619c','brightness writer')
    program=(src/'sequence.sh').read_text()
    program=rep(program,'action=inspect','action=locked')
    program=rep(program,'[ "$m" = 335 ]','''[ "$m" -gt 1 ] && [ "$m" != 335 ]
[ "$(pidof lipstick):$(pidof sensorfwd):$(pidof pulseaudio):$(pidof dsme-server)" = 14607:28900:14539:328 ]
[ "$(systemctl show mce.service -p NeedDaemonReload --value)" = no ]
[ "$(systemctl show mce.service -p NRestarts --value)" = 0 ]''')
    program=rep(program,'file=/usr/libexec/marble-official/mce/mce','file=/usr/libexec/marble-als/mce')
    program=rep(program,'0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e',CANDIDATE)
    need(program.count('$') and program.count('0x3d0f0')==2,'probe pair')
    program=program.replace('0x3d0f0',writer)
    program=rep(program,'  echo "sample=$now|power=$blank|driver=$v"','''  echo "sample=$now|power=$blank|driver=$v"
  if [ "$n" = 8 ] || [ "$n" = 12 ];then
    echo "lux=$(busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager/alssensor local.ALSSensor lux)"
  fi''')
    program=rep(program,'safe ||exit 22','''safe ||exit 22
[ "$(pidof mce)" = "$m" ] && [ "$(pidof lipstick)" = 14607 ] && [ "$(pidof pulseaudio)" = 14539 ]''')
    program='(\n'+(HERE/'activation.sh').read_text()+'\n) || exit 78\n'+program
    # Do not suppress set -e inside the readiness subshell.
    program='set -eu\n'+rep(program,') || exit 78\n#!/bin/sh',')\n#!/bin/sh')
    need('systemctl restart' not in program and program.count('req_display_state_on')==1 and
         program.count('req_display_state_off')==1,'screen-only scope')
    subprocess.run(['sh','-n'],input=program,text=True,check=True)
    return program
def panel(text):
    items(text,'cleanup=0|panel=4|lock=s "locked"|global=0|active_probes=0','tracer=nop|enabled=0|uprobes=0')
    need(text.count('trace_loss=0\n')==2,'loss')
    steps=sorted((round(float(t)*1e6),x) for t,x in re.findall(r'^(\d+[.]\d{6}) (.+)$',text,re.M))
    def single(label):
        result,=[ts for ts,k in steps if k==label]
        return result
    on=single('phase=on');off=single('phase=off')
    host=single('msm_dsi_host_power_on issuer=driver')
    enable=single('drm_panel_enable issuer=driver')
    disable=single('drm_panel_disable issuer=driver')
    zero=single('level=0')
    need(on<host<single('drm_panel_prepare issuer=driver')<enable<off<zero<disable<
         single('msm_dsi_host_power_off issuer=driver'),'panel phases')
    writes=[(ts,int(k[6:])) for ts,k in steps if k.startswith('level=')]
    results=[(ts,k) for ts,k in steps if k.startswith('ok=')]
    need(len(writes)>=4 and len(writes)==len(results),'writer coverage')
    need(enable<writes[0][0]<off and writes[-1][0]==zero,'pre-write before panel enable')
    for idx,((ts,level),(last,rc)) in enumerate(zip(writes,results,strict=True)):
        stop=writes[idx+1][0] if idx+1<len(writes) else disable
        need(ts<last<stop and rc=='ok=1' and 0<=level<=4095,'write response')
        observed=[k for t,k in steps if ts<t<last and k.endswith('issuer=mce')]
        need(observed[:2]==['backlight_device_set_brightness issuer=mce','xiaomi_m16t_bl_update_status issuer=mce']
             and 'dsi_host_transfer issuer=mce' in observed[2:],'missing hardware dispatch')
    actual=re.findall(r'^sample=[\d.]+\|power=([04])\|driver=(\d+)$',text,re.M)
    bright={v for ts,v in writes if ts<off and v>0}
    need(len(actual)==12 and bright and any(k=='0' and int(v)==max(bright) for k,v in actual),'backlight sample')
    need(all(k=='0' or int(v)==0 for k,v in actual),'early nonzero brightness')
    return dict(writes=len(writes),first_level=writes[0][1],peak=max(bright),first_after_enable_us=writes[0][0]-enable)
def actual(text):
    pid,=re.findall(r'^boot='+BOOT+r'\|mce=(\d+)\|lipstick=14607\|sensor=28900\|pulse=14539\|dsme=328$',text,re.M)
    need(pid!='335' and int(pid)>1,'original service')
    items(text,'unmet=0|end='+BOOT,'piece=display|state=active','piece=policy|state=active',
          'piece=memory|state=active','|watchers=2\n','|kernel=9|mce='+pid+'|action=locked')
    info=panel(text)
    info.update(mce_pid=int(pid),nonzero_lux_accepted=False)
    return info
def offline(d):
    old=(d.parent/'brightness-20261219/wake-trace-20261219-191015.log').read_text()
    baseline=timing(old)
    try:panel(old)
    except ValueError as e:need('pre-write' in str(e),'expected failure')
    else:raise ValueError('old trace accepted')
    # Only parser tests. Remove the known rejected write and its three driver
    # calls in memory, without creating or accepting an alternative live log.
    fake='\n'.join(s for s in old.splitlines() if not re.match(r'^82338[.]965[0-9]+ ',s))+'\n'
    fake=re.sub(r'\|power=4\|driver=1\n','|power=4|driver=0\n',fake)
    shape=panel(fake)
    need(shape['writes']==baseline['write_count']-1,'control')
    cases=[fake.replace(k,v,1) for k,v in [('ok=1','ok=0'),('trace_loss=0','trace_loss=1'),
        ('cleanup=0','cleanup=1'),('driver=0','driver=1'),('phase=off','missing=off'),
        ('drm_panel_enable issuer=driver','missing'),('backlight_device_set_brightness issuer=mce','missing')]]
    for text in cases:
        try:panel(text)
        except ValueError:continue
        raise ValueError('incomplete observation accepted')
    try:actual(fake)
    except ValueError:pass
    else:raise ValueError('fake trace accepted as physical result')
    return dict(probe=sha(command(d).encode()),old_lead_us=baseline['write_lead_us'],old_trace_rejected=True,
                invalid_controls=len(cases),old_pid_rejected=True,tested_new_panel=False)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    if sys.argv[2:]==['--emit-locked']:
        print(command(d),end='')
    elif len(sys.argv)==4 and sys.argv[2]=='--evaluate':
        print(json.dumps(actual(Path(sys.argv[3]).read_text()),sort_keys=True,indent=2))
    else:
        need(len(sys.argv)==2,'arguments')
        print(json.dumps(offline(d),sort_keys=True,indent=2))
