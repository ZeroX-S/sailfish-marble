#!/usr/bin/env python3
"""Bake Google Sans and Noto Sans SC masks; the early renderer needs no font service."""
import argparse
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

p=argparse.ArgumentParser();p.add_argument('font',type=Path);p.add_argument('cjk',type=Path);p.add_argument('output',type=Path);a=p.parse_args()
font=ImageFont.truetype(str(a.font),48);cjk=ImageFont.truetype(str(a.cjk),48)
for item in [font,cjk]:
    try:
        axes=item.get_variation_axes();item.set_variation_by_axes([400 if b'Weight' in axis['name'] else axis['default'] for axis in axes])
    except (AttributeError,OSError):pass
captions=''.join((a.output.parent/name).read_text() for name in ['boot-state.h','boot-feedback.c'])
codes=list(range(32,127))+sorted({ord(c) for c in captions if ord(c)>126})
pixels=bytearray();advances=[]
for code in codes:
    ch=chr(code);face=font if code<127 else cjk
    image=Image.new('L',(64,64));ImageDraw.Draw(image).text((0,52),ch,font=face,fill=255,anchor='ls')
    pixels.extend(image.tobytes());advances.append(max(1,round(face.getlength(ch))))
encoded=bytearray();i=0
while i<len(pixels):
    end=i+1
    while end<len(pixels) and end-i<255 and pixels[end]==pixels[i]:end+=1
    encoded.extend((end-i,pixels[i]));i=end
def array(name,data):
    rows=[','.join(str(x) for x in data[i:i+24]) for i in range(0,len(data),24)]
    return 'static const unsigned char '+name+'[] = {\n'+',\n'.join(rows)+'\n};\n'
a.output.write_text('/* Rasterized from Google Sans and Noto Sans SC; see FONT-LICENSE.txt. */\n'+
    'static const unsigned int font_codes[] = {'+','.join(map(str,codes))+'};\n'+array('font_advances',advances)+array('font_rle',encoded))
print(f'font_atlas=ready|glyphs={len(codes)}|raw_bytes={len(pixels)}|rle_bytes={len(encoded)}')
