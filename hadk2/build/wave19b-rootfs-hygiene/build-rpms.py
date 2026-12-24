#!/usr/bin/env python3
"""Repackage the four Wave 19B baseline RPMs, checking every retained file manifest entry."""
import hashlib
import difflib
import os
from pathlib import Path
import re
import shutil
import stat
import sys
import subprocess
import tempfile

work = Path.cwd()
source = work / 'source'
v7 = work.parent / "wave18b-evdev-isolation"
v6 = work.parent / 'release-official-lvm2-v6-20261220'
platform = work.parents[2] / 'platforms/xiaomi/marble-sailfish'
baseline = {'halium-official-std': '20', 'halium-fingerprint': '56.8',
            'halium-sensors': '56', 'hadk2-dualboot': '11'}
releases = {'halium-official-std': '21', 'halium-fingerprint': '56.9',
            'halium-sensors': '57', 'hadk2-dualboot': '13'}
routes = {
    'earpiece': 'da29925ea882b17f85f8fdeb1ecf8bdc92b04f4e8c3a80198d9f0b603c9368fa',
    'headset': '7e87aa50e662769e989ed8ef9cb8103ea649670affa222510e0c0330893eae13',
    'speaker': '544ac2d6d1a1d671beadcb3b869ce7f837354b9c67c47a472766d0f5709b7133',
}


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def rpm(path, *args):
    return subprocess.check_output(['rpm', '-qp', *args, path], text=True)


def manifest(path):
    fields = ('FILENAMES', 'FILESIZES', 'FILEDIGESTS', 'FILEFLAGS', 'FILEMODES:octal',
              'FILEUSERNAME', 'FILEGROUPNAME', 'FILELINKTOS', 'FILEMTIMES', 'FILEVERIFYFLAGS')
    fmt = '[' + '\t'.join('%{' + f + '}' for f in fields) + '\\n]'
    return {row[0]: row[1:] for line in rpm(path, '--qf', fmt).splitlines()
            if (row := line.split('\t'))}


def existing_scriptlets(path):
    return rpm(path, '--scripts')


def scriptlet_spec(text):
    sections = {'postinstall': 'post', 'preuninstall': 'preun', 'postuninstall': 'postun'}
    return re.sub(r'^(\w+) scriptlet \(using (/bin/sh)\):$',
                  lambda m: '%' + sections[m[1]], text, flags=re.M)


def stage(src, dst, mode):
    shutil.copyfile(src, dst)
    dst.chmod(mode)


def change_payload(kind, root):
    changed, added, removed = set(), set(), set()

    def add(relative, source=None):
        destination = root / relative
        if source is None:
            destination.mkdir(exist_ok=True)
            destination.chmod(0o755)
        else:
            stage(source, destination, 0o644 if relative.endswith('.bin') else 0o755)
        added.add('/' + relative)

    if kind == 'halium-official-std':
        add('usr/share/marble-voice')
        add('usr/share/marble-voice/routes')
        for route, digest in routes.items():
            source = work / 'inputs' / f'{route}.bin'
            assert hashlib.sha256(source.read_bytes()).hexdigest() == digest
            add(f'usr/share/marble-voice/routes/{route}.bin', source)
    elif kind == 'halium-fingerprint':
        add('usr/share/licenses/marble-fingerprint')
    elif kind == 'halium-sensors':
        assets = root / 'usr/share/marble-halium/sensors'
        for entry in assets.rglob('*'):
            if entry.name.startswith('._') or entry.name == '.DS_Store':
                assert entry.is_file() and not entry.is_symlink()
                removed.add('/' + entry.relative_to(root).as_posix())
                entry.unlink()
        assert len(removed) == 214
        manifest = assets / 'SHA256SUMS'
        rows = []
        for entry in sorted(assets.rglob('*')):
            if entry.is_file() and entry != manifest:
                digest = hashlib.sha256(entry.read_bytes()).hexdigest()
                rows.append(f'{digest}  ./{entry.relative_to(assets).as_posix()}')
        payload = '\n'.join(sorted(rows, key=lambda row: row[66:])) + '\n'
        live = (work / 'inputs/sensor-live.SHA256SUMS').read_text()
        assert payload.splitlines() == live.splitlines(), (
            set(payload.splitlines()) ^ set(live.splitlines()))
        manifest.write_text(payload)
        changed.add('/' + manifest.relative_to(root).as_posix())
        print(f'Sensors: removed {len(removed)} sidecars, matched {len(rows)} live checksums')
    elif kind == 'hadk2-dualboot':
        add('usr/libexec/marble-hadk2-dual/check-rootfs-hygiene',
            platform / 'tools/check-rootfs-hygiene.sh')
    return changed, added, removed


def build(kind, release, scratch):
    name = 'adaptation-marble-' + kind
    bundle = v7 if kind in ('hadk2-dualboot', 'halium-official-std') else v6
    old = bundle / 'rpms' / f'{name}-0.1-{baseline[kind]}.aarch64.rpm'
    assert not rpm(old, '--triggers', '--filetriggers')
    top = scratch / kind
    root = top / 'payload'
    root.mkdir(parents=True)
    with subprocess.Popen(['rpm2cpio', old], stdout=subprocess.PIPE) as payload:
        run('bsdtar', '-xpf', '-', stdin=payload.stdout, cwd=root)
        assert payload.wait() == 0
    before = manifest(old)
    changed, added, removed = change_payload(kind, root)
    spec = [
        '%global debug_package %{nil}', '%global __os_install_post %{nil}',
        '%global _build_id_links none', '%global _binary_payload w9.gzdio',
        '%global _buildhost marble-hadk2', '%global _rpmformat 4',
    ]
    for tag in ('NAME', 'VERSION', 'SUMMARY', 'LICENSE', 'GROUP', 'URL'):
        value = rpm(old, '--qf', '%{' + tag + '}')
        if value != '(none)':
            spec.append(f'{tag.title()}: {value}')
    spec += [f'Release: {release}', 'AutoReqProv: no']
    dependencies = rpm(old, '--qf', '[%{REQUIRENAME}\t%{REQUIREFLAGS}\t%{REQUIREVERSION}\\n]')
    for row in dependencies.splitlines():
        dep, flags, version = row.split('\t')
        flags = int(flags)
        if dep.startswith('rpmlib(') or (dep == '/bin/sh' and flags & 256):
            continue
        operator = {0: '', 2: ' < ', 4: ' > ', 8: ' = ', 10: ' <= ', 12: ' >= '}[flags & 14]
        spec.append(f'Requires: {dep}{operator}{version}')
    if kind in ('halium-official-std', 'halium-fingerprint', 'halium-sensors'):
        spec.append(f'Provides: {name} = 0.1-{baseline[kind]}')
    if kind == 'halium-sensors':
        spec.append(f'Provides: config({name}) = 0.1-{baseline[kind]}')
    for option, tag in [('Provides', 'provides'), ('Conflicts', 'conflicts'), ('Obsoletes', 'obsoletes')]:
        inherited = {f'{name} = 0.1-{baseline[kind]}',
                     f'{name}(aarch-64) = 0.1-{baseline[kind]}',
                     f'config({name}) = 0.1-{baseline[kind]}'}
        for relation in rpm(old, '--' + tag).splitlines():
            if relation not in inherited:
                spec.append(f'{option}: {relation}')
    spec += ['\n%description', rpm(old, '--qf', '%{DESCRIPTION}'),
             '\n%install', 'mkdir -p "%{buildroot}"', 'cp -a "%{_sourcedir}/payload/." "%{buildroot}/"']
    spec += [scriptlet_spec(existing_scriptlets(old))]
    if kind == 'hadk2-dualboot':
        migration = (work / 'ota-migration.sh').read_text().replace('%', '%%')
        spec[-1] = spec[-1].replace('%postun\n', migration + '\n%postun\n', 1)
    spec += ['\n%files', '%defattr(-,root,root,-)']
    for path in sorted((before.keys() - removed) | added):
        mode = (root / path.lstrip('/')).lstat().st_mode
        flags = int(before[path][2]) if path in before else 0
        if flags & ~1 & ~16 & ~2 & ~4096:
            raise ValueError((path, flags))
        prefix = '%dir ' if stat.S_ISDIR(mode) else ''
        if flags & 1:
            prefix += '%config(noreplace) ' if flags & 16 else '%config '
        if flags & 4096:
            prefix += '%artifact '
        if flags & 2:
            prefix += '%doc '
        if path in before:
            _, _, _, old_mode, user, group, *_ = before[path]
            permissions = f'{int(old_mode, 8) & 0o7777:04o}'
            prefix += f'%attr({permissions},{user},{group}) '
        else:
            prefix += f'%attr({mode & 0o7777:04o},root,root) '
        spec.append(prefix + path)
    specfile = work / 'specs' / (name + '.spec')
    specfile.write_text('\n'.join(spec) + '\n')
    run('rpmbuild', '-bb', '--target', 'aarch64-linux-gnu',
        '--define', f'_topdir {top}', '--define', f'_sourcedir {top}',
        '--define', '_smp_build_ncpus 1', specfile,
        env={**os.environ, 'OMP_NUM_THREADS': '1', 'COPYFILE_DISABLE': '1'})
    new, = (top / 'RPMS' / 'aarch64').glob('*.rpm')
    assert rpm(new, '--qf', '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}') == f'{name}-0.1-{release}.aarch64'
    after = manifest(new)
    assert before.keys() - after.keys() == removed
    assert after.keys() - before.keys() == added
    for path in before.keys() - removed:
        old_entry, new_entry = before[path], after[path]
        # cpio extraction and staging may alter mtime. Directory sizes are synthetic.
        assert old_entry[2:7] == new_entry[2:7] and old_entry[8] == new_entry[8], (path, old_entry, new_entry)
        if path not in changed:
            assert old_entry[1] == new_entry[1], (path, 'payload digest changed')
    if kind == 'hadk2-dualboot':
        expected = existing_scriptlets(old).replace(
            'postuninstall scriptlet', (work / 'ota-migration.sh').read_text() +
            '\npostuninstall scriptlet', 1)
        normalize = lambda text: [line for line in text.splitlines() if line]
        actual_lines = normalize(existing_scriptlets(new))
        expected_lines = normalize(expected)
        assert actual_lines == expected_lines, '\n'.join(difflib.unified_diff(expected_lines, actual_lines))
    else:
        assert existing_scriptlets(new) == existing_scriptlets(old)
    for dep_type in ('requires', 'provides', 'obsoletes', 'conflicts', 'recommends', 'suggests',
                     'supplements', 'enhances'):
        def relations(package):
            return {row for row in rpm(package, '--' + dep_type).splitlines()
                    if not row.startswith('rpmlib(')}
        expected = relations(old)
        if dep_type == 'provides':
            expected -= inherited
        assert expected <= relations(new), (dep_type, expected - relations(new))
    shutil.copy2(new, work / 'rpms' / new.name)
    print(f'{new.name}: verified {len(before.keys() - changed - removed)} retained manifest entries', flush=True)


(work / 'specs').mkdir(exist_ok=True)
(work / 'rpms').mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(dir=work) as temp:
    for kind in sys.argv[1:] or releases:
        build(kind, releases[kind], Path(temp))
