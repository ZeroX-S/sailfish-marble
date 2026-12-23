"""Make a noarch candidate in the same ephemeral ARM64 root as the editor."""
from editor import build,here,need,raw,sha,fcntl,Path,os,re,sys
from generate import handlers,PINS,pinned,BASE,REV
from pinned import transport,BOOT
import subprocess

def files(d):
    inputs={'handlers/'+k:v for k,v in handlers(d).items()}
    old=d.parent/'daily-after11-20261218/pinyin/payload'/BASE
    for rel,h in [('handlers/MarblePinyinPredictor.qml','964492fa44fc93773db2c5d76e069114d0092e15ac2cbd839c0b09b7a519a71e'),
                  ('layouts/marble_zh_cn_pinyin.conf','ae6a834fe7105551fdc93ceec5f4e47c934fa4280bc98dbbd69bf1c9b726e290')]:
        inputs[rel]=pinned(old/rel,h)
    for name in ['AUTHORS','LICENSE','GPLv3']:
        inputs['license/'+name]=pinned(d/'upstream'/name,PINS[name])
    inputs['license/SOURCE']=('Rime stroke · https://github.com/rime/rime-stroke/tree/'+REV+'\n'+
        'Original stroke.dict.yaml SHA-256 '+PINS['stroke.dict.yaml']+'\n'+
        'On 2026-12-20 the Marble adaptation selected the GB2312 subset, converted hspnz to 12345,\n'+
        'removed duplicates and sorted by length and GB code. This table is LGPL-3.0.\n'+
        'The included text source lists the unconverted stroke codes for the same subset.\n').encode()
    data=inputs['handlers/MarbleStrokeData.js'].decode().split('var records = "')[1].split('"')[0]
    table=''.join(t[-1]+'\t'+t[:-1].translate(str.maketrans('12345','hspnz'))+'\n' for t in data.split())
    need(len(table.splitlines())==11048,'original codes')
    inputs['license/stroke-gb2312.tsv']=table.encode()
    inputs['keyboard.spec']=raw(here/'keyboard.spec')
    return inputs

def artifact(d,tag):
    out=d/tag
    need(re.fullmatch('pack[0-9]+',tag),'pack')
    pkg=out/'keyboard.rpm'
    listing=subprocess.check_output(['bsdtar','-tf',pkg],timeout=4).decode().splitlines()
    license_path='./usr/share/licenses/adaptation-marble-pinyin-compat'
    actual=files(d)
    expect={('./'+BASE+'/'+k if not k.startswith('license/') else license_path+'/'+k[8:]):v for k,v in actual.items() if k!='keyboard.spec'}
    links={'./'+BASE+'/handlers/Xt9CpInputHandler.qml':'MarblePinyinInputHandler.qml','./'+BASE+'/layouts/marble_zh_cn_pinyin.qml':'zh_cn_pinyin.qml'}
    need(set(listing)==set(expect)|set(links)|{license_path} and len(listing)==len(expect)+3,'payload manifest')
    for name,buf in expect.items():
        need(subprocess.check_output(['bsdtar','-xOf',pkg,name],timeout=4)==buf,name)
    log=raw(out/'build.log').decode()
    for name,dest in links.items():need(name[1:]+'|'+dest in log.splitlines(),name)
    blob=raw(pkg)
    need(sha(blob)+'  keyboard.rpm' in log and 'package=adaptation-marble-pinyin-compat-0.1-4.noarch|' in log and
         'scriptlets=0|triggers=0|activation=0|stock_overwrite=0' in log and 'private_build_cleaned=yes|rc=0' in log and log.endswith('exit=0\n'),'receipt')
    return blob
def run(d,tag):
    need(d.name=='keyboards-20261220' and re.fullmatch('pack[0-9]+',tag),'directory')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        manifest=pinned(d.parent/'sensor-events-20261219/build16/inputs.sha256','b36ae39f37ff17132304ff304b532e6f3987fddace839df2ddf52f108600a4c0')
        parts={}
        for line in manifest.decode().splitlines():
            h,k=line.split('  ')
            if k.startswith('tools/'):
                path=d.parent/'usb-supply-20261219'/k
                need(build.digest(path)==h and not path.is_symlink(),path.name)
                parts[k]=path
        need(len(parts)==5,'packaging tools')
        need(build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','builder')
        build.names=['keyboard.rpm']
        cmd,body=build.scripts()
        old='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
        need(cmd.count(old)==1 and cmd.count('work=$(mktemp')==1,'build session')
        cmd=cmd.replace(old,BOOT).replace('work=$(mktemp',"""[ "$(pidof lipstick):$(pidof maliit-server):$(pidof pulseaudio):$(pidof connmand)" = 14335:15985:14311:5869 ] ||exit 71
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(rpm -q adaptation-marble-pinyin-compat)" = adaptation-marble-pinyin-compat-0.1-2.noarch ]
[ "$(cat /sys/class/net/wlan0/carrier)" = 1 ]
work=$(mktemp""")
        body=body.replace('size=448m','size=48m')
        out=d/tag
        out.mkdir()
        for name,data in files(d).items():
            f=out/'source'/name
            f.parent.mkdir(parents=True,exist_ok=True)
            f.write_bytes(data)
            parts['source/'+name]=f
        build.submit(transport(d),out,parts,cmd,body,here/'pack.sh')
        print('artifact='+sha(artifact(d,tag)))
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    if len(sys.argv)==2:print(sha(files(d)['license/stroke-gb2312.tsv']))
    elif len(sys.argv)==4 and sys.argv[2]=='--private-build':run(d,sys.argv[3])
    else:raise ValueError('DIRECTORY [--private-build packN]')
