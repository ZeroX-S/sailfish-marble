#!/usr/bin/env python3
"""Restore the prior offline boot pair in scratch using only the new pair and
the earlier audited PID 1 script. Never access any device or target image path.
The known base files are read only as independent byte comparators at the end.
"""
from bundle import *
from unpack import PAIR,IMAGE
import tempfile
NEW_GZ='3ad0df6c6fa0a07cec6f34e3872043d6ccdfe0751a29a6e041e4353c05b01837'
NEW_INIT='57813c385969840c331ad650c3f8158821544d3a7c1aab68e280c36ef1623ce8'
OLD_CPIO='066a147d3ef4085670359ffef5454c63640fe439d7617435e033b6217d439684'
def restore_ramdisk(blob):
    need(sha(blob)==NEW_GZ,'unexpected compressed source')
    raw=gzip.decompress(blob)
    entries=table(raw)
    need(len(entries)==162 and sha(entries[NEW][1])==APP and sha(entries['init'][1])==NEW_INIT,'new version')
    previous=checked(here.parents[1]/'kernel/rescue/init',RESCUE)
    output=bytearray()
    for k,(header,data,mode) in entries.items():
        if k==NEW:continue
        if k=='TRAILER!!!':
            output.extend(header[:124]);break
        if k=='init':
            data=previous
            header=header[:54]+f'{len(data):08X}'.encode()+header[62:]
        output.extend(header);output.extend(data);output.extend(bytes(-len(data)%4))
    output.extend(bytes(-len(output)%512))
    need(sha(output)==OLD_CPIO and len(output)==35643392,'original newc stream')
    restored=table(bytes(output))
    need(NEW not in restored and len(restored)==161,'unexpected reader')
    need(all(entries[k]==v for k,v in restored.items() if k not in ('TRAILER!!!','init')),'other payload changed')
    del raw,entries,restored
    compressed=gzip_slow(output)
    need(sha(compressed)==INIT,'original gzip stream')
    return compressed
def reconstruct(d):
    need(os.getuid()!=0 and d.name=='early-log-20261219','local only')
    with tempfile.TemporaryDirectory(prefix='reverse.',dir=d) as folder,contextlib.ExitStack() as stack:
        scratch=Path(folder)
        src=d/'bundle1'
        fit='offline-only.fit.bin';boot='offline-only.boot.bin'
        new_fit=mapped(stack,src/fit);new_boot=mapped(stack,src/boot)
        need(sha(new_fit)==IMAGE and sha(new_boot)==PAIR,'input pair mismatch')
        code,board=capsule['decode'](new_boot)
        capsule['layout'](code,new_fit,new_boot)
        fields=read_fdt(new_fit)
        payload=bytes(fields['/images/ramdisk/data'])
        del fields
        oldrd=restore_ramdisk(payload)
        room=rewrite_fit(new_fit,scratch/fit,oldrd,expected_init=NEW_GZ)
        restored_fit=mapped(stack,scratch/fit)
        need(room==551504 and sha(restored_fit)==FIT,'FIT not restored')
        needle=b'expected_fit_sha='+IMAGE.encode()+b'\0'
        need(code.count(needle)==1,'loader marker')
        old_code=code.replace(needle,b'expected_fit_sha='+FIT.encode()+b'\0')
        front=gzip_slow(old_code)+board
        need(PAGE+len(front)<OFF,'original loader capacity')
        with (scratch/boot).open('xb') as fp:
            fp.write(new_boot[:8]+struct.pack('<I',len(front))+new_boot[12:PAGE])
            fp.write(front);fp.write(bytes(OFF-fp.tell()))
            for pos in range(0,len(restored_fit),1048576):
                fp.write(restored_fit[pos:pos+1048576]);time.sleep(.025)
            fp.write(bytes(len(new_boot)-fp.tell()))
        restored_boot=mapped(stack,scratch/boot)
        need(sha(restored_boot)==BOOT,'boot not restored')
        capsule['layout'](old_code,restored_fit,restored_boot)
        for path,restored in [(fit,restored_fit),(boot,restored_boot)]:
            base=mapped(stack,directory(d)/path)
            need(len(base)==len(restored) and memoryview(restored)==memoryview(base),'byte mismatch after restore')
        answer=dict(input_fit=IMAGE,input_boot=PAIR,old_init=RESCUE,original_cpio=OLD_CPIO,
            original_ramdisk=sha(oldrd),restored_boot=sha(restored_boot),restored_fit=sha(restored_fit),
            restored_boot_bytes=len(restored_boot),restored_fit_bytes=len(restored_fit),restored_fit_padding=room,
            unchanged_entries=159,reader_removed=True,byte_identical=True,physical_rollback=False)
    need(not scratch.exists(),'cleanup')
    answer['temporary_files_removed']=True
    return answer
if __name__=='__main__':
    os.umask(0o077)
    print(json.dumps(reconstruct(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
