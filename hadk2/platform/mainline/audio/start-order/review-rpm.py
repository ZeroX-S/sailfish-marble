#!/usr/bin/env python3
"""Inspect exact release-3/release-4 RPM deltas without installing either."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('previous', type=Path)
p.add_argument('candidate', type=Path)
p.add_argument('previous_modules', type=Path)
p.add_argument('candidate_modules', type=Path)
a = p.parse_args()
here = Path(__file__).resolve().parent


def run(*args):
    return subprocess.check_output(args, text=True)


def files(rpm):
    rows = run('rpm', '-qp', '--qf', '[%{FILENAMES}|%{FILEMODES}|%{FILEDIGESTS}\n]', str(rpm)).splitlines()
    return {name: dict(mode=int(mode), digest=digest)
            for name, mode, digest in (row.split('|') for row in rows) if digest}


old, new = files(a.previous), files(a.candidate)
assert set(old) <= set(new)
added = sorted(set(new) - set(old))
changed = sorted(name for name in old if old[name] != new[name])
unchanged = sorted(name for name in old if old[name] == new[name])
assert added == ['/usr/share/marble-native-aw88263s/snd-soc-sc8280xp.ko']
assert changed == ['/etc/modprobe.d/91-marble-native-aw88263s.conf',
                   '/usr/libexec/marble-native-aw88263s/prepare-audio.sh',
                   '/usr/share/marble-native-aw88263s/SHA256SUMS',
                   '/usr/share/marble-native-aw88263s/snd-soc-aw88261.ko']
assert '/usr/share/marble-native-aw88263s/q6apm-dai.ko' in unchanged
assert new['/usr/share/marble-native-aw88263s/q6apm-dai.ko']['digest'] == '2c3d7c00bded15d0b34173b1fd62c1d879ae3cf683de21ff65464cc0376f7143'
requirements = run('rpm', '-qp', '--requires', str(a.candidate)).splitlines()
assert set(requirements) == set(run('rpm', '-qp', '--requires', str(a.previous)).splitlines())
scripts = run('rpm', '-qp', '--scripts', str(a.candidate))
assert scripts == run('rpm', '-qp', '--scripts', str(a.previous))
assert not any(name.endswith('.desktop') or '/boot/' in name or '/lib/modules/' in name for name in new)
for source, target in [(here / 'prepare-audio.sh', '/usr/libexec/marble-native-aw88263s/prepare-audio.sh'),
                       (here / '91-marble-native-aw88263s.conf', '/etc/modprobe.d/91-marble-native-aw88263s.conf'),
                       (here.parent / 'aw88263s/99-aw88263s.conf', '/usr/lib/systemd/system/marble-halium-audio-prepare.service.d/99-aw88263s.conf')]:
    assert hashlib.sha256(source.read_bytes()).hexdigest() == new[target]['digest']
for name in ['q6apm-dai.ko', 'snd-soc-aw88261.ko', 'snd-soc-sc8280xp.ko', 'SHA256SUMS']:
    assert hashlib.sha256((a.candidate_modules / name).read_bytes()).hexdigest() == new['/usr/share/marble-native-aw88263s/' + name]['digest']


def imports(path):
    return {line.split()[-1] for line in path.read_text().splitlines()}


old_imports = imports(a.previous_modules / 'snd-soc-aw88261-imports.txt')
new_imports = imports(a.candidate_modules / 'snd-soc-aw88261-imports.txt')
extra, removed = sorted(new_imports - old_imports), sorted(old_imports - new_imports)
assert extra == ['snd_soc_dpcm_get_substream'] and removed == []
print(json.dumps(dict(result='ready', package=run('rpm', '-qp', '--qf', '%{NEVRA}', str(a.candidate)),
                     sha256=hashlib.sha256(a.candidate.read_bytes()).hexdigest(),
                     regular_files=len(new), added=added, changed=changed, unchanged=unchanged,
                     requirements=requirements, scripts=scripts,
                     requirements_unchanged=True, scripts_unchanged=True,
                     payload_matches_reviewed_source=True,
                     new_aw_imports=extra, removed_aw_imports=removed,
                     target_phone_dry_run='not-run', phone_install='not-run',
                     acoustic_verdict='not-tested'), indent=2))
