"""Offline check of the compiled fixture, RPM contents and isolated editor transactions."""
from pathlib import Path
import json,sys,re,subprocess
from generate import handlers,need,sha,REV,HERE
from pinned import BOOT
from trial import bundle
from keyboard_rpm import files,artifact
DPI='org.sailfishos.silica.core: Suspicious DPI value (100.0). Check your device configuration!'
OLD_HANDLER='15fe2fd44f13f3f6c938594430cd9577ef5dc093d756a22aa5d406239ae1c583'
CURRENT='3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e'
STROKE='zh_cn_stroke_simplified.qml'
PINYIN='zh_cn_pinyin.qml'
ALIAS='marble_zh_cn_pinyin.qml'
def layout(name):
    basic=name in ('en.qml','NumberLayoutPortrait.qml')
    kind='' if basic else 'china_stroke' if name==STROKE else 'china_pinyin'
    handler='plain' if basic else 'MarblePinyinInputHandler.qml' if name==ALIAS else 'Xt9CpInputHandler.qml'
    return 'qml: layout='+name+'|type='+kind+'|handler='+handler
def ui():
    rows=[]
    def click(plane,idx):
        return 'qml: delegate='+plane+'|choice='+str(idx)+'|text=matched|commits=1|model=empty'
    for name,plane in ((PINYIN,'horizontal'),(ALIAS,'vertical')):
        rows.extend([layout(name),click(plane,1),'qml: pinyin='+name+'|backspace=niha|candidate=nihao|commit=1|reset=clear'])
    rows.extend([layout(STROKE),click('horizontal',0),click('vertical',0),
                 'qml: stroke=china|typed=12|commits=2|backspace=preedit-and-editor|wrong_index=ignored',
                 'qml: stroke=variants|nihao=2|wildcard=1|enter=1|space=1',
                 'qml: stroke=limit|accepted=30|overlong=ignored|raw=0|deleted=30'])
    rows.extend(layout(name) for name in (PINYIN,STROKE,PINYIN,'en.qml','NumberLayoutPortrait.qml',STROKE,ALIAS))
    rows.append('qml: switch=pass|ascii=5|numbers=10|symbols=8|wildcard_in_symbols=literal|reentry=2|commits=25')
    for name in (STROKE,PINYIN,ALIAS):
        rows.extend([layout(name),'qml: fields='+name+'|hidden=masked|prediction_off=clear|blur=clear|move=clear|stale=ignored|reentry=2'])
    return rows
def transaction(rows,tag,manifest,pin):
    need(len(rows)==59,'row count')
    sample=re.fullmatch('inputs='+manifest+r'\|mode=rpm\|tag='+tag+r'\|at=([0-9]+[.][0-9]+)',rows[2])
    need(sample is not None,'trial ID')
    expected=['boot='+BOOT+'|headers='+CURRENT+'|ime=4677|panel=4|audio=11','inputs.sha256: OK',rows[2],
              'view=tmpfs|uid=100000|cpu=0|net=lo|home=fresh|display=minimal|inputs=0|audio=0|dbus=none',
              'old.rpm: digests OK','new.rpm: digests OK','old.rpm: OK','new.rpm: OK',
              'dependencies=4|unchanged=1|stock_trigger=detected|suppressed=1']
    for stage in ('before','upgrade','restored'):
        active=stage=='upgrade'
        expected.extend(['private='+stage+'|nevra=adaptation-marble-pinyin-compat-0.1-'+('4.noarch|entries=13' if active else '2.noarch|entries=5')+'|headers=800',
                         'run='+stage+'|handler='+(pin if active else OLD_HANDLER),DPI])
        expected.extend(ui() if active else [layout(STROKE),'qml: control=literal|commits=4|candidates=0|preedit=0',
                                            layout(PINYIN),'qml: control=pinyin|candidate=nihao|commits=1'])
        expected.append('editor_exit=0|passed=1')
    expected+=['transaction=restored|headers=800|other_headers=799|files=5|scripts=0|live_install=0','editor_done=1',
               'keyboard_lab=ended|rc=0|production=unchanged|remaining=0','exit=0']
    need(rows==expected,'transaction sequence')
    return float(sample[1])
def verify(d,full=False):
    b=d/'build1'
    need((b/'source/fixture.cpp').read_bytes()==(HERE/'fixture.cpp').read_bytes() and
         (b/'compile.sh').read_bytes()==(HERE/'compile.sh').read_bytes(),'builder source')
    executable=sha((b/'editor').read_bytes())
    log=(b/'build.log').read_text()
    need('build=keyboard|jobs=1|units=1|cpu=0|caps=0|network=lo|private=1' in log and
         executable+'  editor' in log and 'Machine:                           AArch64' in log and
         'private_build_cleaned=yes|rc=0' in log and log.endswith('exit=0\n'),'editor build')
    pin=sha(handlers(d)['MarblePinyinInputHandler.qml'])
    material=files(d)
    versions=[]
    checks=0
    for n in (3,4):
        tag='rpm'+str(n)
        pack='pack'+str(n)
        path=d/tag
        expected=artifact(d,pack)
        components,script=bundle(d,'rpm',tag)
        need(expected==components['new.rpm'] and (path/'invoke.sh').read_text()==script,'transport')
        for k,v in components.items():need((path/k).read_bytes()==v,k)
        for k,v in material.items():need((d/pack/'source'/k).read_bytes()==v,k)
        need((d/pack/'compile.sh').read_bytes()==(HERE/'pack.sh').read_bytes(),'build recipe')
        text=(path/'run.log').read_text()
        lines=text.splitlines()
        manifest=sha(components['inputs.sha256'])
        instant=transaction(lines,tag,manifest,pin)
        for i in range(len(lines)):
            corrupt=lines.copy()
            corrupt[i]='lost-row'
            try:transaction(corrupt,tag,manifest,pin)
            except ValueError:checks+=1
            else:raise ValueError('missing record accepted')
        versions.append(dict(run=tag,pack=pack,uptime=instant,log_sha256=sha(text.encode()),
                             package=sha(expected),rollbacks=1,real_qml_delegates=4,editors=2,other_headers=799))
    a,b=versions
    need(a['package']==b['package'] and a['log_sha256']!=b['log_sha256'] and a['uptime']<b['uptime'],'same transaction')
    need('ordinary transfer accepted a stale candidate' in (d/'test5/run.log').read_text()
         and 'exit=13' in (d/'test5/run.log').read_text(),'negative control')
    record=(d/'stroke-check.json').read_bytes()
    index=json.loads(record)
    need(index==dict(characters=6763,pairs=11048,distinct=10640,max_exact=8,reference_cases=9,invalid=7),'full lookup record')
    if full:
        actual=subprocess.check_output(['node','--single-threaded','--max-old-space-size=76',HERE/'check-strokes.js',d/'pack3/source'],timeout=75)
        need(actual==record,'lookup')
    post=d.parent/'boot-recheck-20261220'
    finish=(post/'keyboard-finish.log').read_text().splitlines()
    need({'boot='+BOOT+'|kernel=7.2.8|os=5.3.0.26','proc=maliit-server|pid=15985|start=4677',
         'adaptation-marble-pinyin-compat-0.1-2.noarch','panel=4|wifi=1|failed=0','payload='+CURRENT,'end='+BOOT}<=set(finish),'phone')
    need((post/'audio-finish.log').read_bytes()==(post/'post-probe-preserved-audio11.log').read_bytes(),'audio initial/final')
    return dict(boot=BOOT,production='0.1-2',trial='0.1-4',package_sha256=a['package'],editor_sha256=executable,
                source_commit=REV,lookup=index,tests=versions,negative_checks=checks,real_launcher=False,
                physical_touch=False,visible_keyboard_tested=False,display_backend='minimal (100 DPI warning)',
                shipped=False,production_install=False,release_accepted=False,audio=11)
if __name__=='__main__':
    need(sys.argv[2:] in ([],['--full']),'DIR [--full]')
    print(json.dumps(verify(Path(sys.argv[1]).resolve(),len(sys.argv)==3),indent=2,sort_keys=True))
