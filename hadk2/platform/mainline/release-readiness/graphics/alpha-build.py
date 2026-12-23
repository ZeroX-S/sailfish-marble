#!/usr/bin/env python3
"""Produce the complementary premultiplied alpha test from the opaque pair.
Keep the first trial and executable hashes immutable."""
from pathlib import Path
import sys,hashlib
origin=Path(__file__).resolve().parent;d=Path(sys.argv[1]);d.mkdir(exist_ok=True)
def rewrite(src,dest,expected,edits):
    b=(origin/src).read_bytes()
    if hashlib.sha256(b).hexdigest()!=expected:raise ValueError(src)
    s=b.decode()
    for initial,follow in edits:
        if s.count(initial)!=1:raise ValueError(initial)
        s=s.replace(initial,follow)
    (d/dest).write_text(s)
rewrite('qt-window.cpp','qt-window.cpp','29633aa9a81ee882910128fefb1d1d4895a4bc6fa1b8cf2d6d3617a85c1111bc',[
    ('QQuickView view;', '''QQuickWindow::setDefaultAlphaBuffer(true);
    QQuickView view;
    QSurfaceFormat format=view.format();
    format.setAlphaBufferSize(8);
    view.setFormat(format);
    view.setColor(Qt::transparent);'''),
    ('color: colors[(index + step) % 4]', '''color: colors[(index + step) % 4]
            opacity: [0, 0.25, 0.5, 1.0][(index + Math.floor(step / 2)) % 4]'''),
    ('if(!ctx)std::_Exit(5);','if(!ctx||ctx->format().alphaBufferSize()<8)std::_Exit(5);'),
    ('qt_sequence=pass','qt_alpha_sequence=pass')])
rewrite('qt-server.inc','qt-server.inc','02274d6f1f761ad383cbce4ef29064d4168a050ea5992d50cdc29a04a7f52507',[
    ('execl("./qt-window","qt-window"','execl("./alpha-window","alpha-window"')])
rewrite('wayland-test.c','wayland-test.c','814c022f352e87ad5d9a36bf4835c2acb98ce16bf022235f70507a61bac7a576',[
    ('CHECK(format==WL_SHM_FORMAT_XRGB8888||format==WL_SHM_FORMAT_ARGB8888);',
     'CHECK(format==WL_SHM_FORMAT_ARGB8888);'),
    ('''            if(p[0]!=want[2]||p[1]!=want[1]||p[2]!=want[0]||
               (format==WL_SHM_FORMAT_ARGB8888&&p[3]!=255)) errors++;''','''            int q=index_for(x,y,w,h);
            const int levels[]={0,64,128,255};
            int alpha=levels[(q+frames/2)%4];
            int tolerance=alpha==0||alpha==255?0:1;
            if(abs((int)p[3]-alpha)>tolerance ||
               p[0]!=(want[2]?p[3]:0)||p[1]!=(want[1]?p[3]:0)||
               p[2]!=(want[0]?p[3]:0)) errors++;'''),
    ('private_wayland=pass','private_alpha=pass')])
