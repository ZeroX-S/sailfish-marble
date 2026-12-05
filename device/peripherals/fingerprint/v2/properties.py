"""Seed the existing legacy Bionic property area format for the private HAL."""
import struct
import sys
from pathlib import Path

def build(props):
    data = bytearray(131072)
    used = 112  # root node plus dirty value backup
    def reserve(size):
        nonlocal used
        pos = used
        used += (size + 3) & ~3
        assert used <= len(data)-128
        return pos
    def field(offset):
        return struct.unpack_from('<I', data, 128+offset)[0]
    def store(offset, value):
        struct.pack_into('<I', data, 128+offset, value)
    for name, value in props:
        name, value = name.encode(), value.encode()
        assert len(value) < 92
        parent = 0
        for token in name.split(b'.'):
            link = parent+16
            while field(link):
                node = field(link)
                key = bytes(data[148+node:148+node+field(node)])
                if key == token:
                    break
                link = node+(8 if (len(token),token)<(len(key),key) else 12)
            else:
                node = reserve(21+len(token))
                store(link,node)
                store(node,len(token))
                data[148+node:148+node+len(token)] = token
            parent = node
        pos = reserve(97+len(name))
        store(parent+4,pos)
        struct.pack_into('<I92s',data,128+pos,len(value)<<24,value)
        data[224+pos:224+pos+len(name)] = name
    struct.pack_into('<4I',data,0,used,1,0x504f5250,0xfc6ed0ab)
    return data

def load_properties(vendor_build_prop):
    properties = dict(line.split('=',1) for line in vendor_build_prop.read_text().splitlines()
                  if line.startswith(('persist.vendor.fingerprint.', 'vendor.gatekeeper.disable_spu=')))
    assert properties['vendor.gatekeeper.disable_spu'] == 'true'
    assert properties['persist.vendor.fingerprint.type'] == 'side'
    properties.update({'servicemanager.ready':'true','hwservicemanager.ready':'true','ro.treble.enabled':'true',
                   'ro.hardware':'qcom','ro.board.platform':'taro','ro.debuggable':'0','ro.build.version.sdk':'35',
                   'ro.vendor.build.version.sdk':'35','ro.property_service.version':'2',
                   'sys.boot_completed':'1','persist.vendor.sys.fp.vendor':'none'})
    return properties


if __name__ == '__main__':
    Path(sys.argv[2]).write_bytes(build(load_properties(Path(sys.argv[1])).items()))

