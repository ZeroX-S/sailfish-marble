#!/usr/bin/env python3
"""Apply exact Wave 22 edits to pcie-qcom.c and ath11k sources, emitting valid unified diffs."""
import difflib
from pathlib import Path
import sys


def apply_and_diff(root: Path, rel: str, edits: list[tuple[str, str]]) -> str:
    p = root / rel
    old = p.read_text()
    new = old
    for target, repl in edits:
        cnt = new.count(target)
        assert cnt == 1, f'{rel}: expected 1 occurrence of target, found {cnt}:\n{target[:120]}'
        new = new.replace(target, repl, 1)
    p.write_text(new)
    return ''.join(difflib.unified_diff(
        old.splitlines(keepends=True),
        new.splitlines(keepends=True),
        fromfile=f'a/{rel}',
        tofile=f'b/{rel}',
    ))


def main():
    mode = sys.argv[1]
    root = Path(sys.argv[2])
    patch_out = Path(sys.argv[3])

    if mode == 'pcie':
        diff = apply_and_diff(root, 'drivers/pci/controller/dwc/pcie-qcom.c', [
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
        patch_out.write_text(diff)
    elif mode == 'ath11k':
        parts = []
        parts.append(apply_and_diff(root, 'core.h', [
            (
                'void ath11k_core_pm_notifier_unregister(struct ath11k_base *ab);',
                '''static inline bool ath11k_core_in_reset(struct ath11k_base *ab)
{
\treturn ab->is_reset ||
\t       atomic_read(&ab->reset_count) > 0 ||
\t       test_bit(ATH11K_FLAG_CRASH_FLUSH, &ab->dev_flags) ||
\t       test_bit(ATH11K_FLAG_RECOVERY, &ab->dev_flags);
}

bool ath11k_core_wow_s2idle_only(struct ath11k_base *ab);
void ath11k_core_pm_notifier_unregister(struct ath11k_base *ab);'''
            ),
        ]))
        parts.append(apply_and_diff(root, 'core.c', [
            (
                '''int ath11k_core_suspend(struct ath11k_base *ab)
{
\tint ret;

\tret = ath11k_core_continue_suspend_resume(ab);''',
                '''int ath11k_core_suspend(struct ath11k_base *ab)
{
\tint ret;

\tif (ath11k_core_in_reset(ab)) {
\t\tath11k_warn(ab, "deferring suspend while reset/recovery is in progress\\n");
\t\treturn -EBUSY;
\t}

\tret = ath11k_core_continue_suspend_resume(ab);'''
            ),
            (
                '''int ath11k_core_suspend_late(struct ath11k_base *ab)
{
\tint ret;

\tret = ath11k_core_continue_suspend_resume(ab);''',
                '''int ath11k_core_suspend_late(struct ath11k_base *ab)
{
\tint ret;

\tif (ath11k_core_in_reset(ab)) {
\t\tath11k_warn(ab, "deferring late suspend while reset/recovery is in progress\\n");
\t\treturn -EBUSY;
\t}

\tret = ath11k_core_continue_suspend_resume(ab);'''
            ),
            (
                '''\tret = ath11k_core_reconfigure_on_crash(ab);
\tif (ret) {
\t\tath11k_err(ab, "failed to reconfigure driver on crash recovery\\n");
\t\treturn;
\t}

\tif (ab->is_reset)
\t\tcomplete_all(&ab->reconfigure_complete);''',
                '''\tret = ath11k_core_reconfigure_on_crash(ab);
\tif (ret) {
\t\tath11k_err(ab, "failed to reconfigure driver on crash recovery\\n");
\t\tif (ab->is_reset) {
\t\t\tatomic_dec_if_positive(&ab->reset_count);
\t\t\tcomplete(&ab->reset_complete);
\t\t\tab->is_reset = false;
\t\t\tclear_bit(ATH11K_FLAG_CRASH_FLUSH, &ab->dev_flags);
\t\t\tclear_bit(ATH11K_FLAG_RECOVERY, &ab->dev_flags);
\t\t}
\t\treturn;
\t}

\tif (ab->is_reset) {
\t\tbool any_restarting = false;
\t\tint i;

\t\tfor (i = 0; i < ab->num_radios; i++) {
\t\t\tstruct ath11k *ar = ab->pdevs[i].ar;

\t\t\tif (ar && ar->state != ATH11K_STATE_OFF &&
\t\t\t    ar->state != ATH11K_STATE_FTM) {
\t\t\t\tany_restarting = true;
\t\t\t\tbreak;
\t\t\t}
\t\t}
\t\tif (!any_restarting) {
\t\t\tatomic_dec_if_positive(&ab->reset_count);
\t\t\tcomplete(&ab->reset_complete);
\t\t\tab->is_reset = false;
\t\t\tatomic_set(&ab->fail_cont_count, 0);
\t\t\tclear_bit(ATH11K_FLAG_CRASH_FLUSH, &ab->dev_flags);
\t\t\tclear_bit(ATH11K_FLAG_RECOVERY, &ab->dev_flags);
\t\t\tath11k_warn(ab, "cleared reset state after recovery with radios off\\n");
\t\t}
\t\tcomplete_all(&ab->reconfigure_complete);
\t}'''
            ),
            (
                '''\tath11k_dbg(ab, ATH11K_DBG_BOOT, "reset starting\\n");

\tab->is_reset = true;''',
                '''\tath11k_dbg(ab, ATH11K_DBG_BOOT, "reset starting\\n");

\tpm_stay_awake(ab->dev);
\tab->actual_pm_policy = ab->pm_policy;
\tab->is_reset = true;'''
            ),
            (
                '''\tath11k_hif_power_down(ab, false);
\tath11k_hif_power_up(ab);

\tath11k_dbg(ab, ATH11K_DBG_BOOT, "reset started\\n");''',
                '''\tath11k_hif_power_down(ab, false);
\tath11k_hif_power_up(ab);

\tpm_wakeup_dev_event(ab->dev, 15000, false);
\tpm_relax(ab->dev);

\tath11k_dbg(ab, ATH11K_DBG_BOOT, "reset started\\n");'''
            ),
            (
                '''EXPORT_SYMBOL(ath11k_core_pre_init);

static int ath11k_core_pm_notify(''',
                '''EXPORT_SYMBOL(ath11k_core_pre_init);

bool ath11k_core_wow_s2idle_only(struct ath11k_base *ab)
{
\treturn ab->pm_policy == ATH11K_PM_DEFAULT &&
\t       ab->hif.bus == ATH11K_BUS_PCI &&
\t       (ab->hw_rev == ATH11K_HW_WCN6855_HW20 ||
\t\tab->hw_rev == ATH11K_HW_WCN6855_HW21) &&
\t       of_machine_is_compatible("xiaomi,marble");
}

static int ath11k_core_pm_notify('''
            ),
            (
                '''\tcase PM_HIBERNATION_PREPARE:
\t\tab->actual_pm_policy = ATH11K_PM_DEFAULT;
\t\tbreak;
\tdefault:''',
                '''\tcase PM_HIBERNATION_PREPARE:
\t\tab->actual_pm_policy = ATH11K_PM_DEFAULT;
\t\tbreak;
\tcase PM_POST_SUSPEND:
\tcase PM_POST_HIBERNATION:
\t\tab->actual_pm_policy = ab->pm_policy;
\t\tbreak;
\tdefault:'''
            ),
        ]))
        parts.append(apply_and_diff(root, 'wow.c', [
            (
                '#include <linux/delay.h>',
                '#include <linux/suspend.h>\n#include <linux/delay.h>'
            ),
            (
                '''int ath11k_wow_op_suspend(struct ieee80211_hw *hw,
\t\t\t  struct cfg80211_wowlan *wowlan)
{
\tstruct ath11k *ar = hw->priv;
\tint ret;

\tret = ath11k_mac_wait_tx_complete(ar);''',
                '''int ath11k_wow_op_suspend(struct ieee80211_hw *hw,
\t\t\t  struct cfg80211_wowlan *wowlan)
{
\tstruct ath11k *ar = hw->priv;
\tstruct ath11k_base *ab = ar->ab;
\tbool s2idle_only = ath11k_core_wow_s2idle_only(ab);
\tint ret;

\tif (ath11k_core_in_reset(ab)) {
\t\tath11k_warn(ab, "deferring wow suspend while reset/recovery is in progress\\n");
\t\treturn -EBUSY;
\t}

\t/* The suspend notifier runs before the target state is available.
\t * Return 1 for mac80211's cold suspend when WoW is out of scope.
\t */
\tif (s2idle_only &&
\t    (pm_suspend_target_state != PM_SUSPEND_TO_IDLE ||
\t     !ab->hw_params.supports_suspend || !hw->wiphy->wowlan ||
\t     !device_may_wakeup(ab->dev) ||
\t     !wowlan || (!wowlan->disconnect && !wowlan->magic_pkt)))
\t\treturn 1;

\tret = ath11k_mac_wait_tx_complete(ar);'''
            ),
            (
                '''\tret = ath11k_hif_suspend(ar->ab);
\tif (ret) {
\t\tath11k_warn(ar->ab, "failed to suspend hif: %d\\n", ret);
\t\tgoto wakeup;
\t}

\tgoto exit;''',
                '''\tret = ath11k_hif_suspend(ar->ab);
\tif (ret) {
\t\tath11k_warn(ar->ab, "failed to suspend hif: %d\\n", ret);
\t\tgoto wakeup;
\t}

\t/* The wiphy suspends before its PCI parent. Switch policies only
\t * after MHI suspend succeeds, keeping the cold fallback on failure.
\t */
\tif (s2idle_only)
\t\tab->actual_pm_policy = ATH11K_PM_WOW;

\tgoto exit;'''
            ),
            (
                '''\t\t\tret = -EIO;
\t\t\tbreak;
\t\t}
\t}

\tmutex_unlock(&ar->conf_mutex);
\treturn ret;''',
                '''\t\t\tret = -EIO;
\t\t\tbreak;
\t\t}
\t}

\tif (ath11k_core_wow_s2idle_only(ar->ab))
\t\tar->ab->actual_pm_policy = ar->ab->pm_policy;

\tmutex_unlock(&ar->conf_mutex);
\treturn ret;'''
            ),
        ]))
        parts.append(apply_and_diff(root, 'pci.c', [
            (
                '#include <linux/of.h>',
                '#include <linux/of.h>\n#include <linux/suspend.h>'
            ),
            (
                '''static __maybe_unused int ath11k_pci_pm_suspend(struct device *dev)
{
\tstruct ath11k_base *ab = dev_get_drvdata(dev);
\tint ret;

\tif (test_bit(ATH11K_FLAG_QMI_FAIL, &ab->dev_flags)) {
\t\tath11k_dbg(ab, ATH11K_DBG_BOOT, "boot skipping pci suspend as qmi is not initialised\\n");
\t\treturn 0;
\t}

\tret = ath11k_core_suspend(ab);
\tif (ret)
\t\tath11k_warn(ab, "failed to suspend core: %d\\n", ret);

\treturn 0;
}''',
                '''static bool ath11k_pci_wow_keep_d0;
module_param_named(wow_keep_d0, ath11k_pci_wow_keep_d0, bool, 0644);
MODULE_PARM_DESC(wow_keep_d0, "Keep PCIe endpoint and root port in D0 during s2idle WoW");

static __maybe_unused int ath11k_pci_pm_suspend(struct device *dev)
{
\tstruct ath11k_base *ab = dev_get_drvdata(dev);
\tint ret;

\tif (test_bit(ATH11K_FLAG_QMI_FAIL, &ab->dev_flags)) {
\t\tath11k_dbg(ab, ATH11K_DBG_BOOT, "boot skipping pci suspend as qmi is not initialised\\n");
\t\treturn 0;
\t}

\tret = ath11k_core_suspend(ab);
\tif (ret) {
\t\tath11k_warn(ab, "failed to suspend core: %d\\n", ret);
\t\tif (ret == -EBUSY)
\t\t\treturn ret;
\t}

\treturn 0;
}'''
            ),
            (
                '''static __maybe_unused int ath11k_pci_pm_suspend_late(struct device *dev)
{
\tstruct ath11k_base *ab = dev_get_drvdata(dev);
\tint ret;

\tret = ath11k_core_suspend_late(ab);
\tif (ret)
\t\tath11k_warn(ab, "failed to late suspend core: %d\\n", ret);''',
                '''static __maybe_unused int ath11k_pci_pm_suspend_late(struct device *dev)
{
\tstruct ath11k_base *ab = dev_get_drvdata(dev);
\tint ret;

\tret = ath11k_core_suspend_late(ab);
\tif (ret) {
\t\tath11k_warn(ab, "failed to late suspend core: %d\\n", ret);
\t\tif (ret == -EBUSY)
\t\t\treturn ret;
\t}'''
            ),
            (
                '''static const struct dev_pm_ops __maybe_unused ath11k_pci_pm_ops = {
\tSET_SYSTEM_SLEEP_PM_OPS(ath11k_pci_pm_suspend,
\t\t\t\tath11k_pci_pm_resume)
\tSET_LATE_SYSTEM_SLEEP_PM_OPS(ath11k_pci_pm_suspend_late,
\t\t\t\t     ath11k_pci_pm_resume_early)
};''',
                '''static __maybe_unused int ath11k_pci_pm_suspend_noirq(struct device *dev)
{
\tstruct ath11k_base *ab = dev_get_drvdata(dev);
\tstruct pci_dev *pdev = to_pci_dev(dev);

\tif (ath11k_pci_wow_keep_d0 && ab &&
\t    ab->actual_pm_policy == ATH11K_PM_WOW &&
\t    pm_suspend_target_state == PM_SUSPEND_TO_IDLE)
\t\tpci_save_state(pdev);

\treturn 0;
}

static __maybe_unused int ath11k_pci_pm_resume_noirq(struct device *dev)
{
\tstruct ath11k_base *ab = dev_get_drvdata(dev);
\tstruct pci_dev *pdev = to_pci_dev(dev);

\tif (ath11k_pci_wow_keep_d0 && ab &&
\t    ab->actual_pm_policy == ATH11K_PM_WOW &&
\t    pdev->skip_bus_pm && pdev->current_state == PCI_D0)
\t\tpdev->state_saved = false;

\treturn 0;
}

static const struct dev_pm_ops __maybe_unused ath11k_pci_pm_ops = {
\tSET_SYSTEM_SLEEP_PM_OPS(ath11k_pci_pm_suspend,
\t\t\t\tath11k_pci_pm_resume)
\tSET_LATE_SYSTEM_SLEEP_PM_OPS(ath11k_pci_pm_suspend_late,
\t\t\t\t     ath11k_pci_pm_resume_early)
\tSET_NOIRQ_SYSTEM_SLEEP_PM_OPS(ath11k_pci_pm_suspend_noirq,
\t\t\t\t      ath11k_pci_pm_resume_noirq)
};'''
            ),
        ]))
        # Rewrite ath11k paths in unified diff to kernel-root-relative
        full = ''.join(parts)
        for f in ('core.h', 'core.c', 'wow.c', 'pci.c'):
            full = full.replace(f'a/{f}', f'a/drivers/net/wireless/ath/ath11k/{f}')
            full = full.replace(f'b/{f}', f'b/drivers/net/wireless/ath/ath11k/{f}')
        patch_out.write_text(full)
    else:
        raise SystemExit(f'unknown mode {mode}')


if __name__ == '__main__':
    main()
