#!/usr/bin/env python3
# SPDX-License-Identifier: LGPL-2.1-or-later
"""Replay sparse hardware contrast curves and generated edge cases through the actual search."""
import argparse
import json
from pathlib import Path
import os,re,subprocess as sp,tempfile

p=argparse.ArgumentParser()
p.add_argument('wave11h',type=Path)
p.add_argument('--device-log',type=Path)
p.add_argument('--json',type=Path)
args=p.parse_args()
src=Path(__file__).with_name('contrast-af.h').read_text()
def curves(filename):
    scans={}
    for line in filename.read_text().splitlines():
        m=re.search(r'marble_af=sample\|scan=(\d+)\|dac=(\d+)\|contrast=([.\d]+)\|phase=([01])',line)
        if m:
            scan, pos, value, _=m.groups()
            scans.setdefault(scan,{})[int(pos)]=float(value)
    for number,curve in scans.items():
        if len(curve)>=7: yield f'{filename.stem}_{number}',curve
samples=[]
for f in sorted(args.wave11h.glob('focus13-[14]x-[ab].log')) + ([args.device_log] if args.device_log else []):
    samples.extend(curves(f))
assert len(samples)>=4
data= ['#include <cstdint>','#include <cassert>','#include <cstdlib>','#include <vector>','#include <algorithm>','#include <cmath>','#include <cstdio>','#include <utility>','#include <mutex>']
data.append('''using std::size_t;
namespace controls { enum {AfModeManual,AfStateIdle,AfStateScanning,AfStateFailed,AfStateFocused}; }
using Curve = std::vector<std::pair<int,double>>;
struct Rectangle { int x,y; unsigned width,height; };
struct CameraLens {};
struct Test {
 long long elapsed=0;
 int64_t now(){return elapsed;}
''')
data.append(src[src.index(' void begin()'):src.index(' double measure(')])
data.append(src[src.index(' CameraLens *lens_'):src.index('} /* namespace libcamera */')])
data.append(r'''
double score(const Curve &curve,int x){
    if(x<=curve.front().first)return curve.front().second;
    for(size_t i=1;i<curve.size();++i) if(x<=curve[i].first) {
       auto a=curve[i-1], b=curve[i];
       return a.second + (b.second-a.second)*(x-a.first)/(b.first-a.first);
    }
    return curve.back().second;
}
void run(const char *name, const Curve &curve,int seed,bool success,bool lose_second=false) {
    Test t;
    t.lastGoodDac_=seed;t.applied_=seed;t.begin();
    unsigned samples=0;int nconfirm=0;
    while (t.scanning_) {
        assert(t.target_>=0 && t.target_<=1023);
        t.applied_=t.target_;
        double value=score(curve,t.applied_);
        if(t.phase_==2 && ++nconfirm==2 && lose_second)value=0;
        t.accept(value);
        assert(++samples<=17);
    }
    assert(nconfirm==2 && t.validFocus_==success);
    double best=0; for(auto pair:curve) best=std::max(best,pair.second);
    double ratio=best?score(curve,t.applied_)/best:0;
    if(success) { assert(t.state_==controls::AfStateFocused && t.lastGoodDac_==t.applied_); }
    else { assert(t.state_==controls::AfStateFailed && t.target_==seed); }
    printf("%s %d %d %u %.6f %d\n",name,seed,t.applied_,samples,ratio,t.validFocus_);
}
int main(){
''')
for name,curve in samples:
    points=','.join('{%d, %.9f}'%(x,curve[x]) for x in sorted(curve))
    data.append('for(int seed: {0,224,448,512,736,864,1023}) run("'+name+'",{'+points+'},seed,true);')
data.append(r'''
for(int seed: {0,512,1023}){
 run("black",{{0,0},{1023,0}},seed,false);
 run("flat",{{0,0.0019},{1023,0.0019}},seed,false);
 run("false-confirm",{{0,.021},{512,0.2},{1023,.01}},seed,false,true);
 for(int peak=0;peak<=1024;peak+=16) {
    Curve curve;
    for(int x=0;x<=1024;x+=8) curve.push_back({std::min(1023,x),.01 + .32/(1.+std::pow((x-peak)/115.,2))});
    run("moving",curve,seed,true);
 }
}
return 0;}
''')
with tempfile.TemporaryDirectory() as td:
    tmp=Path(td)
    (tmp/'search.cpp').write_text('\n'.join(data))
    sp.run([os.environ.get('CXX','clang++'),'-std=c++17','-Wall','-Werror','-O1','-g',
            '-fsanitize=address,undefined','-fno-sanitize-recover=all',tmp/'search.cpp','-o',tmp/'search'],check=True)
    out=sp.run([tmp/'search'],text=True,capture_output=True)
    if out.returncode:raise SystemExit(out.stderr[-1400:])
rows=[]
for name,seed,pos,n,ratio,focused in (x.split() for x in out.stdout.splitlines()):
    rows.append(dict(name=name,seed=int(seed),result=int(pos),frames=int(n),ratio=float(ratio),focused=int(focused)))
hardware=[r for r in rows if r['name'] not in ('moving','black','flat','false-confirm')]
moving=[r for r in rows if r['name']=='moving']
summary=dict(hardware_curves=len(samples),interpolated_trials=len(hardware),total_trials=len(rows),
    min_measured_curve_ratio=min(q['ratio'] for q in hardware),
    min_generated_curve_ratio=min(q['ratio'] for q in moving),
    max_samples=max(x['frames'] for x in rows),median_samples=sorted(x['frames'] for x in hardware)[len(hardware)//2],
    note='Piecewise linear interpolation between recorded samples. No new camera frames or physical timing.')
print(json.dumps(summary,indent=2))
print(sorted(hardware,key=lambda r:r['ratio'])[:2])
if args.json: args.json.write_text(json.dumps(dict(summary=summary,trials=rows),indent=2)+'\n')
assert summary['min_measured_curve_ratio']>=.92 and summary['min_generated_curve_ratio']>=.94
