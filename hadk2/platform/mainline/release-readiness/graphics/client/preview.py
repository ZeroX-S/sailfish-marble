#!/usr/bin/env python3
"""View ONLY synthetic grayscale buffers made by the private calculator.
There is no device, screenshot API, or display socket in this tool."""
from pathlib import Path
import struct,sys,gzip,zlib,hashlib,re
PREFIX=b'P5\n1080 2400\n255\n'
def pgm(folder,n,k):
    name=f'{n}-{k}.pgm'
    data=gzip.decompress((folder/(name+'.gz')).read_bytes())
    if len(data)!=2592017 or not data.startswith(PREFIX):raise ValueError('geometry')
    marker='isolated_frame='+name+'|sha256='+hashlib.sha256(data).hexdigest()
    if (folder/'suite.log').read_text().splitlines().count(marker)!=1:raise ValueError('sample')
    return data[len(PREFIX):]
def chunk(tag,payload):
    return struct.pack('>I',len(payload))+tag+payload+struct.pack('>I',zlib.crc32(tag+payload))
def output(data,w,h,dest):
    if len(data)!=w*h:raise ValueError('size')
    body=b''.join(b'\0'+data[y*w:y*w+w] for y in range(h))
    content=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',w,h,8,0,0,0,0))
    content+=chunk(b'IDAT',zlib.compress(body,3))+chunk(b'IEND',b'')
    dest.write_bytes(content)
def strip(folder,n):
    if not re.fullmatch('calc[0-9]+',folder.name) or n not in range(4):raise ValueError('private files')
    stages=5 if n<2 else 3
    frames=[pgm(folder,n,i) for i in range(stages)]
    step=4
    out=bytearray()
    for y in range(0,2400,step):
        for data in frames:
            out.extend(data[y*1080:(y+1)*1080:step])
            out.extend(b'\x66'*4)
    dest=folder/f'model-{n}.png'
    output(bytes(out),274*stages,600,dest)
    return dest
if __name__=='__main__':print(strip(Path(sys.argv[1]),int(sys.argv[2])))
