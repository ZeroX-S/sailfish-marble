"""Require the observed state changes, not just oneshot's dispatcher exit."""
from pathlib import Path
import re
from full10 import need,sha
def once(s,*keys):
    rows=s.splitlines()
    for k in keys:need(rows.count(k)==1,k)
def inspect(s,entries):
    actions=entries['tests/jobs'].decode().splitlines()
    order=[x for x in actions if '/late/' not in x]+[x for x in actions if '/late/' in x]
    need(len(order)==9 and order[-1]=='0/late/udisks2-symlink-mount-path','queue')
    initial_bad={'0/hostname-setup',order[-1]}
    once(s,'volatile_profile=ready|hostname_seed=marble|retained=1|startup_applied=1','published_overlay=withdrawn|lower_files=86')
    for m in ('original','candidate'):
        fixed=m=='candidate'
        banner='nested='+m+'|pid=1|net=lo|cpu=0'
        end='nested_ended='+m+'|status=0'
        once(s,banner,end,'undo='+m+'|jobs=9|user_absent=1|media_absent=1|timed_cap=empty|identity=empty')
        text=s.split(banner+'\n',1)[1].split(end+'\n',1)[0]
        key=sha(entries['installed.tsv'])
        fstab=sha(entries['settings/etc/fstab'])
        once(text,'mode='+m+'|system=offline|init=absent|live_users=0|interfaces=0|devices=4',
             'queue_verified=9|late=1|group=mtp','queue_inputs='+sha(entries['tests/jobs']),
             'database='+m+'|before='+key,'database='+m+'|after='+key,'model=marble','trust_records=2',
             'fstab='+fstab,'fstab_after='+fstab,'repo_count='+m+'|value=4','group_queue=0',
             'cap_timed=/usr/bin/timed cap_sys_time=ep|cap_mms=/usr/sbin/mms-engine cap_net_admin=ep',
             'media_alias='+('/run/media/defaultuser' if fixed else 'absent'),
             'hostname_present='+str(int(fixed)),'bound_mtp='+str(int(fixed)))
        need(text.count('repo='+m+'|attributes=1:0:plugin')==4,'SSU policy changed')
        actual=re.findall(r'^event=(\w+)\|oneshot: /etc/oneshot.d/(\S+) - (\w+)$',text,re.M)
        need(actual==[('late' if k==order[-1] else 'early',k,'FAIL' if k in initial_bad and not fixed else 'OK') for k in order],m+' queue results')
        need(re.findall(r'^pending=(.*)$',text,re.M)==([] if fixed else sorted(initial_bad)),m+' pending')
        expected=[('early','0','8',str(int(not fixed))),('late','0','1',str(int(not fixed)))]
        if fixed:expected.extend([('repeat','0','0','0'),('repeat-late','0','0','0')])
        need(re.findall(r'^dispatch=([a-z-]+)\|status=(\d+)\|reported=(\d+)\|failed=(\d+)$',text,re.M)==expected,m+' sequence')
        def snapshot(stage):
            lines=re.findall('^state='+stage+r'\|(.+)$',text,re.M)
            need(len(lines)==13 and len(set(lines))==13,stage)
            return lines
        start=snapshot('before-jobs')
        final=snapshot('after-jobs')
        need('media=absent' in start and ('media=canonical' in final)==fixed,'media status')
        need(('queue='+sha(b'') in final)==fixed and ('queue='+sha(b'') not in start),'queue completion')
        if not fixed:
            once(text,'repair_rehearsal=reverted','final=repaired|queued=0|media_link=canonical|job_status=0','final=pending|queued=1|media_link=absent')
            continue
        once(text,'media_link=created','media_link=already-correct','hostname_source=present',
             'observed=early|remaining=1|bus_missing=1|missing_media=0','observed=late|remaining=0|bus_missing=0|missing_media=0',
             'boundary_revert=matched|unexpected_content_removed=0')
        need(final==snapshot('before-repeat')==snapshot('after-repeat'),'non-idempotent startup')
        need(re.findall(r'^boundary=([^|]+)\|rc=(\d+)$',text,re.M)==[
            ('no-job','0'),('stale-job','50'),('foreign-link','48'),('occupied-directory','49'),('ordinary-file','49'),
            ('redirected-target','47'),('redirected-user','47'),('source-drift','45'),('clean','0')],'boundary')
        need('marble_media_alias=unavailable' not in text,'compatibility failure')
    return dict(initial_failures=sorted(initial_bad),selected_queue=order,selected_failed=0,observed_repeat_tasks=0,
                checked_states=13,private_mtp=True,private_timed_filecap=True,physical_alarm=False,
                ssud_active=False,ssu_repo_gpgcheck=0,real_mtp=False,production_user_changed=False)
def jobs(text,items):
    result=inspect(text,items)
    bad=0
    for marker in ['media_alias=/run/media/defaultuser','queue_inputs=','bound_mtp=1','hostname_present=1','after-repeat|caps=',
                   'boundary=ordinary-file','dispatch=repeat-late','media_link=already-correct','model=marble','undo=candidate',
                   'published_overlay=withdrawn','nested_ended=original','repair_rehearsal=reverted','queue_verified=9','group_queue=0',
                   'pending=0/hostname-setup','event=late|oneshot:', 'cap_timed=','trust_records=2','database=candidate|after=']:
        need(marker in text,marker)
        try:inspect(text.replace(marker,'bad',1),items)
        except (ValueError,IndexError):bad+=1;continue
        raise ValueError('missed '+marker)
    return {**result,'rejected_traces':bad}
