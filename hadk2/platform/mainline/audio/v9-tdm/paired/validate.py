#!/usr/bin/env python3
"""Exercise the compiled provider's source through the V9/mainline PRM encoders and test the real loader with inert files."""
import hashlib
import json
import os
import shlex
import subprocess as sp
import sys
import tempfile
from pathlib import Path

out, fixture, order = map(Path, sys.argv[1:])
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
assert sha(fixture) == 'd08e6c2aa2e28fc9dc03f0045307d4f76c2b3b2d4f7193a3d0f63137ed7c1c53'
assert sha(order) == 'c5e4f57b0f2dd0312b950799f185dab615f847701b057c30f004644970e5e389'
review=json.loads((out/'review.json').read_text())
assert sha(out/'q6prm-clocks.ko') == review['provider_sha256']
assert sha(out/'prepare-audio.sh') == review['files']['/usr/libexec/marble-native-aw88263s/prepare-audio.sh'][-1]
here=Path(__file__).resolve().parent
assert sha(out/'q6apm-lpass-dais.ko')==review['dais_sha256']
assert all(sha(out/f)==sha(here/f) for f in ('marble-tdm.h','marble-tdm-sink.h'))
dais=(out/'q6apm-lpass-dais.c').read_text()
fn=dais[dais.index('static int q6apm_lpass_dai_prepare('):dais.index('static int q6apm_lpass_dai_startup(')]
gates=('if (dai_data->voice_bridge[dai->id])','q6apm_graph_media_format_pcm(', 'graph_id == TERTIARY_TDM_RX_0', 'substream->stream == SNDRV_PCM_STREAM_PLAYBACK) {','marble_tdm_sink_clock(','q6apm_graph_prepare(')
assert [fn.index(k) for k in gates]==sorted(fn.index(k) for k in gates)
asm=(out/'provider.asm').read_text()
assert all(x in asm for x in ('<marble_q6prm_set_clock>', 'of_machine_compatible_match', 'q6prm_set_lpass_clock','#0x204','#0x4 '))
c=(out/'q6prm-clocks.c').read_text()
assert '.lpass_set_clk = marble_q6prm_set_clock,' in c and 'module_param(marble_v9_tdm, bool, 0600);' in c
wrapper = c[c.index('#define MARBLE_TDM_BCLK_HZ'):c.index('static const struct q6dsp_clk_desc')]
mocks = r'''
static bool marble=true;
#define of_machine_is_compatible(s) (marble && !strcmp(s,"xiaomi,marble"))
#define READ_ONCE(x) (x)
#define module_param(a,b,c)
#define MODULE_PARM_DESC(a,b)
#define dev_info_ratelimited(dev,fmt,...) ((void)0)
'''
# The first ten records intentionally have exactly the same order as the prior
# V9/reference replay. The production callback replaces the hypothetical one.
mocks += (here/'mock-sink.h').read_text() + (out/'marble-tdm.h').read_text()
mocks += (out/'marble-tdm-sink.h').read_text().replace('#include "marble-tdm.h"', '')
src=fixture.read_text()
src=src[:src.index('/* Hypothetical request')] + mocks + wrapper + src[src.index('int main(void) {'):]
src=src.replace('edge_comparison','marble_q6prm_set_clock')
src=src.replace('static int capture(', 'static int fault;\nstatic int capture(')
src=src.replace('puts("");\n    return 0;', 'puts("");\n    return fault;')
extra=r'''
    assert(marble_v9_tdm);
    marble=false;
    assert(clk_q6dsp_prepare(hw)==0);
    marble=true;
    marble_v9_tdm=false;
    assert(clk_q6dsp_prepare(hw)==0);
    assert(clock.attributes==1);
    marble_v9_tdm=true;
    fault=-ETIMEDOUT;
    assert(clk_q6dsp_prepare(hw)==-ETIMEDOUT);
    fault=-EINVAL;
    assert(clk_q6dsp_prepare(hw)==-EINVAL);
    fault=0;
    assert(clk_q6dsp_prepare(hw)==0);
    clk_q6dsp_unprepare(hw);
    assert(clock.attributes==1);
    return 0;
}
'''
extra=extra[:extra.rindex('    return 0;')]+(here/'test-sink.c').read_text()+'    return 0;\n}\n'
src=src[:src.rindex('    return 0;')]+extra
with tempfile.TemporaryDirectory() as d:
    d=Path(d)
    (d/'fixture.c').write_text(src)
    sp.run([os.environ.get('CC','clang'),'-std=gnu11','-O1','-Wall','-Werror','-fsanitize=address,undefined',
            '-fno-sanitize-recover=all',d/'fixture.c','-o',d/'test'],check=True)
    lines=sp.check_output([d/'test'],text=True).splitlines()
    assert len(lines)==24,lines
    assert lines[17].startswith('apm_sink ') and lines[17].endswith('00000000000000000400000000000000')
    assert lines[16]==lines[21]==lines[22]==lines[0] and lines[19]==lines[2]
    print('APM: matched {0,0,4,0}, disabled/latched mode, bad format, graph, OOM, timeout, error paths passed')
    v9,rel,base=lines[:3]
    assert v9.endswith('040200000080bb000400000000000000')
    assert base.endswith('040200000080bb000100000000000000')
    assert lines[4]==lines[12]==lines[13]==lines[14]==v9
    assert lines[1]==lines[3]==lines[5]==lines[15]==rel
    assert lines[10]==lines[11]==base
    assert [x[-32:] for x in lines[6:10]]==[
        '050200000080bb000100000000000000', '0402000000c05d000100000000000000',
        '040200000080bb000200000000000000', '040200000080bb000100000001000000']
    print('PRM: 23 transfers, V9 bytes, passthrough, release, off/on, timeout, error and retry passed')
    print('\n'.join(lines))
    loader=(out/'prepare-audio.sh').read_text()
    end='done < "$assets/modules.load"'
    code=loader[loader.index('native=/usr/share/marble-native-aw88263s'):loader.index(end)+len(end)]
    base, voice, native, sysfs = [d/n for n in ('base','voice','native','modules')]
    for sub in (base/'modules', voice, native, sysfs):
        sub.mkdir(parents=True)
    files=order.read_text().splitlines()
    assert len(files)==len(set(files))==40
    (base/'modules.load').write_text(order.read_text())
    private=['q6apm-dai.ko','q6apm-lpass-dais.ko','q6prm-clocks.ko','snd-soc-aw88261.ko','snd-soc-sc8280xp.ko']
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
    for case in ('ok','no_voice','already_loaded','wrong_ver','disabled','insmod_failed','bad_hash','omitted','extra','dais_ver','dais_loaded'):
        shutil.rmtree(sysfs/'q6apm_lpass_dais',ignore_errors=True)
        if case=='dais_loaded': (sysfs/'q6apm_lpass_dais').mkdir()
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
        env=dict(daisversion='bad' if case=='dais_ver' else 'r56.v9-tdm1',testlog=str(testlog),testsys=str(sysfs),bb=str(bb),assets=str(base),overrides=str(voice),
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
            if case=='already_loaded':
                assert 'tdm-clock-module-already-loaded' in r.stderr and str(native/'q6prm-clocks.ko') not in got
            if case in ('bad_hash','omitted','extra'):
                assert not got
    print('Loader: 11 cases passed, 40 positions, no real insertions or sound devices')
