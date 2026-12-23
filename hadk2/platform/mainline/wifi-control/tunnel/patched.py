"""Reconstruct a private VPN driver directory from the exact matching build."""
from pathlib import Path
import re,os,sys,json
from tools import sha,need
from plugin import inputs
def candidate(d,number):
    need(re.fullmatch(r'build[0-9]+',number),'build directory')
    path=d/number
    sources,_,pins=inputs(d)
    need(pins==json.loads((path/'src.json').read_text()),'compile inputs')
    need((path/'compile.sh').read_bytes()==Path(__file__).with_name('compile.sh').read_bytes(),'recipe')
    manifest=(path/'inputs.sha256').read_text()
    for name,raw in sources.items():
        need((path/name).read_bytes()==raw and sha(raw)+'  source/'+name+'\n' in manifest,name)
    out=path/'marble_vpn.so'
    need(out.resolve()==out and 0<out.stat().st_size<300000,'plugin')
    raw=out.read_bytes()
    receipt=(path/'build.log').read_text()
    need(sha(raw)+'  marble_vpn.so\n' in receipt and 'private_build_cleaned=yes|rc=0' in receipt and receipt.endswith('exit=0\n'),'native build')
    need('export=connman_plugin_desc\n' in receipt and 'unresolved_count=0\n' in receipt and
         'build=route-plugin|units=2|jobs=1|cpu=0|caps=0|isolation=tmpfs' in receipt,'ABI')
    return raw
def single(text,key,value):
    need(text.count(key)==1,key)
    return text.replace(key,value)
def provision(d,files,tag):
    module=candidate(d,tag)
    files['marble_vpn.so']=module
    script=files['isolate'].decode()
    script=single(script,'cp job "$r/run/"','''# Private tmpfs only, never put the plugin under the host /usr.
mkdir -m755 "$r/run/plugins"
install -m755 marble_vpn.so "$r/run/plugins/marble_vpn.so"
if [ ! -d "$r/usr/lib64/connman/plugins" ];then
 mkdir "$r/run/plugin-upper" "$r/run/plugin-work"
 mount -t overlay -o "lowerdir=$r/usr/lib64/connman,upperdir=$r/run/plugin-upper,workdir=$r/run/plugin-work,nodev,nosuid" overlay "$r/usr/lib64/connman"
 mkdir -m755 "$r/usr/lib64/connman/plugins"
fi
[ ! -L "$r/usr/lib64/connman/plugins" ]
mount --bind "$r/run/plugins" "$r/usr/lib64/connman/plugins"
mount -o remount,bind,ro,nosuid,nodev "$r/usr/lib64/connman/plugins"
[ "$(stat -f -c %T "$r/usr/lib64/connman/plugins")" = tmpfs ]
cp job "$r/run/"''')
    files['isolate']=script.encode()
    net=files['network.inc'].decode()
    net=single(net,'[General]\nStorageRoot=','[General]\nDisablePlugins=vpn\nStorageRoot=')
    net=single(net,"echo 'connman=online",'''test "$(readlink /proc/"$cm"/exe)" = /usr/sbin/connmand
echo "CLIENT_PIN  /usr/lib64/connman/plugins/marble_vpn.so"|sha256sum -c -
ino=$(stat -c %i /usr/lib64/connman/plugins/marble_vpn.so)
awk -v n="$ino" '$5==n&&$2~/x/&&$6~/marble_vpn[.]so$/{c++}END{exit c!=1}' /proc/"$cm"/maps
echo "plugin=marble_vpn|source=tmpfs|sha=CLIENT_PIN|selection=marble_vpn"
echo 'connman=online'''.replace('CLIENT_PIN',sha(module)))
    files['network.inc']=net.encode()
def staged(d,files,tag):
    here=Path(__file__).resolve().parent
    need(tag in ('pack1','pack2'),'package slot')
    provision(d,files,'build2')
    files.pop('marble_vpn.so')
    files['transaction']=(here/'transaction.sh').read_bytes()
    files['route.rpm']=(d/tag/'route.rpm').read_bytes()
    need(sha(files['route.rpm'])=='743c1bd23343af8089f47dfc6a704861339a938c5951d65eb58dc1cae9082b67','Release test')
    isolate=files['isolate'].decode()
    a=isolate.index('mkdir -m755 "$r/run/plugins"')
    b=isolate.index('if [ ! -d "$r/usr/lib64/connman/plugins"')
    isolate=isolate[:a]+'''private=$PWD/private-db/root
conf=/etc/connman/main.conf.d/95-marble-vpn.conf
[ "$(stat -f -c %T "$private")" = tmpfs ]
mkdir -p "$r/etc/connman/main.conf.d"
cp /etc/connman/main.conf.d/20-use-system-ipv6-privacy-setting.conf "$r/etc/connman/main.conf.d/"
cp "$private$conf" "$r$conf"
sha256sum "$r$conf"
'''+isolate[b:]
    isolate=single(isolate,'mount --bind "$r/run/plugins"','mount --bind "$private/usr/lib64/connman/plugins"')
    files['isolate']=isolate.encode()
    network=single(files['network.inc'].decode(),'[General]\nDisablePlugins=vpn\nStorageRoot=','[General]\nStorageRoot=')
    network=single(network,'echo "plugin=marble_vpn','''[ "$(grep -ci 'excluding VPN plugin' cm.log ||:)" = 1 ] &&
[ "$(grep -ci 'connman_provider_driver_register()' cm.log||:)" = 1 ] ||exit 74
echo "plugin=marble_vpn''')
    files['network.inc']=network.encode()
