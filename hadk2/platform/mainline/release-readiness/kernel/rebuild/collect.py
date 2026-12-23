"""Collect the exact reviewed board sources for the private ABI rebuild, no blobs."""
import hashlib,io,json,shutil,tarfile,subprocess,sys
from pathlib import Path

here=Path(__file__).resolve().parent
m=here.parents[2]
assert m.name=='mainline',m
work=m.parents[3]/'work/marble-mainline'
q=work/'strict-halium/r56-release'
c=m/'camera-autofocus'
i=work/'wave11i-ui-audio-ozwpswhz'
output=Path(sys.argv[1]).resolve()
files={}
def add(path,name):
    if not path.is_file():raise ValueError(path)
    if name in files:raise ValueError(name)
    files[name]=path.read_bytes()
def copy(directory,names,prefix):
    for n in names.split():add(directory/n,prefix+'/'+n)
copy(c,'Makefile marble-focus-overlay.c marble-focus.dts','focus')
copy(q/'r56.1-camera/source/sensors','ov64b40.c ov64b40-registers.h marble-sensor.h','rear')
copy(q/'r56.1-camera/source/sensors','s5k3p9sp04.c s5k3p9sp04-registers.h','front')
copy(q/'r56.2-camera-fix/source/sensors','marble-sensor.h','front')
copy(q/'r56.4-ov64b40-cphy/patches','0001-marble-cphy-receiver.patch 0002-ov64b40-publish-cphy-route.patch','patches')
copy(c,'ov64b40-bounded-warm-start.patch','patches')
copy(q/'r56.7-fingerprint/source/goodix','goodix_fp.c Makefile','goodix')
for f in ('halium-wlan-state/marble_wlan_state.c','bluetooth/marble-btpower.c','audio/marble_snd_card_state.c','nfc/marble-nci.c'):add(m/f,'board/'+Path(f).name)
copy(work/'release-official-lvm2-v5/source/voicecall/kernel','0001-lpass-tx-use-decimator-mask-for-channel-state.patch','patches')
copy(work/'audio-reopen-20261218/codec-new','aw88261.c aw88261.h aw88263s-lifecycle.h aw88263s-v9-registers.h aw88263s-v9-gpio.h aw88263s-v9-pid2032.h','audio/codecs')
copy(work/'audio-resume-20261216/runtime-order-candidate5/module','sc8280xp.c','audio/qcom')
copy(work/'audio-right-path-20261218/matched/endpoint','audioreach.c q6apm.c','audio/qcom/qdsp6')
copy(q/'r56.6-voicecall/source','marble_voice_gpr.c marble-voice-uapi.h marble-voice-kernel.h','audio/qcom/qdsp6')
copy(work/'audio-v9-tdm-20261218/paired/out','marble-tdm-sink.h marble-tdm.h q6apm-lpass-dais.c q6prm-clocks.c','audio/qcom/qdsp6')
copy(i/'queue-position-candidate','q6apm-dai.c','audio/qcom/qdsp6')
copy(i/'lifecycle-build-inputs/native/qcom-headers/qdsp6','marble-voice-bridge.h','audio/qcom/qdsp6')
for f in sorted((m/'kgsl-7.2.8').glob('0*.patch')):add(f,'kgsl-patches/'+f.name)
revision='9ae39989ab1fe8e2bbcbd5245a0dc1e353e72473'
kgsl=work/'strict-halium/inputs/qualcomm-kgsl'
files['kgsl.tar']=subprocess.check_output(['git','-C',str(kgsl),'archive',revision])
def sha(data):return hashlib.sha256(data).hexdigest()
expected=here/'board.sha256'
checks=''.join(f'{sha(b)}  {key}\n' for key,b in sorted(files.items()))
if not expected.is_file():
    (output/'initial-board.sha256').write_text(checks)
    sys.exit('Compare and pin initial-board.sha256 before assembly.')
if checks!=expected.read_text():sys.exit('Board sources drifted')
files['board.sha256']=checks.encode()
with tarfile.open(output/'board-sources.tar','w') as t:
    for name,data in sorted(files.items()):
        info=tarfile.TarInfo('sources/'+name)
        info.size=len(data);info.mode=0o644;info.mtime=0
        t.addfile(info,io.BytesIO(data))
print('board_inputs='+str(len(files)-1)+'|kgsl='+revision+'|sha256='+sha((output/'board-sources.tar').read_bytes()))
