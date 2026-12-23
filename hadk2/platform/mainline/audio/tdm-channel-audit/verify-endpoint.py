#!/usr/bin/env python3
"""Replay the actual r56 TDM, MFC and stereo mapping functions offline."""
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
d = Path(sys.argv[1])
cal = json.loads(Path(sys.argv[2]).read_text())


def check(ok, detail):
    if not ok:
        raise ValueError(detail)


def source(name, digest):
    data = (d / name).read_bytes()
    check(hashlib.sha256(data).hexdigest() == digest, name)
    return data.decode()


h = source('reference/audioreach.h', 'b8f05122ceb6d4da3c9f1e906beb522e4d773fd7561f924260d6bf87e6249743')
old = source('candidate/audioreach.c', '62770111afafddc313c841d8672d0b4d132a907de3e588225c8cadb52a524683')
new = source('endpoint/audioreach.c', '8e8dd3d86d32652442091254b245f01c4dbc7236f288a72b3e8425fdd27eb6eb')
check(cal['capture_sha256'] == 'b63da398cdff12cd0e74eac5cef37410c9047f822b2d3e36b453f8611664c1d0', 'V9 ACDB')
check(cal['inputs']['modules']['device56.tdm_rx1']['256'] == 0, 'existing lane')


def block(text, start, end):
    i = text.index(start)
    return text[i:text.index(end, i)]


def func(text, name):
    return block(text, name, '\n}') + '\n}\n'


def macro(name):
    return re.search('^#define ' + name + r'\s+[^\n]+', h, re.MULTILINE)[0]


types = [
    *(macro(s) for s in ('APM_CMD_SET_CFG', 'MODULE_ID_TDM_SINK', 'MODULE_ID_TDM_SOURCE',
                          'DATA_FORMAT_FIXED_POINT', 'PARAM_ID_MFC_OUTPUT_MEDIA_FORMAT')),
    block(h, 'struct apm_cmd_header {', 'struct apm_module_param_shared_data'),
    block(h, '#define PARAM_ID_TDM_INTF_CFG', '#define I2S_INTF_TYPE_PRIMARY'),
    block(h, '#define PARAM_ID_HW_EP_MF_CFG', '#define APM_CONTAINER_PROP_ID_PARENT_CONTAINER_ID'),
    block(h, 'struct param_id_mfc_media_format {', 'struct param_id_gapless_early_eos_delay_t'),
    block(h, 'struct audioreach_module_config {', '/* Packet Allocation routines */'),
    block(new, 'struct apm_tdm_module_intf_cfg {', 'struct apm_module_hw_ep_power_mode_cfg {'),
    re.search('^static unsigned int marble_tdm_endpoint = .*;', new, re.M)[0]
]
tdm = 'static int audioreach_tdm_set_media_format('
functions = [
    func(new, 'void audioreach_set_default_channel_mapping('),
    # The unmodified r56 MFC loops with int i against a u32 channel count.
    '#pragma GCC diagnostic push',
    '#pragma GCC diagnostic ignored "-Wsign-compare"',
    func(new, 'static int audioreach_mfc_set_media_format('),
    '#pragma GCC diagnostic pop',
    func(old, tdm).replace('audioreach_tdm_set_media_format', 'old_tdm_set_media_format'),
    func(new, 'static bool marble_music_sink('),
    func(new, tdm)
]
for key in ['void audioreach_set_default_channel_mapping(', 'static int audioreach_mfc_set_media_format(',
            'static int audioreach_shmem_set_media_format(']:
    check(func(old, key) == func(new, key), key)
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)
    (path / 'types.h').write_text('\n'.join(types))
    (path / 'functions.h').write_text('\n'.join(functions))
    exe = path / 'test'
    subprocess.run([os.environ.get('CC', 'cc'), '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-O1',
                    '-fsanitize=address,undefined', '-fno-sanitize-recover=all', '-I', tmp,
                    str(here / 'test-endpoint.c'), '-o', str(exe)], check=True)
    rows = dict(line.split() for line in subprocess.check_output([exe], text=True).splitlines())

untouched = int(rows.pop('untouched'))
packets = {name: bytes.fromhex(value) for name, value in rows.items()}
check(untouched == 75, 'scope')
check(packets['native9'] == packets['mode0'] == packets['next'], 'rollback')
check(packets['mode2'] == packets['inflight'], 'changed mode inside SET_CFG')
check(packets['mfc'] == struct.pack('<5I4H', 0x6060, 0x8001024, 12, 0, 96000, 32, 2, 1, 2), 'MFC channel order')
check(len(packets['mode0']) == len(packets['mode1']) == 80, 'two records')
check([i for i, (a, b) in enumerate(zip(packets['mode0'], packets['mode1'])) if a != b] == [8, 56],
      'unexpected changes to mode 1')
check(packets['mode0'][8] == 32 and packets['mode0'][56] == 16, 'native9 field sizes')

# Construct expected payloads from ACDB, not the patched kernel structures.
# Replace only the instance ID and adapt the 3-channel endpoint count to 2.
v9 = cal['v9']
intf = struct.pack('<I', 0x6061) + bytes.fromhex(v9['supported_stereo_tdm'])[4:]
hw = bytearray.fromhex(v9['media_sink']['0x8001017'])
check(hw[6:8] == b'\x03\0', 'three output slots in grouped V9')
hw[6] = 2
lane = bytes.fromhex(v9['media_sink']['0x800106a'])


def param(pid, data):
    return struct.pack('<4I', 0x6061, pid, len(data), 0) + data + bytes((-len(data)) % 8)


ep = param(0x8001017, hw)
check(packets['mode1'] == intf + ep, 'V9 sizes')
check(packets['mode2'] == intf + param(0x800106a, lane) + ep, 'V9 lane')
print(json.dumps(dict(transport='memory stub, no ADSP or audio hardware', slot_mask=3,
                      channel_map=[1, 2], rollback_matches_native9=True, per_request_mode=True,
                      unaffected_comparisons=untouched, allocation_or_transport_failure_cases=6,
                      v9_media_lane=int.from_bytes(lane, 'little'), parameter_sizes=[28, 4, 12],
                      packets=rows), indent=2))
