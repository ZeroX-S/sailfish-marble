#!/usr/bin/env python3
"""Check archived V9 speaker subgraphs and the actual r56 widget tokens offline."""
import hashlib
import json
from pathlib import Path
import runpy
import struct
import subprocess
import sys
import xml.etree.ElementTree as ET


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def unpack_apm(data):
    while data:
        iid, pid, size, status = struct.unpack_from('<4I', data)
        stride = 16 + ((size + 7) & ~7)
        require(not status and 0 < size and stride <= len(data), 'bad APM header')
        require(not any(data[16 + size:stride]), 'nonzero padding')
        yield iid, pid, data[16:16 + size]
        data = data[stride:]


def links(data):
    for _, pid, payload in unpack_apm(data):
        if pid == 0x08001004:
            count, = struct.unpack_from('<I', payload)
            require(len(payload) == 4 + 16 * count, 'invalid link table')
            yield from struct.iter_unpack('<4I', payload[4:])


def parse(path):
    groups = {'media': [], 'vi': [], 'vector': []}
    supported = 0
    for line in path.read_text().splitlines():
        key, n, *fields = line.split()
        if key == 'supported':
            supported = int(n)
            continue
        data = bytes.fromhex(''.join(fields))
        require(int(n) == len(data), 'wrong record size')
        if key in groups:
            kv = list(struct.iter_unpack('<II', data))
            require(len(kv) == len(dict(kv)), 'duplicate key')
            group = {'keys': dict(kv)}
            groups[key].append(group)
        else:
            require(key not in group, 'duplicate record')
            group[key] = data
    require(len(groups['media']) == 2 and len(groups['vi']) == 1, 'missing calibration')
    require(supported == len(groups['vector']) == 488, 'incomplete GKV inventory')
    return groups


def sink(group, target):
    return {p: v for m, p, v in unpack_apm(group['default-cal']) if m == target}


def verify_groups(groups):
    media = groups['media']
    all_vectors = groups['vector']
    vi = sink(groups['vi'][0], 0x4308)
    require(vi[0x800106a] == struct.pack('<I', 1), 'unexpected VI lane')
    for i, g in enumerate(media, 1):
        require(g['keys'] == {0xa1000000: 0xa1000001, 0xab000000: i,
                              0xa2000000: 0xa2000001, 0xac000000: 0xac000002}, 'wrong use case')
        require(any(g['keys'] == v['keys'] and g['graph'] == v['graph'] and g['links'] == v['links']
                    for v in all_vectors), 'media instance absent from inventory')
        edges = set(links(g['spf'] + g['links']))
        require({(0x4174, 1, 0x4012, 2), (0x4012, 1, 0x48ba, 2), (0x48ba, 1, 0x42d3, 2),
                 (0x42d3, 1, 0x418e, 2), (0x418e, 1, 0x4006, 2),
                 (0x4006, 1, 0x4007, 2), (0x4007, 1, 0x428f, 2)} <= edges,
                'incomplete media path')
        require(not any(e[2:] == (0x4006, 4) for e in edges), 'media drives auxiliary input')
        params = sink(g, 0x428f)
        require(params[0x8001017] == struct.pack('<IHHI', 96000, 32, 3, 1), 'HW EP')
        require(params[0x8001018] == struct.pack('<I', 1), 'frame factor')
        require(params[0x800106a] == struct.pack('<I', 2), 'DOUT lane')
        require(params[0x800113c] == struct.pack('<4I', 0, 0, 4, 0), 'DOUT clock')
        for key, mask in [('tdm2', 3), ('tdm3', 7)]:
            expect = struct.pack('<IIHHI6H', 0, 2, 1, 1, mask, 4, 32, 0, 0, 1, 0)
            require(list(unpack_apm(g[key])) == [(0x428f, 0x800101b, expect)], key)
        require(list(unpack_apm(g['mask3'])) == [(0x4006, pid, bytes(4))
                for pid in (0x80011bd, 0x80011be)], '2-channel mux tag')
        (a, b, route), (c, d, fmt) = unpack_apm(g['mask7'])
        require((a, b, c, d) == (0x4006, 0x80011bd, 0x4006, 0x80011be), 'mux tags')
        count, = struct.unpack_from('<I', route)
        mux = list(struct.iter_unpack('<4I', route[4:]))
        require(count == 3 and mux == [(2, 0, 1, 0), (2, 1, 1, 1), (4, 0, 1, 2)], 'unexpected mapping')
        require(struct.unpack('<IIHHI4H', fmt) == (1, 1, 32, 31, 3, 1, 2, 3, 0), 'Q31 output')
    extra = []
    for v in all_vectors:
        for src, out, dst, port in links(v.get('links', b'')):
            if (dst, port) == (0x4006, 4):
                require((src, out) == (0x42bb, 1) and v['keys'].get(0xa2000000) == 0xa200000a,
                        'unclassified mux port 4 source')
                extra.append({hex(k): hex(t) for k, t in v['keys'].items()})
    require(len(extra) == 2, 'unexpected aux routes')
    return dict(queried_vectors=len(all_vectors), speaker_instances=len(media),
                selected_group=dict(rate=96000, channels=3, slots=4, mask=7, bits=32, q=31),
                mux_input_port_channel_to_output_port_channel=mux,
                incoming_inter_subgraph_links_to_port4=extra, port4_connected_in_music=False,
                media_lane_mask=2, feedback_lane_mask=1, frame_size_factor=1,
                media_sink={hex(k): v.hex() for k, v in params.items()},
                supported_stereo_tdm=media[0]['tdm2'].hex(),
                stereo_mux_counts=[0, 0], stereo_is_group_default=False)


def package_file(pkg, path):
    return subprocess.check_output(['tar', '-xOf', pkg, './' + path])


def verify_rpms(v9, r56):
    require(sha(v9.read_bytes()) == '2410e40279722efde64eaea0c59b9952297ba7e4f4af3f2de80b111dcc755377',
            'wrong archived V9 RPM')
    inputs = {
        'etc/usecaseKvManager.xml': '5eacad9f1994bda198ae2a1a2e95ed53c536cedf7e4c78e130df5eb1406a94c2',
        'etc/resourcemanager_ukee_mtp.xml': 'f5ed07b77f55895b762cb4859bfff7a9b6e87d20afb628a654b29f61e77e7c57',
        'lib/firmware/acdbdata/ukee_mtp/Forte_acdb_cal.acdb': 'dbc60be1796963bea9c6ef29ac472f47ebc01b9c7ca8dfae9cb617df1b8c4349',
        'lib/firmware/acdbdata/ukee_mtp/Forte_workspaceFileXml.qwsp': '917813f84c9c050b728a6c859505c3f2f5bff3babcdd48c4feafe7218690e916',
        'usr/lib64/marble-audioreach/libacdb.so': 'c4b933c5fcfee74ef7b22736b3f4c2a27dacd651af9df5defdca0e34a533a06f'
    }
    for path, digest in inputs.items():
        require(sha(package_file(v9, path)) == digest, path)
    rm = ET.fromstring(package_file(v9, 'etc/resourcemanager_ukee_mtp.xml'))
    require(rm.find('.//group_device_cfg/speaker/group_dev').attrib ==
            dict(sample_rate='96000', channels='3', bit_fmt='PAL_AUDIO_FMT_PCM_S32_LE', slot_mask='7'),
            'V9 speaker group')
    require(sha(r56.read_bytes()) == '161eaeb216e704d655d43319102e9c4b5574327e106579441ca4c1761cb483bf',
            'r56 audio RPM')
    topo = package_file(r56, 'lib/firmware/qcom/sm8450/SM8475-Xiaomi-Marble-tplg.bin')
    require(sha(topo) == 'b21297a22185bf8beeb5702f78a640496f562e4641e3fff3ef2cdc94745b76c2', 'r56 topology')
    helper = r56.parents[2] / 'sources/audio/assemble-topology.py'
    require(sha(helper.read_bytes()) == '804cad065f8faa9d189f945537c78c2ae0d4926ad28022b430ebc37a71eff991', 'topology reader')
    lib = runpy.run_path(str(helper))
    modules = {}
    for h, data in lib['blocks'](topo):
        if h[3] != lib['WIDGET']:
            continue
        for name, blob in lib['widgets'](data, h[8]):
            if name not in (b'device56.tdm_rx1', b'device56.mfc1'):
                continue
            tokens = {}
            t = blob[132:]
            while t:
                size, kind, n = struct.unpack_from('<III', t)
                require(kind == 4 and size == 12 + n * 8 and size <= len(t), 'topology tokens')
                tokens.update(struct.iter_unpack('<II', t[12:size]))
                t = t[size:]
            modules[name.decode()] = tokens
    t = modules['device56.tdm_rx1']
    require([t[k] for k in (1, 200, 201, 250, 251, 253, 256)] ==
            [56, 0x700100e, 0x6061, 2, 0, 1, 0], 'wrong r56 TDM backend')
    require(modules['device56.mfc1'][209] == t[201], 'MFC not directly connected')
    return dict(v9_files=inputs, r56_topology=sha(topo), modules=modules)


if __name__ == '__main__':
    raw, old, new = map(Path, sys.argv[1:])
    result = dict(capture_sha256=sha(raw.read_bytes()), inputs=verify_rpms(old, new),
                  v9=verify_groups(parse(raw)))
    print(json.dumps(result, indent=2))
