"""Compare the real MCE display modules with a delayed private compositor."""
from complete import *
def emulate(d,mode):
    need(mode in ('standard','patch','mismatch','ready','absent','installed'),'mode')
    patched=mode not in ('standard','installed')
    data,prog=render_full(d,False)
    with tarfile.open(fileobj=io.BytesIO(data)) as tar:
        parts={x.name:tar.extractfile(x).read() for x in tar if x.name!='SHA256SUMS'}
    prog=rep(prog,sha(data),'18fcba0f8a499bd102c4bdb3c02da23a82e293e6fa8d4002dd92a563e738e729')
    for key,pin in [('virtual-ui','3eec56fe8825776362f813c27c43b2fe4abf5a603fcfc9f83ae82fb436ed2e4e'),('virtual-state.so','721eaf047a1f716fb62816a42c45bd54421b3e300fecf08df6604e8f001aacba')]:
        parts[key]=(d/'fixture1'/key).read_bytes()
        need(sha(parts[key])==pin,key)
    stock='75952acfab7ee45073b491775511756a33e68efb854f7c6dd87eecf867200f96'
    candidate='cf66b2a0dec88b72131f7ac84cf0fdc25af8aca3a402170bb2192b909591bcb8'
    view=parts['view.sh'].decode()
    if patched:
        parts['display.so']=(d/'display1/display.so').read_bytes()
        need(sha(parts['display.so'])==candidate,'module')
        source_path='"$PWD/display.so"'
    elif mode=='installed':source_path='"/usr/lib64/marble-als/display.so"'
    else:source_path='"/usr/lib64/mce/modules/display.so"'
    layer='''mkdir "$r/run/lower" "$r/run/work" "$r/run/upper"
modules=$r/usr/lib64/mce/modules
mount --bind "$modules" "$r/run/lower"
mount -t overlay -o "lowerdir=$r/run/lower,upperdir=$r/run/upper,workdir=$r/run/work,nodev,nosuid" overlay "$modules"
cp virtual-state.so "$modules/"
cp CURRENT "$modules/display.so"
chmod 755 "$modules/display.so" "$modules/virtual-state.so"
mount -o remount,ro,nodev,nosuid "$modules"
echo "DISPLAY_HASH  $modules/display.so"|sha256sum -c -
cp virtual-ui "$r/run/"
chmod 755 "$r/run/virtual-ui"
touch "$r/run/mbl-mce-emulation"
sed 's/^Modules=.*/&virtual-state;/' "$r/run/provider.ini" >"$r/etc/mce/93-marble-memory.ini"
echo "case=CASE_NAME|sha=DISPLAY_HASH|driver=tmpfs|ui=private"
'''.replace('CURRENT',source_path).replace('DISPLAY_HASH',stock if mode=='standard' else candidate).replace('CASE_NAME',mode)
    view=rep(view,'cp inner.sh',layer+'cp inner.sh')
    if mode=='mismatch':view=rep(view,'xiaomi,marble-m16t-36-0d-0b','xiaomi,marble-m16t-36-02-0a')

    if mode=='absent':view=rep(view,'cp inner.sh','rm "$lcd/device/of_node/compatible"\ncp inner.sh')
    inner=parts['inner.sh'].decode()
    inner=inner[:inner.index('summary(){')]+(here/'delay-run.sh').read_text()
    if mode=='ready':
        inner=rep(inner,'sleep .6\nkill -0 "$pid"','''sleep .6
kill -0 "$pid"
# Negative control: after each simulated blank completes, keep only the
# fake backlight's power attribute enabled before the unblank request.
[ "$(stat -f -c %T /sys/class/backlight/ae94000.dsi.0)" = tmpfs ]
(
 for nth in 1 2;do
  for t in $(seq 1 125);do
   [ "$(grep -c '^ack=0|' ack.log||:)" -lt "$nth" ] ||break
   sleep .04
  done
  echo 0 >/sys/class/backlight/ae94000.dsi.0/bl_power
 done
) &''')
    parts['view.sh']=view.encode()
    parts['inner.sh']=inner.encode()
    return pack(parts,prog)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    write(d,sys.argv[2],emulate(d,sys.argv[3]))
