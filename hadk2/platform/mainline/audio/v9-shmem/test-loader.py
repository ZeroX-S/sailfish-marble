#!/usr/bin/env python3
"""Replay the actual startup script with tagged empty module files only."""
import tempfile,subprocess as sp,hashlib,os,sys,shutil
from pathlib import Path
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
loader=Path(sys.argv[1]).read_text()
order=Path(sys.argv[2])
with tempfile.TemporaryDirectory() as tmp:
    d=Path(tmp)
    end='done < "$assets/modules.load"'
    code=loader[loader.index('native=/usr/share/marble-native-aw88263s'):loader.index(end)+len(end)]
    base, voice, native, sysfs = [d/n for n in ('base','voice','native','modules')]
    for sub in (base/'modules', voice, native, sysfs):
        sub.mkdir(parents=True)
    files=order.read_text().splitlines()
    assert len(files)==len(set(files))==40
    (base/'modules.load').write_text(order.read_text())
    private=['q6apm-dai.ko','q6apm-lpass-dais.ko','q6prm-clocks.ko','snd-q6apm.ko','snd-soc-aw88261.ko','snd-soc-sc8280xp.ko']
    overrides=loader.split("voice_modules='",1)[1].split("'",1)[0].split()
    for directory,names in ((base/'modules',files),(voice,overrides),(native,private)):
        for f in names:
            (directory/f).write_text(directory.name+f)
    manifest=''.join(f'{sha(native/f)}  {f}\n' for f in private)
    bb=d/'stub'
    bb.write_text(r'''#!/bin/sh
set -eu
case "$1" in
 sha256sum) shift; shift; exec sha256sum "$@" ;;
 timeout) shift 4;exec "$@" ;;
 insmod)
   printf '%s\n' "$2" >> "$testlog"
   case "$2" in
    */snd-q6apm.ko)
     [ "$corefail" != 1 ] || exit 1
     mkdir -p "$testsys/snd_q6apm"
     echo "$coreversion" > "$testsys/snd_q6apm/version" ;;
    */q6apm-dai.ko) [ -f "$testsys/snd_q6apm/version" ] ;;
    */q6apm-lpass-dais.ko)
     mkdir -p "$testsys/q6apm_lpass_dais"
     echo "$daisversion" > "$testsys/q6apm_lpass_dais/version"
   ;;
    */q6prm-clocks.ko)
     [ -e "$testsys/q6apm_lpass_dais/version" ]
     [ "$fail" != 1 ] || exit 1
     mkdir -p "$testsys/q6prm_clocks/parameters"
     echo "$version" > "$testsys/q6prm_clocks/version"
     echo "$mode" > "$testsys/q6prm_clocks/parameters/marble_v9_tdm"
   esac ;;
 *) exit 99 ;;
esac
''')
    bb.chmod(0o700)
    code=code.replace('/sys/module/',str(sysfs)+'/').replace('/usr/share/marble-native-aw88263s',str(native))
    import shutil
    for case in ('ok','no_voice','already_loaded','wrong_ver','disabled','insmod_failed','bad_hash','omitted','extra','dais_ver','dais_loaded','core_preloaded','core_wrong','core_failed'):
        shutil.rmtree(sysfs/'q6apm_lpass_dais',ignore_errors=True)
        if case=='dais_loaded': (sysfs/'q6apm_lpass_dais').mkdir()
        shutil.rmtree(sysfs/'snd_q6apm',ignore_errors=True)
        if case=='core_preloaded': (sysfs/'snd_q6apm').mkdir()
        testlog=d/'loaded'
        testlog.unlink(missing_ok=True)
        if (sysfs/'q6prm_clocks').exists():
            shutil.rmtree(sysfs/'q6prm_clocks')
        if case=='already_loaded':
            (sysfs/'q6prm_clocks').mkdir()
        body=manifest
        if case=='bad_hash': body='0'*64+body[64:]
        if case=='omitted': body=''.join(l for l in body.splitlines(True) if 'q6prm-clocks' not in l)
        if case=='extra': body+=body.splitlines(True)[0]
        (native/'SHA256SUMS').write_text(body)
        env=dict(corefail=str(int(case=='core_failed')),coreversion='bad' if case=='core_wrong' else 'r56.pcm-size1',daisversion='bad' if case=='dais_ver' else 'r56.v9-tdm1',testlog=str(testlog),testsys=str(sysfs),bb=str(bb),assets=str(base),overrides=str(voice),
            voice_modules=' '.join(overrides),voice_bridge=str(int(case!='no_voice')),
            version='bad' if case=='wrong_ver' else 'r56.v9-bclk2',
            fail=str(int(case=='insmod_failed')),mode='N' if case=='disabled' else 'Y',LC_ALL='C')
        r=sp.run(['/bin/sh','-ec',code],env={**os.environ,**env},text=True,capture_output=True)
        got=testlog.read_text().splitlines() if testlog.exists() else []
        if case in ('ok','no_voice'):
            want=[str((native if f in private else voice if f in overrides and case=='ok' else base/'modules')/f) for f in files]
            assert r.returncode==0 and want==got, (case,r.stderr,got)
        else:
            assert r.returncode and str(native/'snd-soc-sc8280xp.ko') not in got,case
            assert str(base/'modules/q6prm-clocks.ko') not in got
            if case in ('dais_ver','dais_loaded'):
                assert str(native/'q6prm-clocks.ko') not in got
            assert str(base/'modules/snd-q6apm.ko') not in got
            if case.startswith('core_'):
                assert str(native/'q6apm-dai.ko') not in got
                if case=='core_preloaded':assert str(native/'snd-q6apm.ko') not in got
            if case=='already_loaded':
                assert 'tdm-clock-module-already-loaded' in r.stderr and str(native/'q6prm-clocks.ko') not in got
            if case in ('bad_hash','omitted','extra'):
                assert not got
    print('Loader: 14 cases passed, 40 positions, no real insertions or sound devices')
