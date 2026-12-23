"""Reuse only the trace setup and redacted trace reader for the packaged tests."""
from pathlib import Path
import sys,json,re
p=Path(__file__).resolve().parent
body=(p/'observe.sh').read_text()
setup=body[:body.index('case "$(sha256sum "$PROBE"')]
end=body[body.index('phase done\n'):]
end=end.replace('echo "trace_done=1','rollback_package\necho "trace_done=1')
case=(p/'runtime-case.sh').read_text()
archive='ee28fefcfa235413b25a4d2fdb1de1db24e48105e2a52da9e3083fd94d36e2b5'
if sys.argv[1:]==['--alpha']:
    pins=json.loads((p/'release2.json').read_text())
    if any(not re.fullmatch('[a-f0-9]{64}',pins[n]) for n in ('archive','rpm','icd')):raise ValueError('missing pin')
    archive=pins['archive']
    # Keep the v1 command byte reproducible as an independent, frozen control.
    edits=[
        ('26.1.0-1.aarch64','26.1.0-2.aarch64',3),
        ('0a2e9bdffd86fd28fe5d84920ba86543da904230765d7b483b0632fa3eebb067',pins['rpm'],1),
        ('5a8aa22d000bc095e6ae64e7f4c179351e9bc5f309350d743fab5bed0ffd2e84',pins['icd'],1),
        ('chmod 755 frames qt-window','chmod 755 frames alpha-window alpha-server qt-window',1),
        ('qml) exec "$PWD/qt-server";;', 'qml) exec "$PWD/qt-server";;\n alpha) exec "$PWD/alpha-server";;',1),
        ('for job in empty warm cold finish egl qml;', 'for job in empty warm cold finish egl qml alpha;',1),
        ('egl|qml) [ ! -s', 'egl|qml|alpha) [ ! -s',1)]
    for a,b,n in edits:
        if case.count(a)!=n:raise ValueError(a)
        case=case.replace(a,b)
elif sys.argv[1:]:raise SystemExit('expected no options or --alpha')
print(setup)
print('echo "'+archive+'  $PROBE"|sha256sum -c -')
print(case)
print('prepare_package\nis_idle\necho 1 > "$inst/tracing_on"\nphase idle\nsleep 1\nruntime_case')
print(end)
