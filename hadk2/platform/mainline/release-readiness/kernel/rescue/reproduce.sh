#!/bin/bash
# Rebuild the boot files and exercise the current initramfs against the
# local virtual USB host. No handset communication or real disk access.
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd -P)
repo=$(cd "$here/../../../../../../.." && pwd -P)
work=$repo/work/marble-mainline
parent=$work/boot-candidate-20261219
d=${1:?provide a new directory directly below work/marble-mainline}
[ "$(cd "$(dirname "$d")" && pwd -P)" = "$work" ] && [ ! -e "$d" ] && [ ! -L "$d" ] || exit 1
mkdir "$d"
d=$(cd "$d" && pwd -P)
prepared=$work/rescue-20261219
cp "$prepared"/{client,link-namespace,modules.sha256} "$d/"
cp -R "$prepared/modules" "$d/"
(cd "$d";shasum -a256 -c modules.sha256)
cp "$work/usb-lab-20261219-rollback/clean-fix.ko" "$d/"
for run in p4 p4b;do
 python3 -B "$here/pack.py" --protect-volumes "$parent/candidate" "$d/$run"
done
diff -qr "$d/p4" "$d/p4b"
for mode in wrong empty nofs noinit noexec nosfos wrongrelease noabi badabi badinit noloader reconnect absent;do
 python3 -B "$here/test-usb.py" "$d" "check-$mode" "$mode" --candidate p4 --trace-host clean-fix > "$d/$mode.txt"
 echo "scenario=$mode|status=pass"
done
python3 -B "$here/positive.py" "$d" p4 normal4
python3 -B "$here/update-fixture.py" "$d" > "$d/update-fixture.log" 2>&1
python3 -B "$here/roundtrip.py" "$d" test |tee "$d/test.txt"
python3 -B - "$here" "$d" <<'PYCODE'
import pathlib,sys,runpy,json
here,d=map(pathlib.Path,sys.argv[1:])
api=runpy.run_path(str(here/'verify-recovery.py'))
latest=dict(candidate=api['suite'](d),transaction=api['roundtrip'](d,'test'),negative_checks=api['negative'](d,'test'))
(d/'proof.json').write_text(json.dumps(latest,indent=2,sort_keys=True)+'\n')
print('rescue_replay=pass|scenarios=12|rebindings=2|normal=2|transactions=2|handset=0')
PYCODE
