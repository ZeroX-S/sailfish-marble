#!/usr/bin/env python3
"""Make an experimental, board-scoped Turnip patch and check the exact diff.
Uses the existing Mesa thread-mode guard idiom for BR-only RB registers."""
import sys,difflib,hashlib
from pathlib import Path
source=Path(sys.argv[1])
file='src/freedreno/vulkan/tu_cmd_buffer.cc'
h=hashlib.sha256(source.read_bytes()).hexdigest()
if h!='bdb1fcd2c3e3237cc40908299d9f2f11171cb4661f30c9f9e2ed362eeea4846f':raise ValueError(h)
s=source.read_text()
lhs='      tu_cs_emit_regs(cs, RB_CCU_CNTL(A7XX,'
rhs='         .concurrent_unresolve_mode = unresolve_mode,\n      ));'
assert s.count(lhs)==s.count(rhs)==1
start=s.index(lhs);end=s.index(rhs,start)+len(rhs)
guard="""      /* Marble: CP dispatches static state on both threads.  The RB
       * control belongs on BR, just like the other BR-only RB registers
       * below. Keep the register value, waits and cache state unchanged.
       */
      const bool marble_br_only = phys_dev->dev_id.chip_id == 0x07030002;
      if (marble_br_only)
         tu_cond_exec_start(cs, CP_COND_REG_EXEC_0_MODE(THREAD_MODE) |
                                CP_COND_REG_EXEC_0_BR);

"""
finish="""

      if (marble_br_only)
         tu_cond_exec_end(cs);"""
t=s[:start]+guard+s[start:end]+finish+s[end:]
assert t.count('tu_cond_exec_start(')==s.count('tu_cond_exec_start(')+1
assert t.count('tu_cond_exec_end(')==s.count('tu_cond_exec_end(')+1
assert t.count(s[start:end])==1
assert t.replace(guard,'').replace(finish,'')==s
print(''.join(difflib.unified_diff(s.splitlines(True),t.splitlines(True),fromfile='a/'+file,tofile='b/'+file)),end='')
