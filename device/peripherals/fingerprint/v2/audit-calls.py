"""List all callsites in the pinned fingerprint ELFs and the selected init routines.
Resolve PLT names via GOT relocations, including Android's 24-byte BTI stubs.
Usage in Lima: sudo python3 -B src/audit-calls.py > evidence/calls.txt
"""
from pathlib import Path
import hashlib
import re
import subprocess

ota = Path('ota/vendor')
hal = ota/'lib64/libgf_hal.so'
ca = ota/'lib64/libgf_ca.so'
files = [hal, ca, ota/'lib64/hw/fingerprint.goodix.default.so',
         ota/'lib64/libgoodixhwfingerprint.so',
         ota/'bin/hw/android.hardware.biometrics.fingerprint-service.xiaomi',
         ota/'bin/qseecomd', ota/'lib64/librpmb.so', ota/'lib64/libssd.so',
         ota/'lib64/libQSEEComAPI.so', ota/'lib64/libkeymasterdeviceutils.so',
         ota/'lib64/hw/android.hardware.gatekeeper@1.0-impl-qti.so']
def command(*args):
    return subprocess.check_output(args, text=True)
for path in files:
    print('\nELF', path, hashlib.sha256(path.read_bytes()).hexdigest())
    code = {}
    for line in command('objdump','-d','--no-show-raw-insn',path).splitlines():
        row = re.match(r'\s*([a-f0-9]+):\s+(\S+)\s*(.*)', line)
        if row:
            code[int(row[1],16)] = (row[2],row[3].strip())
    got = {int(p,16):name for p,name in re.findall(
        r'^(\w+)\s+\w+\s+R_AARCH64_JUMP_SLOT\s+\w+\s+(\S+)',
        command('readelf','-rW',path), re.M)}
    names = {}
    sizes = {}
    for line in command('readelf','-sW',path).splitlines():
        row = re.match(r'\s*\d+:\s+(\w+)\s+(\d+)\s+FUNC\s+\S+\s+\S+\s+\d+\s+(\S+)',line)
        if row:
            names[int(row[1],16)] = row[3]
            sizes[row[3]] = (int(row[1],16), int(row[2]))
    for pc,(op,args) in code.items():
        prefix = re.match(r'x16, ([0-9a-f]+)',args)
        if op != 'adrp' or not prefix: continue
        load = re.match(r'x17, \[x16(?:, #(\d+))?\]', code.get(pc+4,('',''))[1])
        if load:
            sym = got.get(int(prefix[1],16) + int(load[1] or '0'))
            if sym:
                names[pc] = sym
                if code.get(pc-4,('',''))[0] == 'bti': names[pc-4] = sym
    def destination(op,args):
        m = re.match(r'([0-9a-f]+)\s',args)
        if not m: return args
        number = int(m[1],16)
        return f'0x{number:x} ' + names.get(number, '')
    if path == hal:
        focus = ['gf_hal_open','gf_hal_device_open','gf_hal_uinput_device_open',
                 'gf_hal_function_init','gf_hal_netlink_recv','gf_hal_device_enable']
        regions = [(n,*sizes[n]) for n in focus]
        for name,start,end in [('Milan',0x5be88,0x5c8d8), ('Oswego M',0x60bcc,0x60df8),
                               ('Milan A',0x53120,0x53340),('Milan AN',0x57a00,0x57e38)]:
            regions.append((name + ' indirect initializer',start,end-start))
    elif path == ca:
        regions = [(n,*sizes[n]) for n in ['gf_ca_open_session','gf_ca_invoke_command',
                   'get_key_from_keymaster','gf_sec_ion_init','gf_sec_ion_malloc']]
    else:
        regions = []
    for name,start,size in regions:
        print(f'\n{name} [0x{start:x},0x{start+size:x})')
        for pc in range(start,start+size,4):
            op,args = code.get(pc,('',''))
            if op in ('bl','blr','br') or op == 'b' and not start <= int(args.split()[0],16) < start+size:
                print(f'  {pc:06x} {op:4} {destination(op,args)}')
    print('\nImage-wide callsite inventory (includes unrelated entry points)')
    for pc,(op,args) in code.items():
        if op in ('bl','blr'):
            print(f'{pc:06x} {op:4} {destination(op,args)}')
