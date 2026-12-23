#!/usr/bin/env python3
"""Exercise request, sensor-time, lock, ROI and power transitions without a camera."""
from pathlib import Path
import os,subprocess as sp,tempfile,json
here=Path(__file__).resolve().parent
header=(here/'contrast-af.h').read_text()
def block(a,b):
    start=header.index(a)
    return header[start:header.index(b,start)]
parts=[r'''
#include <algorithm>
#include <array>
#include <cassert>
#include <cmath>
#include <cstdio>
#include <cstdint>
#include <mutex>
#include <optional>
#include <vector>
#include <tuple>
using std::size_t;
struct Rectangle {
 int x=0,y=0;unsigned width=0,height=0;
 bool operator!=(const Rectangle &b)const{return std::tie(x,y,width,height)!=std::tie(b.x,b.y,b.width,b.height);}
};
struct CameraLens {
 int current=-1, calls=0;
 bool error=false,active=false;
 int open(){active=true;return 0;}
 void close(){active=false;}
 int setFocusPosition(int v){assert(active);++calls;if(error)return -1;current=v;return 0;}
};
struct FrameBuffer {double value;};
struct StreamConfiguration {};
namespace controls {
enum {AfModeManual,AfModeAuto,AfModeContinuous};
enum {AfTriggerCancel,AfTriggerStart};
enum {AfStateIdle,AfStateScanning,AfStateFocused,AfStateFailed};
enum {AfPauseStateRunning,AfPauseStatePaused};
struct Mode{} AfMode;struct Trig{} AfTrigger;struct ROI{} AfWindows;
struct Pos{} LensPosition;struct Time{} SensorTimestamp;
struct State{} AfState;struct Pause{} AfPauseState;
}
struct ControlList {
 std::optional<int> mode,trig;
 std::optional<float> pos;
 std::optional<int64_t> timestamp;
 std::optional<std::vector<Rectangle>> windows;
 int state=-1,pause=-1;
 auto get(controls::Mode) const {return mode;}
 auto get(controls::Trig) const {return trig;}
 auto get(controls::Pos) const {return pos;}
 auto get(controls::ROI) const {return windows;}
 auto get(controls::Time) const {return timestamp;}
 void set(controls::State,int x){state=x;}
 void set(controls::Pause,int x){pause=x;}
 void set(controls::Pos,float x){pos=x;}
};
int64_t simulated=1000000000;
struct Test {
 static int64_t now(){return simulated;}
 double measure(const StreamConfiguration &,FrameBuffer *p){return p->value;}
''',block(' void init(', ' void addControls('),block(' void queue(', '\nprivate:'),block(' void begin()', ' double measure('),block(' CameraLens *lens_', '} /* namespace libcamera */'),
(here/'test-stream-af.cpp').read_text()]
with tempfile.TemporaryDirectory() as tmp:
    f=Path(tmp)/'test.cpp'
    f.write_text('\n'.join(parts))
    sp.run([os.environ.get('CXX','clang++'),'-std=c++17','-O1','-Wall','-Wextra','-Werror','-fsanitize=address,undefined','-fno-sanitize-recover=all',str(f),'-o',tmp+'/test'],check=True)
    r=sp.run([tmp+'/test'],text=True,capture_output=True)
    if r.returncode:raise SystemExit(r.stderr[-1500:])
    print(json.dumps(dict(cases=int(r.stdout),lock_adoptions=r.stderr.count('marble_af=lock-pending'),
                          warmups=r.stderr.count('marble_af=settled'),hardware=False),indent=2))
