#!/usr/bin/env python3
"""Join only the private grayscale samples, with a dark gutter and no retouching."""
from calculation import *
import tempfile
def render(d,dest):
    sums=[pgm(d/'calc6',n,4) for n in range(2)]
    cards=[cover(d/'calc6',n,4) for n in range(2)]
    main=[pgm(d/'calc6',0,n) for n in range(5)]
    check(main[0]==main[2]==main[4],'frame restoration')
    # Top: equations. Middle: the same equations on Covers. Bottom: edit strip.
    w=1112
    result=bytearray()
    def row(data):
        check(len(data)==w,'width')
        result.extend(data)
    black=b'\x00'
    def space(n):result.extend(black*(w*n))
    def divider():
        space(18)
        row(b'\x48'*w)
        space(18)
    space(25)
    for y in range(906,1198,2):
        row(black*48+
            sums[0][1080*y+160:1080*(y+1):2]+black*96+
            sums[1][1080*y+160:1080*(y+1):2]+black*48)
    divider()
    for y in range(339,511):
        row(black*52+cards[0][y*456:(y+1)*456]+black*96+cards[1][y*456:(y+1)*456]+black*52)
    divider()
    for y in range(1277,1477):
        row(black*32+ (black*12).join(b[1080*y+868:1080*y+1068] for b in main)+black*32)
    space(25)
    output(bytes(result),w,len(result)//w,dest)
def verify_picture(d):
    with tempfile.TemporaryDirectory(prefix='private-calculation-') as tmp:
        out=Path(tmp)/'render.png'
        render(d,out)
        check(out.read_bytes()==(d/'calculator.png').read_bytes(),'figure')
        return dict(source='calc6',sha256=digest(out),channel='grayscale',screen_capture=False,private_wayland_only=True)
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    check(d.name=='graphics-client-20261219','local inputs')
    if sys.argv[2:]==['--render']:
        check(not (d/'calculator.png').exists(),'existing image')
        render(d,d/'calculator.png')
    else:check(len(sys.argv)==2,'--render or no switch')
    print(json.dumps(verify_picture(d),indent=2,sort_keys=True))
