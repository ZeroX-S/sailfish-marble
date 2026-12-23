#!/usr/bin/env python3
"""Run the actual preparation loader loop against private inert module files."""
import argparse
import hashlib
from pathlib import Path
import shlex
import subprocess
import tempfile

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('script', type=Path)
a = p.parse_args()
source = a.script.read_text()
start = source.index('while IFS= read -r file; do')
end = source.index('done < "$assets/modules.load"', start) + len('done < "$assets/modules.load"')
loop = source[start:end]
voice = 'q6apm-dai.ko q6apm-lpass-dais.ko snd-soc-lpass-tx-macro.ko snd-soc-sc8280xp.ko'
private = ['q6apm-dai.ko', 'snd-soc-aw88261.ko', 'snd-soc-sc8280xp.ko']
base = ['q6apm.ko', 'q6apm-dai.ko', 'q6apm-lpass-dais.ko', 'snd-soc-lpass-tx-macro.ko',
        'snd-soc-aw88261.ko', 'snd-soc-sc8280xp.ko']
with tempfile.TemporaryDirectory(prefix='marble-prepare-routing-') as temp:
    root = Path(temp)
    assets, overrides, native = [root / n for n in ['base', 'voice', 'private']]
    for path in [assets / 'modules', overrides, native, root / 'sys/module']:
        path.mkdir(parents=True)
    for name in base:
        (assets / 'modules' / name).write_text('base:' + name)
    for name in voice.split():
        (overrides / name).write_text('voice:' + name)
    for name in private:
        (native / name).write_text('private:' + name)
    (native / 'SHA256SUMS').write_text(''.join(
        f'{hashlib.sha256((native / n).read_bytes()).hexdigest()}  {n}\n' for n in private))
    (assets / 'modules.load').write_text('\n'.join(base) + '\n')
    log = root / 'loaded'
    # Every "insmod" is intercepted; no module loader or audio device is used.
    bb = root / 'busybox-fixture'
    bb.write_text('''#!/bin/sh
set -eu
case "$1" in
 sha256sum) shift;[ "$1" != -s ] || shift;exec sha256sum "$@" ;;
 timeout) shift 4;exec "$@" ;;
 insmod) printf '%s\\n' "$2" >> ''' + shlex.quote(str(log)) + ''' ;;
 *) exit 99 ;;
esac
''')
    bb.chmod(0o700)
    loop = loop.replace('/sys/module/', str(root / 'sys/module') + '/')
    loop = loop.replace('native=/usr/share/marble-native-aw88263s', 'native=' + shlex.quote(str(native)))
    variables = {'assets': assets, 'overrides': overrides, 'native': native, 'bb': bb,
                 'voice_modules': voice, 'voice_bridge': 1}
    script = 'set -eu\n' + '\n'.join(k + '=' + shlex.quote(str(v)) for k, v in variables.items()) + '\n' + loop
    result = subprocess.run(['/bin/sh', '-c', script], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    loaded = log.read_text().splitlines()
    expected = [str(native / n) if n in private else
                str(overrides / n) if n in voice.split() else
                str(assets / 'modules' / n) for n in base]
    assert loaded == expected, (loaded, expected)
    for name in private:
        directory = root / 'sys/module' / name.removesuffix('.ko').replace('-', '_')
        directory.mkdir()
        log.unlink(missing_ok=True)
        result = subprocess.run(['/bin/sh', '-c', script], capture_output=True, text=True)
        assert result.returncode != 0 and 'already-loaded' in result.stderr, result
        assert str(native / name) not in (log.read_text().splitlines() if log.exists() else [])
        directory.rmdir()
    print('audio_prepare_routing_test=ready|private_modules=3|voice_others=preserved|order=preserved|already_loaded=blocked|real_insmod=0|sound_devices=0')
