from delay import *
def transaction(d):
    data,prog=emulate(d,'patch')
    with tarfile.open(fileobj=io.BytesIO(data)) as tar:
        parts={x.name:tar.extractfile(x).read() for x in tar if x.name not in ('display.so','SHA256SUMS')}
    parts['display.rpm']=(d/'pack2/display.rpm').read_bytes()
    parts['txn.sh']=(here/'display-rpm.sh').read_bytes()
    prog=rep(prog,sha(data),'18fcba0f8a499bd102c4bdb3c02da23a82e293e6fa8d4002dd92a563e738e729')
    prog=rep(prog,'sha256sum -c SHA256SUMS','''sha256sum -c SHA256SUMS
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 640000 ]
"$bb" timeout -k 2 22 taskset -c 0 nice -n 19 unshare --mount --propagation private --net --ipc --pid --fork --kill-child sh txn.sh
[ ! -e "$w/isolated/root" ]
echo 'cf66b2a0dec88b72131f7ac84cf0fdc25af8aca3a402170bb2192b909591bcb8  display.so'|sha256sum -c -''')
    return pack(parts,prog)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    write(d,sys.argv[2],transaction(d))
