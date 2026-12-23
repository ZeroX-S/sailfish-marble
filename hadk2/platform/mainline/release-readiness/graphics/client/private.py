#!/usr/bin/env python3
"""Private v3 windows, only protocol and buffer checks touch the real display."""
from server import *
SERVER='d35fd9f09a8b1fc57d0661c6103c51c7e9d7850c91e4bf577150746e593bd8f9'
def extra(d):
    exe=d/'v3-1/v3server'
    check(digest(exe)==SERVER and b'wl_display_connect_to_fd\0' in exe.read_bytes() and b'wl_display_connect\0' not in exe.read_bytes(),'v3 server')
    result={'v3server':exe}
    for key,pin in LAUNCHERS.items():
        dest=d.parent/'graphics-handoff-20261219'/key
        check(digest(dest)==pin,key)
        result[key]=dest
    return result
if __name__=='__main__':
    os.umask(0o077)
    check(len(sys.argv)==5 and re.fullmatch('trial[0-9]+',sys.argv[3]),'--test-private DIR trialN BINDING')
    d=Path(sys.argv[2]).resolve()
    check(d.name=='graphics-client-20261219' and not os.getuid()==0,'private input')
    if sys.argv[1]=='--show':print(recipe(d,'private-v3',extra(d))[0])
    else:
        check(sys.argv[1]=='--test-private','mode')
        with Path(build.__file__).open('rb') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            sys.exit(execute(d,d/sys.argv[3],Path(sys.argv[4]),'private-v3',extra(d)))
