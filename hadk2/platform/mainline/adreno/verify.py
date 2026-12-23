"""Recheck all six vendor EGL sessions against the original IRQs and KGSL retirements."""
import json, re, runpy, sys
from pathlib import Path
from board import compare,need,sha
from draw import render, gpu

metrics=runpy.run_path(str(gpu/'measure.py'))['metrics']
def audit(d):
    model=compare(d)
    need(model==json.loads((d/'device-tree.json').read_text()),'device tree')
    start=(d/'before.log').read_text()
    boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
    need(start.startswith('boot='+boot+'|board=marble|os=5.3.0.26|kernel=7.2.8|lipstick=14607|pulse=14539|guest=1445\n'),'original boot')
    need('kgsl=Adreno730v3|power=suspended|chipid=07030002\n' in start and 'dt=qcom,gpu-model|absent\n' in start,'driver')
    need('package=adaptation-marble-native-aw88263s-0.1-11.aarch64|' in start and start.count('lipstick=/android/vendor/lib64/egl/')==3,'session')
    binary=sha((d/'build1/client').read_bytes())
    need(binary=='6826ccc484a94fd59fff78ffb4fde518f054ecb43be5707d8bfcf6ecc4ff7e10','client')
    total={};replays=set()
    for label,scenario,job,geometry,views in [('model1','model','cover','456x730',[0,1,0]),('panel1','panel','panel','1080x2400',[1,0,1])]:
        need((d/(label+'.sh')).read_text()==render(d,'build1',scenario),'recipe')
        log=(d/(label+'.log')).read_text()
        need(log.count('binary='+binary+'\n')==1 and log.count('/vendor/lib64/libgsl.so: OK')==1,'libraries')
        stats=metrics(log)
        need(stats['boot']==boot and stats['run'] not in replays,'fresh session')
        replays.add(stats['run'])
        need(len(stats['phases'])==3,'phases')
        sections=log.split('physical=')[1:]
        need(len(sections)==3 and len(re.findall('^pixel=',log,re.M))==6,'workload count')
        for idx,((phase,p),s,changed) in enumerate(zip(stats['phases'].items(),sections,views,strict=True)):
            view='board' if changed else 'current'
            renderer='Adreno (TM) '+('725' if changed else '730')
            key=job+'-'+view+('2' if idx==2 else '')
            need(phase==key and s.startswith('Adreno730v3|p17=16|p1a=32|p1b=4|p25=0|p2a=117637122|view='+view+'\n'),'chip and format')
            for line in ['case='+job+'|renderer='+renderer+'|egl=1.5','renderer='+renderer,
                         'region='+geometry+'|depth=0|stencil=0|triangle=1',
                         'links=1|properties=15|models=1|changed='+str(changed)+'|invalid=0',
                         'pixel=1|rgba=255,64,128,255','pixel=2|rgba=0,64,128,255','test='+phase+'|rc=0']:
                need(s.splitlines().count(line)==1,line)
            need(p['submitted']==p['ibs']==p['created']==2 and p['ahb']==2,'observed IRQ or submission count')
            total[key]=dict(**p,renderer=renderer,model_changes=changed)
    live=(d/'after.log').read_text()
    need(re.sub(r'temp_dc=\d+', 'temp_dc=*',re.sub(r'mem_kib=\d+','mem_kib=*',live))==
         re.sub(r'temp_dc=\d+', 'temp_dc=*',re.sub(r'mem_kib=\d+','mem_kib=*',start)),'unchanged services')
    return dict(boot=boot,audio=11,binary=binary,dt=model,sessions=total,reader_changes=sum(t['model_changes'] for t in total.values()),
                pixels_sampled=12,submissions=sum(t['submitted'] for t in total.values()),
                ahb_events=sum(t['ahb'] for t in total.values()),driver_unmodified=True,desktop_restarted=False,
                hardware_boot=False,corrected_production_model=False,ahb_solved=False,release_accepted=False)
if __name__=='__main__':
    print(json.dumps(audit(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
