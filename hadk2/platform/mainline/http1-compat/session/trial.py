"""Two real HTTP streams on the isolated connection manager with a single UID 100000 client."""
from application import built,here,Path,os,sys,sha,need,re,raw
from exercise import save,single,bundle
from split import split_inputs
def render(d,tag,build,prefix,results=None):
    lab=d.parent/'connmand-20261220'
    _,_,files=split_inputs(lab,tag,prefix,2,results)
    files.pop('hashes')
    files['session']=built(d,build)
    files['http.inc']=raw(here/'http.inc')
    script=single(files['isolate'].decode(),'cp job "$r/run/"','''cp job "$r/run/"
install -m755 session "$r/run/session"
grep -Fx 'SOUP_FORCE_HTTP1=1' /var/lib/environment/nemo/90-marble-soup.conf > "$r/run/policy"''')
    files['isolate']=script.encode()
    peer=single(files['peer.inc'].decode(),'stage=discover','stage=session\n. /run/http.inc\nstage=discover')
    peer=single(peer,'stage=app-fetch','stage=http-up\napp_request "$((2*round-1))" up\nstage=app-fetch')
    peer=single(peer,'query GetServices >after.state','stage=http-down\napp_request "$((2*round))" down\nquery GetServices >after.state')
    peer=single(peer,'remote ip link del peerwg','stage=http-end\nfinish_app\nremote ip link del peerwg')
    files['peer.inc']=peer.encode()
    archive,script,files=bundle(files)
    script=single(script,'rpm -V --noscripts connman connman-configs-sailfish connman-plugin-vpn-wireguard', '''rpm -V --noscripts connman connman-configs-sailfish connman-plugin-vpn-wireguard
[ "$(rpm -q adaptation-marble-http1-compat)" = adaptation-marble-http1-compat-0.1-1.noarch ]
[ "$(rpm -q libsoup3)" = libsoup3-3.8.0+git1-1.3.1.jolla.aarch64 ]
rpm -V --noscripts adaptation-marble-http1-compat libsoup3
sha256sum -c - <<'POLICY'
8ef106a5aa6a4b5bafbee0c519440d96cb4dd78167cd994dafe2d91be3de9196  /etc/profile.d/90-marble-soup.sh
27eddae09678e717b3c72f6e0e901d54a8f2c30783576a50a12b9c06ea3e95f9  /var/lib/environment/nemo/90-marble-soup.conf
3604c0f9322ac195913427cb6dd9e50240482a4f5dfab79b53e1d702a2cdea65  /usr/lib/systemd/user.conf.d/90-marble-soup.conf
POLICY
[ "$(readlink /usr/lib/environment.d/90-marble-soup.conf)" = /var/lib/environment/nemo/90-marble-soup.conf ]
tr '\\000' '\\n' </proc/14607/environ|grep -Fxq SOUP_FORCE_HTTP1=1
/usr/libexec/marble-official/busybox timeout -k 1 4 runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket systemctl --user show-environment |grep -Fxq SOUP_FORCE_HTTP1=1
echo 'policy=checked|files=3|alias=1|manager=1|lipstick=1|reload=0' ''')
    return archive,script,files
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==6 and re.fullmatch('case[0-9]+',sys.argv[2]),'DIR caseN gatewayN buildN PREFIX')
    d=Path(sys.argv[1]).resolve()
    tag,build=sys.argv[3:5]
    prefix=int(sys.argv[5])
    save(d/sys.argv[2],dict(tag=tag,role='split-fixed',prefix=prefix,rounds=2,build=build),*render(d,tag,build,prefix))
