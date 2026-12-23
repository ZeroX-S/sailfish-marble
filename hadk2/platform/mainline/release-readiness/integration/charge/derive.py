#!/usr/bin/env python3
"""Create a text-only init candidate. Does not repack FIT or touch a device."""
from pathlib import Path
import hashlib,subprocess,sys
here=Path(__file__).resolve().parent
init=here.parents[1]/'kernel/rescue/init'
sha='63ba890250ebd2a536ce25d8493098ebabf244eb0c61f70cff58c559dcab3ea3'
def generate():
    src=init.read_bytes()
    if hashlib.sha256(src).hexdigest()!=sha:raise ValueError('base init changed')
    text=src.decode()
    policy=(here/'charge-policy.sh').read_text().split('\n',1)[1]
    added=policy+"""
IFS= read -r marble_args </proc/cmdline || rescue missing-command-line
marble_target=$(marble_boot_target "$marble_args") || rescue inconsistent-boot-reason
unset marble_args
case "$marble_target" in
    actdead.target)
        marble_charge_setup /run || rescue charge-policy
        set -- --unit=actdead.target ;;
    default) set -- ;;
    *) rescue invalid-target ;;
esac
"""
    marker='bb touch /run/marble-hardware\n'
    last='exec /bin/busybox switch_root /sysroot "$init"\n'
    if text.count(marker)!=1 or not text.endswith(last):raise ValueError('handoff')
    result=text[:-len(last)].replace(marker,added+marker)+'exec /bin/busybox switch_root /sysroot "$init" "$@"\n'
    subprocess.run(['sh','-n'],input=result,text=True,check=True)
    return result
if __name__=='__main__':sys.stdout.write(generate())
