#!/usr/bin/env python3
"""Add BR guards to the two non-context RB entries in FD725's a730 table."""
import hashlib,sys,difflib
from pathlib import Path
s=Path(sys.argv[1]).read_bytes()
if hashlib.sha256(s).hexdigest()!='22e404606fd55c7b142cf4ec20bb2c464ca5f469ccae8164ce5518bdf5cb81a8':
    raise ValueError('apply the static CCU patch first')
base=s.decode()
key='      tu_cs_emit_write_reg(cs, magic_reg.reg, value);'
assert base.count(key)==1
code="""      /* Only the non-context RB entries from a730_raw_magic_regs.
       * Leave the context register RB_LRZ_CNTL2 on its normal path. */
      const bool marble_rb = CHIP == A7XX &&
         phys_dev->dev_id.chip_id == 0x07030002 &&
         (magic_reg.reg == REG_A7XX_RB_UNKNOWN_8E79 ||
          magic_reg.reg == REG_A7XX_RB_CCU_DBG_ECO_CNTL);
      if (marble_rb)
         tu_cond_exec_start(cs, CP_COND_REG_EXEC_0_MODE(THREAD_MODE) |
                                CP_COND_REG_EXEC_0_BR);
""" +key+ """
      if (marble_rb)
         tu_cond_exec_end(cs);"""
t=base.replace(key,code)
file='src/freedreno/vulkan/tu_cmd_buffer.cc'
print(''.join(difflib.unified_diff(base.splitlines(True),t.splitlines(True),fromfile='a/'+file,tofile='b/'+file)),end='')
