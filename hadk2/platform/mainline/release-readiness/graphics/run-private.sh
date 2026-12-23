#!/bin/bash
# Real-device regression of the corrected, pinned release RPM only.
# An already bound phone and separate fresh evidence directory are required.
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd -P)
binding=$(cd "${PHONE_BINDING_DIR:?set to the directory of pinned phone.py and upload-probe.py}" && pwd -P)
bundle=${1:?path to the pinned runtime2.tar or runtime.tar}
out=${2:?new output directory required}
[ -f "$bundle" ] && [ ! -e "$out" ] && [ ! -L "$out" ] ||exit 2
archive=$(shasum -a256 "$bundle"|cut -d' ' -f1)
opts=()
if [ "$archive" != ee28fefcfa235413b25a4d2fdb1de1db24e48105e2a52da9e3083fd94d36e2b5 ];then
 [ "$archive" = "$(python3 -B -c 'import sys,json;print(json.load(open(sys.argv[1]))["archive"])' "$here/release2.json")" ] ||exit 5
 opts=(--alpha)
fi
mkdir -m700 "$out"
tag=$(python3 -c 'import uuid;print(uuid.uuid4().hex[:14])')
run_phone(){
 local file=$1 name=$2 code=0
 python3 "$binding/phone.py" "$file" --log "gpu-$tag-$name.log" --quiet --seconds 40 || code=$?
 cp "$binding/gpu-$tag-$name.log" "$out/$name.log"
 return "$code"
}
run_phone "$here/state.sh" state
if ! grep -Fxq panel=4 "$out/state.log";then echo 'test=skipped|reason=display-on';exit 6;fi
python3 -B "$here/generate-runtime.py" ${opts[@]+"${opts[@]}"} > "$out/suite.sh"
sh -n "$out/suite.sh"
rc=0
python3 "$binding/upload-probe.py" "$bundle" "$out/suite.sh" --log "gpu-$tag-private.log" --seconds 125 >"$out/suite.log" 2>&1 ||rc=$?
run_phone "$here/post.sh" post
run_phone "$here/../../parity/probe-preserved-audio11.sh" audio
[ "$rc" = 0 ] || { tail -6 "$out/suite.log";exit "$rc"; }
python3 -B - "$here" "$out" <<'PY'
import sys,json
from pathlib import Path
here,out=map(Path,sys.argv[1:])
sys.path.insert(0,str(here))
from verify import valid,grouped,require,present
text=(out/'suite.log').read_text()
run=valid(text,alpha='26.1.0-2.aarch64' in text)
present((out/'post.log').read_text(),'boot='+run['boot'],'end='+run['boot'],'candidate_install=0|temporary_roots=0|traces=0','compositor=stock-adreno|private_paths_loaded=0','gpu=suspended','failed=0')
present((out/'audio.log').read_text(),'boot='+run['boot'],'audio11=preserved|top_legacy=Y|tdm_endpoint=2')
(out/'result.json').write_text(json.dumps(run,indent=2,sort_keys=True)+'\n')
print('sailfish_test=ready|run=%s|scope=isolated-qt-wayland|submissions=%d|pixels=%d|ahb=0|installed=0'%
      (run['run'],grouped(run)['pkg']['submitted'],run['rendered_pixels']))
PY
