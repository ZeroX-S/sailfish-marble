#!/usr/bin/env python3
"""Decode only the returned test thumbnails and check the color order per quadrant."""
from audit import samples,need,sha,sys,Path,json,io,IMAGES
from PIL import Image
def check_pixels(d,emit=False):
    colors=[(244,148,32),(37,88,183),(30,180,98),(230,70,145)]
    strip=Image.new('RGB',(128*4+8*5,128+8*2),(32,39,48))
    deviations=[]
    per_image=[]
    for n in (18,19,20,21):
        for stage,b in enumerate(samples((d/f'run{n}/run.log').read_text())):
            img=Image.open(io.BytesIO(b))
            need(img.size==(128,128) and img.format=='JPEG' and img.mode=='RGB','size')
            if n==19:strip.paste(img,(8+136*stage,8))
            pixels=img.load()
            shift=int(stage==2)
            quadrants=[]
            for iy in range(2):
                for ix in range(2):
                    c=colors[(ix+iy*2+shift)%4]
                    for y in range(iy*64+12,iy*64+52):
                        for x in range(ix*64+12,ix*64+52):
                            deviation=max(abs(u-v) for u,v in zip(c,pixels[x,y]))
                            # JPEG is lossy. Require unique classification with margin,
                            # independently of the exact JPEG hashes checked in samples().
                            other=min(max(abs(u-v) for u,v in zip(k,pixels[x,y])) for k in colors if k!=c)
                            need(4*deviation<other,'unexpected color or stale image')
                            deviations.append(deviation)
                    quadrants.append(list(pixels[ix*64+32,iy*64+32]))
            per_image.append(quadrants)
    need(per_image==per_image[:4]*4 and per_image[0]==per_image[1]==per_image[3]!=per_image[2],'same sequence')
    if emit:
        out=d/'thumbnails.png'
        need(not out.exists(),'already rendered')
        strip.save(out)
    with Image.open(d/'thumbnails.png') as archived:
        need(archived.size==strip.size and archived.convert('RGB').tobytes()==strip.tobytes(),'preview integrity')
    return {'jpeg_sha256':IMAGES,'sheet_sha256':sha((d/'thumbnails.png').read_bytes()),'tested_pixels':len(deviations),
        'max_channel_error':max(deviations),'center_rgb':per_image[:4],'jpeg_count':len(per_image),
        'source':'thumbnaild cache in temporary home','screen_capture':False}
if __name__=='__main__':
    print(json.dumps(check_pixels(Path(sys.argv[1]).resolve(),sys.argv[2:]==['--new']),indent=2,sort_keys=True))
