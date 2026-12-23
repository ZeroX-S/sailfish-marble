"""Only replace the idle polling loop of the current marble standard package."""
from pathlib import Path
import hashlib,sys,subprocess,os,re,shlex
here=Path(__file__).absolute().parent
base='3b5a17d5d578319ca2a0aad8a7a1e0b1d96ec0ccf04a8be011c93e383b384464'
unit='38fb0a54691387594cab827d4470bf9a0ebb34bc0811edc77188eba19c96d98c'
boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def digest(b):return hashlib.sha256(b).hexdigest()
def require(ok,msg):
    if not ok:raise ValueError(msg)
def render(d):
    original=(d/'ims-ims-ipv6-policy.sh').read_bytes()
    require(digest(original)==base,'unexpected source')
    before,tail=original.decode().split("trap 'exit 0' TERM INT\n")
    require(tail.endswith('    sleep 1\ndone\n') and 'if ! reconcile; then' in tail,'old poll')
    # Keep the installed /run convention, routing calculations, mutation
    # journal and explicit cleanup identical for existing deployments.
    s=before+(here/'ims-events.sh').read_text()
    require(s.count('ip -6 rule add')==1 and s.count('ip -6 route replace')==1 and
            s.index('monitor address link')<s.index('\ncheck_policy\n'),'order')
    subprocess.run(['sh','-n'],input=s.encode(),check=True,timeout=4)
    return s
def wrapper(d):
    script=render(d)
    old=(d/'ims-ims-ipv6-policy.sh').read_text()
    outer=(here/'test.sh').read_text()
    require(outer.count('NEW_BODY')==outer.count('OLD_BODY')==1,'inputs')
    t=outer.replace('NEW_BODY',script.rstrip()).replace('OLD_BODY',old.rstrip())
    t=t.replace('NEW_SHA',digest(script.encode())).replace('OLD_SHA',base)
    subprocess.run(['sh','-n'],input=t.encode(),check=True,timeout=3)
    return t
if __name__=='__main__':
    d=Path(sys.argv[2]).absolute()
    require(os.getuid()!=0 and d.name=='live-graphics-20261219','workspace')
    if sys.argv[1]=='--policy':print(render(d),end='')
    elif sys.argv[1]=='--test':print(wrapper(d),end='')
    else:sys.exit('--test or --policy')
