"""Generate checked, boot-specific stage or rollback scripts. Default action is test."""
import os,sys,subprocess,re
from private import src,need,bundle,sha
from pathlib import Path
def render(d,mode):
    need(mode in ('test','verify','install','remove') and d.name=='backlight-20261220','scope')
    blobs=bundle(d)
    need((d/'private.tar').read_bytes()==blobs[0] and (d/'private.sh').read_text()==blobs[1],'private run')
    witness=(d/'private.log').read_text()
    for row in ['private_header=3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e',
        'isolated_transaction=passed|scripts=1|rollback=799|wrong_base=refused|phone_installed=0',
        'exit_mce=0','private_cycle=finished|no_device=1','cleanup=0']:
        need(witness.splitlines().count(row)==1,row)
    need(witness.count('ack=1|old_power=4|entry=0|before_ack=0|new_power=0')==2 and 'phone_probe_exit=0|' in witness,'simulated wake')
    common=(src.parent/'supervision/common.sh').read_text().replace('done_test(){\n rc=$?','done_test(){\n rc=${1:-$?}')
    base=Path(__file__).resolve().parent
    script=common+(base/'pending.sh').read_text().replace('SELECT_ACTION',mode)
    if mode=='install':
        note=(d/'test.log').read_text()
        need('preflight=ok|before=799|' in note and 'cleanup=0|screen=4|' in note and 'phone_probe_exit=0|' in note,'test log')
        need((d/'remove.sh').read_text()==render(d,'remove'),'undo recipe')
    need(not re.search(r'systemctl\s+(?:restart|reload|daemon-reload|start|stop)|\b(?:reboot|systemd-run|modprobe|insmod|rmmod)\b',script),'no activation')
    subprocess.run(['sh','-n'],input=script,check=True,text=True)
    return script
if __name__=='__main__':
    os.umask(0o077)
    print(render(Path(sys.argv[1]).resolve(),sys.argv[2] if len(sys.argv)>2 else 'test'),end='')
