#!/usr/bin/env python3
"""Wave A8 patch for net/qrtr/mhi.c (qrtr-mhi.ko):
When the parent MHI controller (ath11k_pci / WCN6855) is already in MHI_EE_DISABLE
(deferred s2idle cold-resume), skip redundant unprepare in suspend_late and defer
channel prepare in resume_early (returns 0 cleanly; parent invokes resume_early
immediately after deferred mhi_sync_power_up() reaches MHI_EE_AMSS).
"""
import difflib
from pathlib import Path
import sys


def main():
    mhi_file = Path(sys.argv[1])
    patch_out = Path(sys.argv[2])
    old = mhi_file.read_text()
    new = old

    edits = [
        (
            "\tstate = mhi_get_mhi_state(mhi_dev->mhi_cntrl);\n"
            "\t/*\n"
            "\t * If the device is in suspend state, then no need for the\n"
            "\t * client driver to unprepare the channels.\n"
            "\t */\n"
            "\tif (state == MHI_STATE_M3)\n"
            "\t\treturn 0;",
            "\tif (mhi_dev->mhi_cntrl->ee == MHI_EE_DISABLE_TRANSITION)\n"
            "\t\treturn 0;\n"
            "\n"
            "\tstate = mhi_get_mhi_state(mhi_dev->mhi_cntrl);\n"
            "\t/*\n"
            "\t * If the device is in suspend state, then no need for the\n"
            "\t * client driver to unprepare the channels.\n"
            "\t */\n"
            "\tif (state == MHI_STATE_M3)\n"
            "\t\treturn 0;",
        ),
        (
            "\tstate = mhi_get_mhi_state(mhi_dev->mhi_cntrl);\n"
            "\t/*\n"
            "\t * If the device is in suspend state, we won't unprepare channels\n"
            "\t * in suspend callback, therefore no need to prepare channels when\n"
            "\t * resume.\n"
            "\t */\n"
            "\tif (state == MHI_STATE_M3)\n"
            "\t\treturn 0;",
            "\t/* Parent MHI controller deferred cold power-up out of dpm_resume_early;\n"
            "\t * it will invoke resume_early once MHI reaches Mission Mode.\n"
            "\t */\n"
            "\tif (mhi_dev->mhi_cntrl->ee == MHI_EE_DISABLE_TRANSITION)\n"
            "\t\treturn 0;\n"
            "\n"
            "\tstate = mhi_get_mhi_state(mhi_dev->mhi_cntrl);\n"
            "\t/*\n"
            "\t * If the device is in suspend state, we won't unprepare channels\n"
            "\t * in suspend callback, therefore no need to prepare channels when\n"
            "\t * resume.\n"
            "\t */\n"
            "\tif (state == MHI_STATE_M3)\n"
            "\t\treturn 0;",
        ),
    ]

    for target, repl in edits:
        cnt = new.count(target)
        assert cnt == 1, f"net/qrtr/mhi.c: expected 1 occurrence, found {cnt}:\n{target[:160]}"
        new = new.replace(target, repl, 1)

    mhi_file.write_text(new)
    diff = "".join(difflib.unified_diff(
        old.splitlines(keepends=True),
        new.splitlines(keepends=True),
        fromfile="a/net/qrtr/mhi.c",
        tofile="b/net/qrtr/mhi.c",
    ))
    patch_out.parent.mkdir(parents=True, exist_ok=True)
    patch_out.write_text(diff)
    print(f"QRTR_MHI_DEFERRED_PATCH=OK diff_bytes={patch_out.stat().st_size}")


if __name__ == "__main__":
    main()
