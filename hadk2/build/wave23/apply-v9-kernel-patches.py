#!/usr/bin/env python3
"""Apply exact Wave 23 kernel patches (Wave 22 pcie-qcom s2idle OPP + Wave 23 dwc3-qcom peripheral L2)."""
import difflib
from pathlib import Path
import sys


def apply_and_diff(root: Path, rel: str, edits: list[tuple[str, str]]) -> str:
    p = root / rel
    old = p.read_text()
    new = old
    for target, repl in edits:
        cnt = new.count(target)
        assert cnt == 1, f'{rel}: expected 1 occurrence of target, found {cnt}:\n{target[:140]}'
        new = new.replace(target, repl, 1)
    p.write_text(new)
    return ''.join(difflib.unified_diff(
        old.splitlines(keepends=True),
        new.splitlines(keepends=True),
        fromfile=f'a/{rel}',
        tofile=f'b/{rel}',
    ))


def main():
    linux_root = Path(sys.argv[1])
    patch_dir = Path(sys.argv[2])
    patch_dir.mkdir(parents=True, exist_ok=True)

    # 1. Retain Wave 22 pcie-qcom.c s2idle OPP/interconnect fix (WCN6855 M3 stability)
    pcie_diff = apply_and_diff(linux_root, 'drivers/pci/controller/dwc/pcie-qcom.c', [
        (
            '''\t\t/*
\t\t * Only disable CPU-PCIe interconnect path if the suspend
\t\t * is non-S2RAM.  On some platforms, DBI access can happen
\t\t * very late during S2RAM and a non-active CPU-PCIe
\t\t * interconnect path may lead to NoC error.
\t\t */
\t\tif (pm_suspend_target_state != PM_SUSPEND_MEM) {''',
            '''\t\t/*
\t\t * Only disable CPU-PCIe interconnect path and OPP if the
\t\t * suspend is neither S2RAM nor s2idle.  On some platforms,
\t\t * DBI access can happen very late during S2RAM, and during
\t\t * s2idle with an active link (e.g. WoWLAN / MHI M3),
\t\t * dropping OPP collapses PCIe-MEM/CPU-PCIe bandwidth and CX
\t\t * voltage corner while the endpoint remains powered.
\t\t */
\t\tif (pm_suspend_target_state != PM_SUSPEND_MEM &&
\t\t    pm_suspend_target_state != PM_SUSPEND_TO_IDLE) {'''
        ),
        (
            '''\t} else {
\t\tif (pm_suspend_target_state != PM_SUSPEND_MEM) {
\t\t\tif (pcie->use_pm_opp) {''',
            '''\t} else {
\t\tif (pm_suspend_target_state != PM_SUSPEND_MEM &&
\t\t    pm_suspend_target_state != PM_SUSPEND_TO_IDLE) {
\t\t\tif (pcie->use_pm_opp) {'''
        ),
    ])
    (patch_dir / '0002-pcie-qcom-keep-opp-and-icc-in-s2idle.patch').write_text(pcie_diff)

    # 2. Wave 23 dwc3-qcom.c: only warn about HS-PHY not in L2 in host mode.
    # In peripheral (gadget) mode, the USB host controls L2 entry; logging
    # dev_err on every s2idle cycle while USB is attached/U0 is spurious.
    dwc3_diff = apply_and_diff(linux_root, 'drivers/usb/dwc3/dwc3-qcom.c', [
        (
            '''\tfor (i = 0; i < qcom->num_ports; i++) {
\t\tval = readl(qcom->qscratch_base + pwr_evnt_irq_stat_reg[i]);
\t\tif (!(val & PWR_EVNT_LPM_IN_L2_MASK))
\t\t\tdev_err(qcom->dev, "port-%d HS-PHY not in L2\\n", i + 1);
\t}''',
            '''\tif (dwc3_qcom_is_host(qcom)) {
\t\tfor (i = 0; i < qcom->num_ports; i++) {
\t\t\tval = readl(qcom->qscratch_base + pwr_evnt_irq_stat_reg[i]);
\t\t\tif (!(val & PWR_EVNT_LPM_IN_L2_MASK))
\t\t\t\tdev_err(qcom->dev, "port-%d HS-PHY not in L2\\n", i + 1);
\t\t}
\t}'''
        ),
    ])
    (patch_dir / '0003-dwc3-qcom-host-only-l2-check.patch').write_text(dwc3_diff)
    print('V9_KERNEL_PATCHES=OK', len(pcie_diff), len(dwc3_diff))


if __name__ == '__main__':
    main()
