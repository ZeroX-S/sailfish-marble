#!/usr/bin/env python3
"""Patch KGSL adreno_gen7.c to log the known non-fatal Marble UM/SQE AHB error
(0x10008e07 / 0x12144) once per boot at info level instead of flooding
dev_crit_ratelimited into dmesg and systemd-journald.
"""
import difflib
from pathlib import Path
import sys


OLD = """\tcase GEN7_INT_AHBERROR:
\t\t{
\t\tu32 err_details_0, err_details_1;

\t\tkgsl_regread(device, GEN7_CP_RL_ERROR_DETAILS_0, &err_details_0);
\t\tkgsl_regread(device, GEN7_CP_RL_ERROR_DETAILS_1, &err_details_1);
\t\tdev_crit_ratelimited(dev,
\t\t\t"CP: AHB bus error, CP_RL_ERROR_DETAILS_0:0x%x CP_RL_ERROR_DETAILS_1:0x%x\\n",
\t\t\terr_details_0, err_details_1);
\t\tbreak;
\t\t}"""

NEW = """\tcase GEN7_INT_AHBERROR:
\t\t{
\t\tu32 err_details_0, err_details_1;

\t\tkgsl_regread(device, GEN7_CP_RL_ERROR_DETAILS_0, &err_details_0);
\t\tkgsl_regread(device, GEN7_CP_RL_ERROR_DETAILS_1, &err_details_1);
\t\tif (err_details_0 == 0x10008e07 && err_details_1 == 0x12144)
\t\t\tdev_info_once(dev,
\t\t\t\t"CP: AHB bus error (non-fatal UM/SQE), CP_RL_ERROR_DETAILS_0:0x%x CP_RL_ERROR_DETAILS_1:0x%x (suppressing further identical reports)\\n",
\t\t\t\terr_details_0, err_details_1);
\t\telse
\t\t\tdev_crit_ratelimited(dev,
\t\t\t\t"CP: AHB bus error, CP_RL_ERROR_DETAILS_0:0x%x CP_RL_ERROR_DETAILS_1:0x%x\\n",
\t\t\t\terr_details_0, err_details_1);
\t\tbreak;
\t\t}"""


def main():
    kgsl_dir = Path(sys.argv[1])
    patch_out = Path(sys.argv[2])
    target = kgsl_dir / "adreno_gen7.c"
    old = target.read_text()
    cnt = old.count(OLD)
    assert cnt == 1, f"adreno_gen7.c: expected 1 occurrence, found {cnt}"
    new = old.replace(OLD, NEW, 1)
    target.write_text(new)
    diff = "".join(difflib.unified_diff(
        old.splitlines(keepends=True),
        new.splitlines(keepends=True),
        fromfile="a/adreno_gen7.c",
        tofile="b/adreno_gen7.c",
    ))
    patch_out.write_text(diff)
    print(f"WROTE_KGSL_PATCH={patch_out} bytes={patch_out.stat().st_size}")


if __name__ == "__main__":
    main()
