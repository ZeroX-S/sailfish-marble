"""Three-package transaction plus same-boot A/B/rollback with the default Qt loader."""
from live import *
pins={
 'new/backend.rpm':'e35d5fe5b45f04a20c0e8b0843c8ea1a60a6d26a2bc1a66807cddef04a62788b',
 'new/channel.rpm':'a024372732af0b63d314411a8f48587a98475da322bcc411e0e410a62fc875e5',
 'new/channels.rpm':'ea3199f86449fa6fee380260e03565a04d16e766eede73545213db4ead2ab55e',
 'old/backend.rpm':'da6bcce3e328c9772bcb61570e17fbd4445adf9fc40f3ddbfdf2e8b64e0076ac',
 'old/channel.rpm':'35decd8c1270a8def5f472454e0b0b661fd3978fd2bcf51ee1ea81391cb37c67',
 'old/channels.rpm':'9d36d37c3387aa48a1866c31bd40b4212e1d40c37811778e8d4e30acfcced0c2',
 'sensors':'ec74296639c9a5b51accc5450dcec9bdaf071a6c66fecea94ef50a7ffab68ef0',
 'client':'6e62fd6aa2874cc7661dbb74c7f1845fa7ecdefacf41b75978c2590dd0478db8',
 'light-reader':'bbd4c23cc700b95b0324ce07b2502655bf01ac30171d7fd79fa68c750f7baf68'}
def payload(d):
    w=d.parent
    f=w/'live-graphics-20261219'
    paths={'new/'+k+'.rpm':d/('backend1/'+k+'.rpm') for k in ['backend','channel','channels']}
    paths.update({'old/backend.rpm':w/'signatures-20261219/packages'/(pins['old/backend.rpm']+'.rpm'),
        'old/channel.rpm':f/'als2/current.rpm','old/channels.rpm':f/'pack2/inventory.rpm',
        'sensors':w/'hadk-after11-20261218/qt-sensors','client':w/'als-binder-20261219/client1/als-session',
        'light-reader':w/'sensor-events-20261219/build8/light-reader'})
    files={k:v.read_bytes() for k,v in paths.items()}
    need({k:sha(v) for k,v in files.items()}==pins,'pins')
    files['client.sh']=(here/'client.sh').read_bytes()
    return files
def generate(d,mode):
    _,s,_,_=source(d)
    files=payload(d)
    s=s.split('view_pid=')[0]+'''finish(){
 rc=$?
 trap - EXIT INT TERM HUP
 [ ! -e "$w/isolated/root" ] ||exit 88
 cd /
 rm -rf -- "$w" ||rc=71
 [ ! -e "$w" ] ||rc=72
 after=$(identities) ||rc=73
 echo "$after"
 [ "$after" = "$before" ] ||rc=74
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 82' HUP INT TERM
cd "$w"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
chmod 711 "$w"
chmod 755 sensors client light-reader
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 640000 ]
'''
    need(mode in ('trial','live','restore','apply'),'mode')
    if mode=='trial':
        files['qt-transaction.sh']=(here/'qt-transaction.sh').read_bytes()
        s+='''"$bb" timeout -k 3 29 taskset -c 0 nice -n 19 unshare --mount --propagation private --net --ipc --pid --fork --kill-child sh qt-transaction.sh
[ ! -e "$w/isolated/root" ]
chmod 755 from-rpm.so
for group in stock private restored;do
 "$bb" timeout -k 2 19 taskset -c 0 nice -n 19 unshare --mount --propagation private sh client.sh "$group"
done
echo "triple=pass|live=unchanged"
'''
    else:
        prior=(d/'trial1.log').read_text()
        for marker in ['refused=plugin-only','qt_transaction=pass|reverted=798|pre=executed|live_root=unchanged','triple=pass|live=unchanged','cleanup=0','phone_probe_exit=0']:need(marker in prior,marker)
        s=rep(s,'finish(){\n rc=$?', 'finish(){\n rc=${1:-$?}')
        s+=rep((here/'qt-live.sh').read_text(),'QT_ACTION',mode)
    return pack(files,s)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    write(d,sys.argv[2],generate(d,sys.argv[3]))
