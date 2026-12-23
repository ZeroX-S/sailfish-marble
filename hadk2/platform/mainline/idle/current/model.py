"""Run the actual timer policy with synthetic ring returns and anonymized device counts."""
from candidate import HERE,need,verify,sha
from trace import count,check
from pathlib import Path
import sys,os,re,json,fcntl,runpy
watch=HERE.parents[1]/'release-readiness/kernel/watchdog'
sys.path.insert(0,str(watch))
helpers=runpy.run_path(str(watch/'model.py'))
builder=helpers['build']
def generate(d):
    old,new,info=verify(d)
    need(info==json.loads((d/'patch.json').read_text()) and check(d)==json.loads((d/'rings.json').read_text()),'evidence')
    dp=new['dp_rx.c']
    scope=dp[dp.index('static bool ath11k_dp_marble_enabled('):dp.index('static int ath11k_dp_purge_mon_ring(')]
    retry=dp[dp.index('int ath11k_dp_rx_pktlog_start('):dp.index('int ath11k_dp_rx_pktlog_stop(')]
    rows=[re.search('^#define '+name+r'\s+\d+$',old[k],re.M)[0] for k,name in (('dp.h','DP_MON_SERVICE_BUDGET'),('core.h','ATH11K_MON_TIMER_INTERVAL'))]
    test=dp[dp.index('\tif (busy && (num_buffs_reaped'):dp.index('\tif (!num_buffs_reaped)\n\t\tgoto exit;')]
    need(test.count('busy')==2 and 'DP_MON_SERVICE_BUDGET - 1' in test,'DMA retry rule')
    records=''
    for key,k in [('first','2'),('second','3')]:
        obs,_=count(d,'wl-count'+k+'.log')
        need(max(map(sum,obs))<=127,'ring budget')
        records+='static const unsigned char '+key+'[][2]={'+','.join('{%d,%d}'%tuple(row) for row in obs)+'};\n'
    c=(HERE/'model.c').read_text()
    contents={'life.c':c,'timer.inc':'\n'.join(rows)+'\n'+scope+retry,'status.inc':test,'records.inc':records}
    return {k:v.encode() for k,v in contents.items()}
def build(d,label,binding):
    need(os.getuid()!=0 and d.name=='idle-20261220' and re.fullmatch('run[0-9]+',label),'run')
    with Path(builder.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        parts=helpers['tool_view'](d)
        src=generate(d);ext,inner=helpers['scripts']()
        out=d/label;out.mkdir()
        for k,data in src.items():
            p=out/k;p.write_bytes(data);parts['source/'+k]=p
        recipe=out/'input.sh'
        recipe.write_text((watch/'model-build.sh').read_text().replace('watchdog-model','wlan-timer-model'))
        builder.submit(builder.transport(binding),out,parts,ext,inner,recipe)
if __name__=='__main__':
    os.umask(0o077)
    build(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
