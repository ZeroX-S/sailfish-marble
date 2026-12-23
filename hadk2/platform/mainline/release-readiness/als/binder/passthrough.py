#!/usr/bin/env python3
"""One observed Binder event through a disposable, independent private channel."""
import os,io,tarfile,re,sys,subprocess
from pathlib import Path
from compose import here,need,compose,sha
src=here.parent/'events'
sys.path.insert(0,str(src))
from prepare import PIN
from policy_trial import replace,verify_files,CHANNEL,QT
CLIENT='6e62fd6aa2874cc7661dbb74c7f1845fa7ecdefacf41b75978c2590dd0478db8'
def bundle(d,version):
    need(version in ('control','candidate','channel'),'version')
    prev=d.parent/'sensor-events-20261219'
    files=verify_files(prev)
    script,_=compose(d)
    need((d/'events2.sh').read_text()==script,'trace changes')
    parts={'client':(d/'client1/als-session').read_bytes(),'pass-sample.sh':(here/'pass-sample.sh').read_bytes(),
           'Sensors.conf':(here.parents[3]/'sensors/marble-qt-sensors.conf').read_bytes()}
    need(sha(parts['client'])==CLIENT,'client')
    for name in ('libmarblealsadaptor-qt5.so','light-reader'):
        byte=(prev/'build8'/name).read_bytes();need(sha(byte)==PIN[name],name)
        parts[name]=byte
    for path in (CHANNEL,QT):
        name=Path(path).name
        byte=subprocess.check_output(['bsdtar','-xOf',prev/'build16/current.rpm','.'+path],timeout=3)
        need(sha(byte)==PIN[name] and files['current.rpm'],'RPM output')
        parts[name]=byte
    mode={'candidate':'both','control':'stock','channel':'patched'}[version]
    body=(src/'inner.sh').read_text()
    body=replace(body,'if [ "$mode" = both ] || [ "$mode" = prior ];then sessions=2;fi','')
    body=replace(body,'/run/light-reader 2400','/run/light-reader 6800')
    body=replace(body,'for n in 1 2 3;do','for n in $(seq 1 12);do')
    body=replace(body,'sleep .31','sleep .43')
    body=replace(body,'ssc_plugin=1','snapshot_adaptor=1')
    body=replace(body,'echo "private_client_uid=','''channel_inode=$(stat -Lc %i /usr/lib64/sensord-qt5/libalssensor-qt5.so)
 awk -v i="$channel_inode" '$5==i && $2~/x/ && $6~/libalssensor-qt5.so$/ {yes=1} END{exit !yes}' /proc/"$fw"/maps
 echo "private_client_uid=''')
    parts['inner.sh']=body.encode()
    view=(src/'view.sh').read_text()
    view=replace(view,'/run/marble-als-live.????????','/run/marble-als-session.????????')
    view=replace(view,'both|absent) cp libalssensor','both|absent|patched) cp libalssensor')
    parts['view.sh']=view.encode()
    outer=(src/'outer.sh').read_text()
    outer=replace(outer,'/run/marble-als-live.????????','/run/marble-als-session.????????')
    outer=replace(outer,'# production sensor queue. Only the separate unprivileged helper needs QRTR.',
                  '# production queue. The helper forwards two numeric fields only.')
    outer=replace(outer,'chmod 711 "$base" lib','chmod 711 "$base"')
    outer=replace(outer,'chmod 755 als-worker lib/* light-reader','chmod 755 pass-sample.sh light-reader')
    outer=replace(outer,' LD_LIBRARY_PATH="$base/lib" MARBLE_ALS_TRACE=1 "$base/als-worker"', ' /bin/sh "$base/pass-sample.sh" "$base/reading"')
    outer=replace(outer,'for mode in missing stock patched absent prior both;do','for mode in '+mode+';do')
    outer=replace(outer,'fixture_input=0','source=single-observed-sample')
    parts['outer.sh']=outer.encode()
    for name,content in parts.items():
        if name.endswith('.sh'):subprocess.run(['sh','-n'],input=content,timeout=3,check=True)
    parts['SHA256SUMS']=''.join(sha(b)+'  '+k+'\n' for k,b in sorted(parts.items())).encode()
    out=io.BytesIO()
    with tarfile.open(fileobj=out,mode='w',format=tarfile.USTAR_FORMAT) as tf:
        for key,b in sorted(parts.items()):
            t=tarfile.TarInfo(key);t.mode=0o600;t.size=len(b);tf.addfile(t,io.BytesIO(b))
    data=out.getvalue()
    script=replace(script,CLIENT,sha(data))
    script=replace(script,'install -m 755 "$PROBE" "$w/client"', '''tar -xf "$PROBE" -C "$w"
(cd "$w";sha256sum -c SHA256SUMS)
chmod 755 "$w/client"
echo "pass_mode='''+version+'''"''')
    script=replace(script,'cleanup_trace(){ :; }',(here/'capture.sh').read_text()+'cleanup_trace(){ :; }')
    script=replace(script,' cleanup_trace ||rc=71',' cleanup_trace ||rc=71\n wait_view ||rc=76')
    script=replace(script,'[ "$(pidof sensorfwd)" = "$p" ] ||exit 65',
                   '[ "$(systemctl show sensorfwd -p MainPID --value)" = "$p" ] ||exit 65')
    script=replace(script,'for mode in normal standby;do','mode=standby\nstart_view\n{')
    script=replace(script,'sleep .4\ndone\necho 0','sleep .4\n}\necho 0')
    script=replace(script,'[ "$n" -ge 2 ]','[ "$n" -ge 1 ]')
    script+='\n'+(here/'forward.sh').read_text()
    subprocess.run(['sh','-n'],input=script,text=True,timeout=3,check=True)
    return data,script
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    tag=sys.argv[2]
    match=re.fullmatch(r'(control|candidate|channel)[0-9]+',tag)
    need(match,tag)
    data,script=bundle(d,match[1])
    for suffix,payload in [('tar',data),('sh',script.encode())]:
        with (d/(tag+'.'+suffix)).open('xb') as f:f.write(payload)
    print(tag,sha(data),len(data))
