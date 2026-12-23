"""Extract DSME's public modules[] list from the pinned ARM64 startup module.
No module_init or system-bus calls. Run in the ARM64 builder only.
"""
import ctypes as C
import hashlib,os,re,sys
from pathlib import Path
p=Path(sys.argv[1])
if hashlib.sha256(p.read_bytes()).hexdigest() != '2ff6e626e60e620f8b52663b3f6a4e35e33752a74049f29bd111ffa08b6bd42f':
    sys.exit('DSME startup binary changed; re-audit its module list')
lib=C.CDLL(str(p),mode=os.RTLD_LAZY|os.RTLD_LOCAL)
mods=(C.c_char_p*22).in_dll(lib,'modules')
if mods[-1] is not None: sys.exit('unexpected size')
order=[b.decode('ascii') for b in mods[:-1]]
assert len(set(order))==21 and all(re.fullmatch('[a-z_0-9]+[.]so',x) for x in order)
assert order[-1]=='dbusautoconnector.so'
assert order.index('thermalmanager.so')<order.index('thermalsensor_generic.so')
print(*order,sep='\n')
