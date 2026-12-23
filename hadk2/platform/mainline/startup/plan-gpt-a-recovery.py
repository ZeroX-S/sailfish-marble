#!/usr/bin/env python3
"""Inspect captured GPTs; raw cross-slot activation is disabled.

The original attribute-only planner missed Qualcomm type GUID and UFS boot LUN
state. Its failed implementation remains in the historical reviewed archive.
"""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import uuid
import zlib

BOOT_A_UUID='6fa8317d-3944-4487-9ecb-9840563bc2b8'
def sha(data):return hashlib.sha256(data).hexdigest()
def u32(data,offset):return struct.unpack_from('<I',data,offset)[0]
def u64(data,offset):return struct.unpack_from('<Q',data,offset)[0]
def load(window,geometry,backup):
    sector=geometry['logical_sector'];end=geometry['disk_bytes']//sector-1
    start=geometry['backup_start_lba'] if backup else geometry['primary_start_lba']
    lba=end if backup else 1;at=(lba-start)*sector
    expected_bytes=geometry['backup_window_bytes' if backup else 'primary_window_bytes']
    assert sector==4096 and len(window)==expected_bytes and 0<=at<=len(window)-sector
    header=window[at:at+sector];size=u32(header,12)
    assert header[:8]==b'EFI PART' and u32(header,8)==0x10000 and 92<=size<=sector and u32(header,20)==0
    check=bytearray(header[:size]);struct.pack_into('<I',check,16,0)
    assert zlib.crc32(check)==u32(header,16),'header CRC'
    assert (u64(header,24),u64(header,32))==(lba,1 if backup else end)
    first,last=u64(header,40),u64(header,48);table_lba=u64(header,72)
    count,stride=u32(header,80),u32(header,84);n=count*stride
    assert stride>=128 and stride&(stride-1)==0 and 0<n<=16*1024*1024
    padded=(n+sector-1)//sector*sector;table_at=(table_lba-start)*sector
    assert 0<=table_at and table_at+padded<=len(window)
    assert first>=2+(padded//sector) and first<=last<end-(padded//sector)
    assert table_lba==(start if backup else 2)
    table=window[table_at:table_at+n];crc_ok=zlib.crc32(table)==u32(header,88)
    assert backup or crc_ok,'primary table CRC'
    return dict(header=header,header_at=at,header_size=size,table=table,table_at=table_at,
                table_lba=table_lba,count=count,stride=stride,first=first,last=last,crc_ok=crc_ok)

def boot_entries(g):
    found={}
    for i in range(g['count']):
        at=i*g['stride'];entry=g['table'][at:at+g['stride']]
        if entry[:16]==bytes(16):continue
        name=entry[56:128].decode('utf-16le').split('\0',1)[0]
        if name not in ['boot_a','boot_b']:continue
        assert name not in found,'duplicate boot entry'
        first,last=u64(entry,32),u64(entry,40)
        assert g['first']<=first<=last<=g['last']
        found[name]=dict(offset=at,attrs=u64(entry,48),guid=str(uuid.UUID(bytes_le=entry[16:32])),first=first,last=last)
    assert set(found)=={'boot_a','boot_b'}
    a=found['boot_a'];assert a['guid']==BOOT_A_UUID and a['first']==0x20106 and a['last']-a['first']+1==0xc000
    assert sum((e['attrs']>>50)&1 for e in found.values())==1,'unique active slot'
    return found

def state(entry):
    bits=(entry['attrs']>>48)&255
    return dict(priority=bits&3,active=(bits>>2)&1,tries=(bits>>3)&7,
                successful=(bits>>6)&1,unbootable=(bits>>7)&1,byte=f'{bits:02x}')

def plan(primary,backup,geometry):
    # Qualcomm activation couples boot attributes, type GUIDs and the UFS boot
    # LUN. CRCs and exact byte diffs cannot prove these states agree.
    raise RuntimeError(
        'raw A/B activation is disabled: boot attributes, partition type GUIDs '
        'and the UFS boot LUN must agree; use a reviewed recovery that verifies '
        'all three. Do not flash partition:N as a metadata-only operation '
        '(the reference ABL writer erases the whole LUN).'
    )

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('capture',type=Path);p.add_argument('output',type=Path);a=p.parse_args()
    geometry=json.loads((a.capture/'geometry.json').read_text());primary=(a.capture/'primary.bin').read_bytes();backup=(a.capture/'backup.bin').read_bytes()
    assert sha(primary)==geometry['primary_sha256'] and sha(backup)==geometry['backup_sha256']
    try:plan(primary,backup,geometry)
    except RuntimeError as error:raise SystemExit(str(error))
