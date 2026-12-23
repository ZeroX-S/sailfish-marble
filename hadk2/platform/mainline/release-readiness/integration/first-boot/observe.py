"""Assess the actual service state separately from the release's recorded queue results."""
import re
from sources import *
def once(s,*rows):
    for row in rows:need(s.splitlines().count(row)==1,row)
def parse(main,late,roles,inputs):
    once(main,'boot='+LIVE+'|os=5.3.0.26|kernel=7.2.8','android=1445|end='+LIVE,'queue=0|links=0|regular=0',
         'queue=0/late|links=1|regular=0','pending=0/late/'+LATE+'|known_target=yes',
         'job='+LATE+'|status=FAIL','journal_success=0|failed=1','sdcard=absent','hostname_file=filled',
         'trust=2f7da79c-5f7b0fd1','trust=76db038c-5f914913','repo_count=4','cap=/usr/bin/timed|','cap=/usr/sbin/mms-engine|')
    for line in inputs['initial']+[LATE,'/usr/bin/oneshot','/usr/bin/add-oneshot','/usr/bin/groupadd-user',
            '/usr/bin/timed','/usr/sbin/mms-engine','/usr/lib/systemd/user/timed.service']:
        path=line if line.startswith('/') else TARGET+line
        once(main,inputs['safeguards'][path]['sha256']+'  '+path)
    clocks=[]
    for key in ('oneshot-root','init-done','oneshot-root-late'):
        heading='unit='+key+'.service\n'
        need(main.count(heading)==1,key)
        row=main.split(heading)[1].split('unit=',1)[0]
        once(row,'Result=success','ExecMainStatus=0','LoadState=loaded','ActiveState=active','SubState=exited','DropInPaths=')
        times=tuple(map(int,re.findall(r'ExecMain(?:Start|Exit)TimestampMonotonic=(\d+)',row)))
        need(len(times)==2 and 0<times[0]<times[1],key)
        clocks.extend(times)
    need(sorted(clocks)==clocks,'unit order')
    once(late,'boot='+LIVE+'|kernel=7.2.8','end='+LIVE,'item=/media|kind=dir|mode=0:0:755',
         'item=/media/sdcard|kind=absent','mounts_under_old=0','seat0_count=1|default_id_matches=1',
         'item=/etc/oneshot.d/0/late/'+LATE+'|kind=symlink|type=late-job',
         'late_boot=0|lines=5|missing=2|not_empty=0|failed=1|ok=0',
         'late_boot=-1|lines=6|missing=2|not_empty=0|failed=1|ok=0')
    once(roles,'boot='+LIVE,'end='+LIVE,'uid_min=100000','default_uid=100000|default_gid=100000',
         'group=mtp|gid=1024|default_member=1','mtp_nss=1','fresh_system=normal',
         'unit=oneshot-root.service Before=systemd-user-sessions.service','unit=oneshot-root-late.service After=init-done.service')
    need(roles.count('|enabled=1|check=0|scheme=plugin')==4,'repository shape')
    return dict(boot=LIVE,early_unit_exit=0,late_unit_exit=0,late_failure_observed=True,
            joined_events=clocks,failed_boots=2,older_data_unavailable=True,regular_user_has_mtp=True,late_pending=[LATE],
            root_pending=[],media_alias='absent',target_user_exists=True,active_repo_files=4,applied=False,login_clock_modified=False)
def observed(d):
    data=read(d)
    need(data==json.loads((d/'inputs.json').read_bytes()),'job identity')
    return parse(checked(d/'oneshot-live-20261219-171008.log','ac9211e0a422322355606f0ee6a6f7420bb5e20923799d95f8b0d72f09b6ee70').decode(),
      checked(d/'late-info-20261219-171042.log','a0da1ca1085ff66c6de1845d04ad83d466410c7c4ec656a81c0eb75850b7930c').decode(),
      checked(d/'first-roles-20261219-171317.log','2db1823aafa532c90d55327df417176f1dfac6273a11cf2dedda52c0cda37b77').decode(),data)
if __name__=='__main__':print(json.dumps(observed(Path(sys.argv[1]).absolute()),indent=2,sort_keys=True))
