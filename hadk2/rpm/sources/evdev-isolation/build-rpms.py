#!/usr/bin/env python3
"""Repackage the five baseline RPMs, checking every retained file manifest entry."""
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
releases = {'halium-hwc2-session': '57', 'halium-official-std': '20',
            'hadk2-dualboot': '11', 'volume-keys': '5', 'halium-cover-alpha': '56.11'}
session = 'adaptation-marble-halium-hwc2-session'
official = 'adaptation-marble-halium-official-std'
writer_paths = {
    'halium-hwc2-session': '/usr/libexec/marble-halium-hwc2',
    'halium-official-std': '/usr/libexec/marble-official/marble-halium-hwc2',
    'hadk2-dualboot': '/usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-hwc2',
}
helper = '/usr/libexec/marble-halium-hwc2'
template = '/usr/share/marble-halium/graphics/lipstick-hwc2.conf'
old_keyboard = '/etc/systemd/user/lipstick.service.d/zz-marble-volume-keys.conf'
new_keyboard = '/usr/share/marble-volume-keys/lipstick-evdevkeyboard.spec'
plugin = '/usr/lib64/qt5/plugins/generic/libmarblecoveralpha.so'
posttrans = f'%posttrans\nif [ -x {helper}/refresh-lipstick-dropin.sh ]; then\n' \
            f'    {helper}/refresh-lipstick-dropin.sh\nfi\n'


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
    def target(path):
        return root / path.lstrip('/')

    changed, added, removed = set(), set(), set()
    if kind in writer_paths:
        path = writer_paths[kind] + '/start-sailfish-ui.sh'
        writer = target(path)
        original = writer.read_text()
        edited, matches = re.subn(
            r'        sed "s\|/dev/input/marble-touch.*?    chmod 0644 "\$lipstick_unit"\n',
            f'    fi\n    {helper}/generate-lipstick-dropin.sh "$touch_device" "$lipstick_unit"\n',
            original, flags=re.S)
        assert matches == 1 and 'LIPSTICK_OPTIONS' not in edited
        writer.write_text(edited)
        run('sh', '-n', writer)
        changed.add(path)
    if kind == 'halium-hwc2-session':
        conf = target(template)
        conf.write_text(''.join(line for line in conf.read_text().splitlines(keepends=True)
                                if not line.startswith(('Environment=QT_QPA_GENERIC_PLUGINS=',
                                                        'Environment=QT_QPA_EVDEV_'))))
        changed.add(template)
        for name in ('generate-lipstick-dropin.sh', 'refresh-lipstick-dropin.sh'):
            path = f'{helper}/{name}'
            stage(source / name, target(path), 0o755)
            added.add(path)
    elif kind == 'volume-keys':
        target(old_keyboard).unlink()
        removed.add(old_keyboard)
        stage(source / 'lipstick-evdevkeyboard.spec', target(new_keyboard), 0o644)
        added.add(new_keyboard)
    elif kind == 'halium-cover-alpha':
        stage(work / 'libmarblecoveralpha.so', target(plugin), 0o755)
        changed.add(plugin)
    return changed, added, removed


def build(kind, release, scratch):
    name = 'adaptation-marble-' + kind
    old, = (work / 'baseline').glob(name + '-0.1-*.rpm')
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
        if kind == 'volume-keys' and dep == official:
            continue
        operator = {0: '', 2: ' < ', 4: ' > ', 8: ' = ', 10: ' <= ', 12: ' >= '}[flags & 14]
        spec.append(f'Requires: {dep}{operator}{version}')
    # Older Marble add-ons pin these releases, whose files and interfaces are retained.
    if kind in ('halium-hwc2-session', 'halium-official-std'):
        baseline_evr = rpm(old, '--qf', '%{VERSION}-%{RELEASE}')
        spec.append(f'Provides: {name} = {baseline_evr}')
    if kind in ('halium-official-std', 'hadk2-dualboot', 'volume-keys'):
        spec.append(f'Requires: {session} >= 0.1-57')
    if kind == 'volume-keys':
        spec.append(f'Requires: {official} >= 0.1-20')
    for option, tag in [('Provides', 'provides'), ('Conflicts', 'conflicts'), ('Obsoletes', 'obsoletes')]:
        for relation in rpm(old, '--' + tag).splitlines():
            if not re.match(re.escape(name) + r'(\(aarch-64\))? = ', relation):
                spec.append(f'{option}: {relation}')
    spec += ['\n%description', rpm(old, '--qf', '%{DESCRIPTION}'),
             '\n%install', 'mkdir -p "%{buildroot}"', 'cp -a "%{_sourcedir}/payload/." "%{buildroot}/"']
    spec += [scriptlet_spec(existing_scriptlets(old))]
    if kind in ('halium-hwc2-session', 'volume-keys'):
        spec += [posttrans]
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
        spec.append(prefix + path)
    specfile = work / 'specs' / (name + '.spec')
    specfile.write_text('\n'.join(spec) + '\n')
    run('rpmbuild', '-bb', '--target', 'aarch64-linux-gnu',
        '--define', f'_topdir {top}', '--define', f'_sourcedir {top}',
        '--define', '_smp_build_ncpus 1', specfile,
        env={**os.environ, 'OMP_NUM_THREADS': '1'})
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
    assert existing_scriptlets(new).startswith(existing_scriptlets(old))
    shutil.copy2(new, work / 'rpms' / new.name)
    print(f'{new.name}: verified {len(before.keys() - changed - removed)} retained manifest entries', flush=True)


(work / 'specs').mkdir(exist_ok=True)
(work / 'rpms').mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(dir=work) as temp:
    for kind in sys.argv[1:] or releases:
        build(kind, releases[kind], Path(temp))
