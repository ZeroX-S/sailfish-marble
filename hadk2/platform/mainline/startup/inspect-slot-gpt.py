#!/usr/bin/env python3
"""Read-only Marble GPT semantic check; never creates a repair image."""
import argparse
import importlib.util
import json
from pathlib import Path
import struct
import uuid

GENERIC = '77036cd4-03d5-42bb-8ed1-37e5a88baa34'
TYPES = {'boot': '20117f86-e985-4357-b9ee-374bc1d8487d',
         'abl': 'bd6928a1-4ce0-a038-4f3a-1495e3eddffb'}
spec = importlib.util.spec_from_file_location('slot_gpt_parser', Path(__file__).with_name('plan-gpt-a-recovery.py'))
parser = importlib.util.module_from_spec(spec)
spec.loader.exec_module(parser)

def inspect(data, geometry):
    g = parser.load(data, geometry, False)
    boots = parser.boot_entries(g)
    active = next(name[-1] for name, e in boots.items() if parser.state(e)['active'])
    entries = {}
    for index in range(g['count']):
        row = g['table'][index*g['stride']:(index+1)*g['stride']]
        if row[:16] == bytes(16):
            continue
        name = row[56:128].decode('utf-16le').split('\0', 1)[0]
        if name in ['boot_a', 'boot_b', 'abl_a', 'abl_b']:
            if name in entries:
                raise ValueError('duplicate slot partition: '+name)
            entries[name] = dict(type_guid=str(uuid.UUID(bytes_le=row[:16])),
                                 unique_guid=str(uuid.UUID(bytes_le=row[16:32])),
                                 first_lba=struct.unpack_from('<Q', row, 32)[0],
                                 last_lba=struct.unpack_from('<Q', row, 40)[0])
    checks = []
    for prefix, real_type in TYPES.items():
        for slot in ['a', 'b']:
            expected = real_type if slot == active else GENERIC
            name = prefix+'_'+slot
            checks.append(dict(partition=name, expected_type=expected,
                               observed_type=entries[name]['type_guid'],
                               matches=entries[name]['type_guid'] == expected))
    return dict(active_slot_from_boot_attributes=active,
                boot_attributes={name: parser.state(e) for name, e in boots.items()},
                boot_and_abl_type_checks=checks,
                type_guids_match_active_slot=all(c['matches'] for c in checks),
                gpt_primary_crc_valid=g['crc_ok'],
                ufs_boot_lun='not-observable-from-GPT-capture',
                complete_slot_state_verified=False,
                phone_reads=0, phone_writes=0)

if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('primary', type=Path)
    ap.add_argument('geometry', type=Path)
    args = ap.parse_args()
    result = inspect(args.primary.read_bytes(), json.loads(args.geometry.read_text()))
    print(json.dumps(result, indent=2))
    raise SystemExit(0 if result['type_guids_match_active_slot'] else 2)
