#!/usr/bin/env python3
"""Update the checked private-root recipe without changing other board packages."""
from pathlib import Path
from headers import check,digest
import sys,runpy
here=Path(__file__).resolve().parent
bundle='719968fb0065f5b97c799f016f4a57947422c24b1fe02d0dada2aafda9a4ddfc'
def compose():
    previous=here.parents[1]/'mtp/power/build-trial.py'
    check(digest(previous)=='5960aa11bbf5e43d2ce54556ade88c2fa2a22a872e0052dfde2a0cd6ce24bc49','previous recipe')
    trial=runpy.run_path(str(previous))
    update=trial['replace']
    src=update(trial['compose'](),trial['bundle'],bundle)
    src=update(src,'  "$bb" sha256sum -c - <<\'PAIR\'',"""  "$bb" sha256sum -c - <<'PAIR'
5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96  usr/lib64/marble-als/libalssensor-qt5.so
b9c2ec3a7350d16e16a192ec6c0ffdf32bd6fb86de4f4132314e7d468100a560  usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so
dca82df074c688de4608924c4ce40ec0a6411296f1feab0f0f156f8f13fe40fe  usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf""")
    src=update(src,' (\n  cd "$root"\n  "$bb" sha256sum -c -',""" [ "$(db -q --qf '%{SHA1HEADER}' adaptation-marble-sensorfw-als)" = 82455ddff7c1f2afc98af7e48ee790a7fb79aa4a ]
 [ ! -e "$root/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so" ] || exit 71
 (
  cd "$root"
  "$bb" sha256sum -c -""")
    return src
if __name__=='__main__':sys.stdout.write(compose())
