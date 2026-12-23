"""Generate a compact simplified-Chinese lookup from the pinned Rime data."""
from pathlib import Path
from hashlib import sha256
import sys,re,json,os,subprocess
HERE=Path(__file__).resolve().parent
REV='f82e1d854e8bed022a743e6bbdeb798b6193ce07'
BASE='usr/share/maliit/plugins/com/jolla'
OLD='35f0bd9469fad03eb04a0764960bf19bf6f0e4f9b0b7a7a58f985cfcc49b36b1'
URL='https://raw.githubusercontent.com/rime/rime-stroke/'+REV+'/'
PINS={'stroke.dict.yaml':'b3e93dce89c185f45c3d6e189b86b3a8626913352cc85e1094c786579a665791',
      'AUTHORS':'f0cbba217e049471ccb40751b7d2e1c98144bb2ad4ec15b9f5af057121ec99d6',
      'LICENSE':'da7eabb7bafdf7d3ae5e9f223aa5bdc1eece45ac569dc21b3b037520b4464768',
      'GPLv3':'589ed823e9a84c56feb95ac58e7cf384626b9cbf4fda2a907bc36e103de1bad2'}
def need(ok,why):
    if not ok:raise ValueError(str(why))
def sha(b):return sha256(b).hexdigest()
def pinned(path,pin):
    need(path.is_file() and not path.is_symlink() and path.stat().st_size<4_000_000,path)
    data=path.read_bytes()
    need(sha(data)==pin,path.name)
    return data
def fetch(d):
    import tempfile
    with tempfile.TemporaryDirectory(dir=d) as tmp:
        for name,pin in PINS.items():
            path=d/'upstream'/name
            path.parent.mkdir(exist_ok=True)
            if not os.path.lexists(path):
                dest=Path(tmp)/name
                if name=='GPLv3':dest.write_bytes(pinned(d.parent/'inputs/pmaports/LICENSE',pin))
                else:
                    subprocess.run(['curl','--disable','-fsSL','--proto','=https','--proto-redir','=https','--max-time','40','--retry','1','--connect-timeout','6','--max-filesize','3600000','--limit-rate','550k',URL+name,'-o',dest],check=True,timeout=90)
                pinned(dest,pin)
                dest.rename(path)
            pinned(path,pin)
def data(d):
    text=pinned(d/'upstream/stroke.dict.yaml',PINS['stroke.dict.yaml']).decode()
    repertoire={bytes((i,j)).decode('gb2312','ignore') for i in range(176,248) for j in range(161,255)}-{''}
    mapping=str.maketrans('hspnz','12345')
    pairs={(code.translate(mapping),ch) for ch,code in re.findall(r'^(.)(?:\t)([hspnz]+)\b',text,re.M) if ch in repertoire}
    need({ch for _,ch in pairs}==repertoire and len(repertoire)==6763 and len(pairs)==11048,'stroke repertoire')
    rows=sorted(pairs,key=lambda p:(len(p[0]),p[1].encode('gb2312'),p[0]))
    longest=max(len(code) for code,_ in rows)
    need(longest==30 and ('2512','中') in pairs and ('3235234','你') in pairs,'codes')
    header='// SPDX-License-Identifier: LGPL-3.0-only\n// Derived on 2026-12-20 from Rime stroke '+REV+'\n// GB2312 subset, numeric codes and new order. See AUTHORS and LICENSE.\n.pragma library\n'
    rec=''.join(' '+code+ch for code,ch in rows)
    return (header+'var longest = '+str(longest)+'\nvar records = "'+rec+'"\n').encode()
def handlers(d):
    return {'MarblePinyinInputHandler.qml':(HERE/'MarblePinyinInputHandler.qml').read_bytes(),
            'MarbleStroke.js':(HERE/'MarbleStroke.js').read_bytes(),'MarbleStrokeData.js':data(d)}
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(d.name=='keyboards-20261220' and sys.argv[2:] in ([],['--fetch']),'DIR [--fetch]')
    if sys.argv[2:]:fetch(d)
    print(json.dumps({k:[len(v),sha(v)] for k,v in handlers(d).items()},sort_keys=True,indent=2))

def packages(d,tag):
    from keyboard_rpm import artifact
    need(re.fullmatch(r'rpm[1-9]\d*',tag),'private transaction')
    old=d.parent/'daily-after11-20261218/pinyin/adaptation-marble-pinyin-compat-0.1-2.noarch.rpm'
    new=artifact(d, 'pack3' if int(tag[3:])%2 else 'pack4')
    need(sha(new)=='d42a6eca74fd764db61e333f29b5f832807b2509f7bec2be1558af3e6f362b52','candidate pin')
    return {'old.rpm':pinned(old,OLD),'new.rpm':new}
