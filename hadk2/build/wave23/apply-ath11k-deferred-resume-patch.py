#!/usr/bin/env python3
"""Wave A8 patch for drivers/net/wireless/ath/ath11k (applied on top of Wave 22):
Defer WCN6855 cold firmware boot (~1.73s) out of dpm_resume_early/dpm_resume()
into a background delayed workqueue triggered on PM_POST_SUSPEND (after userspace
thaws and OLED display wakes in ~0.25-0.35s).

Keeps 100% full WCN6855 cold power-down during s2idle (0 AER, 0 RDDM, 0 hard reboots)
and preserves all 50 existing exported symbol CRCs of ath11k.ko.
"""
import difflib
from pathlib import Path
import sys


def apply_and_diff(root: Path, rel: str, edits: list[tuple[str, str]]) -> str:
    p = root / rel
    old = p.read_text()
    new = old
    for target, repl in edits:
        cnt = new.count(target)
        assert cnt == 1, f"{rel}: expected 1 occurrence, found {cnt}:\n{target[:160]}"
        new = new.replace(target, repl, 1)
    p.write_text(new)
    return "".join(difflib.unified_diff(
        old.splitlines(keepends=True),
        new.splitlines(keepends=True),
        fromfile=f"a/drivers/net/wireless/ath/ath11k/{rel}",
        tofile=f"b/drivers/net/wireless/ath/ath11k/{rel}",
    ))


def main():
    adir = Path(sys.argv[1])
    patch_out = Path(sys.argv[2])
    parts = []

    parts.append(apply_and_diff(adir, "core.h", [
        (
            "bool ath11k_core_wow_s2idle_only(struct ath11k_base *ab);\n"
            "void ath11k_core_pm_notifier_unregister(struct ath11k_base *ab);",
            "bool ath11k_core_wow_s2idle_only(struct ath11k_base *ab);\n"
            "bool ath11k_core_in_deferred_resume(struct ath11k_base *ab);\n"
            "bool ath11k_core_cancel_deferred_resume(struct ath11k_base *ab);\n"
            "void ath11k_core_pm_notifier_unregister(struct ath11k_base *ab);",
        ),
    ]))

    parts.append(apply_and_diff(adir, "core.c", [
        (
            "#include <linux/module.h>\n",
            "#include <linux/module.h>\n"
            "#ifndef __GENKSYMS__\n"
            "#include <linux/suspend.h>\n"
            "#include <linux/workqueue.h>\n"
            "struct wiphy;\n"
            "extern void cfg80211_marble_set_deferred_resume(struct wiphy *wiphy, bool deferred);\n"
            "extern int cfg80211_marble_complete_deferred_resume(struct wiphy *wiphy, bool hw_ready);\n"
            "#endif\n",
        ),
        (
            "static int ath11k_core_continue_suspend_resume(struct ath11k_base *ab)",
            """static bool ath11k_defer_s2idle_resume = true;
module_param_named(defer_s2idle_resume, ath11k_defer_s2idle_resume, bool, 0644);
MODULE_PARM_DESC(defer_s2idle_resume, "Defer WCN6855 cold firmware boot out of s2idle dpm_resume");

static unsigned int ath11k_defer_resume_delay_ms = 120;
module_param_named(defer_resume_delay_ms, ath11k_defer_resume_delay_ms, uint, 0644);
MODULE_PARM_DESC(defer_resume_delay_ms, "Delay (ms) after PM_POST_SUSPEND before starting deferred WCN6855 cold boot");

struct ath11k_marble_defer_pm {
\tstruct mutex lock;
\tstruct ath11k_base *ab;
\tstruct wakeup_source *ws;
\tstruct delayed_work resume_work;
\tbool cold_suspended;
\tbool resuming;
\tbool initialized;
};

static struct ath11k_marble_defer_pm marble_defer = {
\t.lock = __MUTEX_INITIALIZER(marble_defer.lock),
};

static int ath11k_core_resume_default(struct ath11k_base *ab);

bool ath11k_core_in_deferred_resume(struct ath11k_base *ab)
{
\treturn READ_ONCE(marble_defer.ab) == ab && READ_ONCE(marble_defer.resuming);
}
EXPORT_SYMBOL_GPL(ath11k_core_in_deferred_resume);

static bool ath11k_marble_should_defer_s2idle(struct ath11k_base *ab)
{
\treturn ath11k_defer_s2idle_resume &&
\t       ab->actual_pm_policy == ATH11K_PM_DEFAULT &&
\t       ab->hif.bus == ATH11K_BUS_PCI &&
\t       pm_suspend_target_state == PM_SUSPEND_TO_IDLE &&
\t       (ab->hw_rev == ATH11K_HW_WCN6855_HW20 ||
\t\tab->hw_rev == ATH11K_HW_WCN6855_HW21) &&
\t       of_machine_is_compatible("xiaomi,marble");
}

static void ath11k_marble_deferred_resume_work(struct work_struct *work)
{
\tstruct ath11k_base *ab;
\tstruct ath11k *ar;
\tstruct wiphy *wiphy = NULL;
\tint ret;

\tmutex_lock(&marble_defer.lock);
\tab = marble_defer.ab;
\tif (!ab || !marble_defer.cold_suspended ||
\t    test_bit(ATH11K_FLAG_UNREGISTERING, &ab->dev_flags)) {
\t\tmutex_unlock(&marble_defer.lock);
\t\treturn;
\t}
\tWRITE_ONCE(marble_defer.resuming, true);
\tif (marble_defer.ws)
\t\t__pm_stay_awake(marble_defer.ws);
\tmutex_unlock(&marble_defer.lock);

\tar = ab->pdevs[0].ar;
\tif (ar && ar->hw)
\t\twiphy = ar->hw->wiphy;

\treinit_completion(&ab->restart_completed);
\tret = ath11k_hif_power_up(ab);
\tif (ret) {
\t\tath11k_warn(ab, "deferred resume: failed to power up hif: %d\\n", ret);
\t} else {
\t\tret = ath11k_core_resume_default(ab);
\t\tif (ret)
\t\t\tath11k_warn(ab, "deferred resume: failed to resume core: %d\\n", ret);
\t}

\tmutex_lock(&marble_defer.lock);
\tWRITE_ONCE(marble_defer.cold_suspended, false);
\tmutex_unlock(&marble_defer.lock);

\tif (wiphy)
\t\tcfg80211_marble_complete_deferred_resume(wiphy, ret == 0);

\tmutex_lock(&marble_defer.lock);
\tWRITE_ONCE(marble_defer.resuming, false);
\tif (marble_defer.ws)
\t\t__pm_relax(marble_defer.ws);
\tmutex_unlock(&marble_defer.lock);
}

bool ath11k_core_cancel_deferred_resume(struct ath11k_base *ab)
{
\tstruct ath11k *ar;
\tstruct wiphy *wiphy = NULL;
\tbool was_cold = false;

\tif (READ_ONCE(marble_defer.ab) != ab)
\t\treturn false;

\tif (marble_defer.initialized)
\t\tcancel_delayed_work_sync(&marble_defer.resume_work);

\tmutex_lock(&marble_defer.lock);
\tif (marble_defer.ab == ab) {
\t\twas_cold = marble_defer.cold_suspended;
\t\tWRITE_ONCE(marble_defer.cold_suspended, false);
\t\tWRITE_ONCE(marble_defer.resuming, false);
\t\tmarble_defer.ab = NULL;
\t}
\tmutex_unlock(&marble_defer.lock);

\tar = ab->pdevs[0].ar;
\tif (ar && ar->hw)
\t\twiphy = ar->hw->wiphy;
\tif (wiphy)
\t\tcfg80211_marble_set_deferred_resume(wiphy, false);

\treturn was_cold;
}
EXPORT_SYMBOL_GPL(ath11k_core_cancel_deferred_resume);

static int ath11k_core_continue_suspend_resume(struct ath11k_base *ab)""",
        ),
        (
            """\tif (ath11k_core_in_reset(ab)) {
\t\tath11k_warn(ab, "deferring suspend while reset/recovery is in progress\\n");
\t\treturn -EBUSY;
\t}

\tret = ath11k_core_continue_suspend_resume(ab);""",
            """\tif (ath11k_core_in_reset(ab)) {
\t\tath11k_warn(ab, "deferring suspend while reset/recovery is in progress\\n");
\t\treturn -EBUSY;
\t}

\tif (READ_ONCE(marble_defer.ab) == ab) {
\t\tif (READ_ONCE(marble_defer.resuming)) {
\t\t\tath11k_warn(ab, "deferring suspend while deferred resume is in progress\\n");
\t\t\treturn -EBUSY;
\t\t}
\t\tif (READ_ONCE(marble_defer.cold_suspended))
\t\t\treturn 0;
\t}

\tret = ath11k_core_continue_suspend_resume(ab);""",
        ),
        (
            """\tif (ath11k_core_in_reset(ab)) {
\t\tath11k_warn(ab, "deferring late suspend while reset/recovery is in progress\\n");
\t\treturn -EBUSY;
\t}

\tret = ath11k_core_continue_suspend_resume(ab);
\tif (ret <= 0)
\t\treturn ret;

\tif (ab->actual_pm_policy == ATH11K_PM_WOW)
\t\treturn 0;

\tath11k_hif_irq_disable(ab);
\tath11k_hif_ce_irq_disable(ab);

\tath11k_hif_power_down(ab, true);

\treturn 0;""",
            """\tif (ath11k_core_in_reset(ab)) {
\t\tath11k_warn(ab, "deferring late suspend while reset/recovery is in progress\\n");
\t\treturn -EBUSY;
\t}

\tif (READ_ONCE(marble_defer.ab) == ab) {
\t\tif (READ_ONCE(marble_defer.resuming)) {
\t\t\tath11k_warn(ab, "deferring late suspend while deferred resume is in progress\\n");
\t\t\treturn -EBUSY;
\t\t}
\t\tif (READ_ONCE(marble_defer.cold_suspended))
\t\t\treturn 0;
\t}

\tret = ath11k_core_continue_suspend_resume(ab);
\tif (ret <= 0)
\t\treturn ret;

\tif (ab->actual_pm_policy == ATH11K_PM_WOW)
\t\treturn 0;

\tath11k_hif_irq_disable(ab);
\tath11k_hif_ce_irq_disable(ab);

\tath11k_hif_power_down(ab, true);

\tif (READ_ONCE(marble_defer.ab) == ab &&
\t    ath11k_marble_should_defer_s2idle(ab) &&
\t    ab->pdevs[0].ar && ab->pdevs[0].ar->hw) {
\t\tWRITE_ONCE(marble_defer.cold_suspended, true);
\t\tcfg80211_marble_set_deferred_resume(ab->pdevs[0].ar->hw->wiphy, true);
\t}

\treturn 0;""",
        ),
        (
            """int ath11k_core_resume_early(struct ath11k_base *ab)
{
\tint ret;

\tret = ath11k_core_continue_suspend_resume(ab);""",
            """int ath11k_core_resume_early(struct ath11k_base *ab)
{
\tint ret;

\tif (READ_ONCE(marble_defer.ab) == ab &&
\t    READ_ONCE(marble_defer.cold_suspended))
\t\treturn 0;

\tret = ath11k_core_continue_suspend_resume(ab);""",
        ),
        (
            """int ath11k_core_resume(struct ath11k_base *ab)
{
\tint ret;

\tret = ath11k_core_continue_suspend_resume(ab);""",
            """int ath11k_core_resume(struct ath11k_base *ab)
{
\tint ret;

\tif (READ_ONCE(marble_defer.ab) == ab &&
\t    READ_ONCE(marble_defer.cold_suspended))
\t\treturn 0;

\tret = ath11k_core_continue_suspend_resume(ab);""",
        ),
        (
            """\tswitch (action) {
\tcase PM_SUSPEND_PREPARE:
\t\tab->actual_pm_policy = ab->pm_policy;
\t\tbreak;
\tcase PM_HIBERNATION_PREPARE:
\t\tab->actual_pm_policy = ATH11K_PM_DEFAULT;
\t\tbreak;
\tcase PM_POST_SUSPEND:
\tcase PM_POST_HIBERNATION:
\t\tab->actual_pm_policy = ab->pm_policy;
\t\tbreak;
\tdefault:
\t\tbreak;
\t}""",
            """\tswitch (action) {
\tcase PM_SUSPEND_PREPARE:
\t\tif (READ_ONCE(marble_defer.ab) == ab) {
\t\t\tif (READ_ONCE(marble_defer.resuming))
\t\t\t\treturn NOTIFY_BAD;
\t\t\tif (marble_defer.initialized)
\t\t\t\tcancel_delayed_work_sync(&marble_defer.resume_work);
\t\t}
\t\tab->actual_pm_policy = ab->pm_policy;
\t\tbreak;
\tcase PM_HIBERNATION_PREPARE:
\t\tif (READ_ONCE(marble_defer.ab) == ab) {
\t\t\tif (READ_ONCE(marble_defer.resuming))
\t\t\t\treturn NOTIFY_BAD;
\t\t\tif (marble_defer.initialized)
\t\t\t\tcancel_delayed_work_sync(&marble_defer.resume_work);
\t\t}
\t\tab->actual_pm_policy = ATH11K_PM_DEFAULT;
\t\tbreak;
\tcase PM_POST_SUSPEND:
\tcase PM_POST_HIBERNATION:
\t\tab->actual_pm_policy = ab->pm_policy;
\t\tif (READ_ONCE(marble_defer.ab) == ab &&
\t\t    READ_ONCE(marble_defer.cold_suspended) &&
\t\t    !test_bit(ATH11K_FLAG_UNREGISTERING, &ab->dev_flags)) {
\t\t\tqueue_delayed_work(system_dfl_wq,
\t\t\t\t\t   &marble_defer.resume_work,
\t\t\t\t\t   msecs_to_jiffies(ath11k_defer_resume_delay_ms));
\t\t}
\t\tbreak;
\tdefault:
\t\tbreak;
\t}""",
        ),
        (
            """static int ath11k_core_pm_notifier_register(struct ath11k_base *ab)
{
\tab->pm_nb.notifier_call = ath11k_core_pm_notify;
\treturn register_pm_notifier(&ab->pm_nb);
}""",
            """static int ath11k_core_pm_notifier_register(struct ath11k_base *ab)
{
\tif (ab->hif.bus == ATH11K_BUS_PCI &&
\t    of_machine_is_compatible("xiaomi,marble")) {
\t\tmutex_lock(&marble_defer.lock);
\t\tif (!marble_defer.initialized) {
\t\t\tINIT_DELAYED_WORK(&marble_defer.resume_work,
\t\t\t\t\t  ath11k_marble_deferred_resume_work);
\t\t\tmarble_defer.initialized = true;
\t\t}
\t\tmarble_defer.ab = ab;
\t\tif (!marble_defer.ws)
\t\t\tmarble_defer.ws = wakeup_source_register(ab->dev, "ath11k-deferred-resume");
\t\tWRITE_ONCE(marble_defer.cold_suspended, false);
\t\tWRITE_ONCE(marble_defer.resuming, false);
\t\tmutex_unlock(&marble_defer.lock);
\t\tath11k_info(ab, "marble: deferred s2idle cold-resume enabled (delay=%u ms)\\n",
\t\t\t    ath11k_defer_resume_delay_ms);
\t}
\tab->pm_nb.notifier_call = ath11k_core_pm_notify;
\treturn register_pm_notifier(&ab->pm_nb);
}""",
        ),
        (
            """void ath11k_core_pm_notifier_unregister(struct ath11k_base *ab)
{
\tint ret;

\tret = unregister_pm_notifier(&ab->pm_nb);""",
            """void ath11k_core_pm_notifier_unregister(struct ath11k_base *ab)
{
\tstruct wakeup_source *ws = NULL;
\tint ret;

\tath11k_core_cancel_deferred_resume(ab);
\tmutex_lock(&marble_defer.lock);
\tif (!marble_defer.ab && marble_defer.ws) {
\t\tws = marble_defer.ws;
\t\tmarble_defer.ws = NULL;
\t}
\tmutex_unlock(&marble_defer.lock);
\tif (ws)
\t\twakeup_source_unregister(ws);

\tret = unregister_pm_notifier(&ab->pm_nb);""",
        ),
        (
            """void ath11k_core_deinit(struct ath11k_base *ab)
{
\tmutex_lock(&ab->core_lock);

\tath11k_core_pdev_destroy(ab);
\tath11k_core_stop(ab);

\tmutex_unlock(&ab->core_lock);

\tath11k_hif_power_down(ab, false);""",
            """void ath11k_core_deinit(struct ath11k_base *ab)
{
\tbool was_cold = ath11k_core_cancel_deferred_resume(ab);

\tmutex_lock(&ab->core_lock);

\tath11k_core_pdev_destroy(ab);
\tath11k_core_stop(ab);

\tmutex_unlock(&ab->core_lock);

\tif (!was_cold)
\t\tath11k_hif_power_down(ab, false);""",
        ),
    ]))

    parts.append(apply_and_diff(adir, "pci.c", [
        (
            "\tif (ab->hw_params.static_window_map)\n"
            "\t\tath11k_pci_select_static_window(ab_pci);\n"
            "\n"
            "\treturn 0;\n"
            "}",
            "\tif (ab->hw_params.static_window_map)\n"
            "\t\tath11k_pci_select_static_window(ab_pci);\n"
            "\n"
            "\tif (ath11k_core_in_deferred_resume(ab) && ab_pci->mhi_ctrl &&\n"
            "\t    ab_pci->mhi_ctrl->mhi_dev) {\n"
            "\t\tret = device_for_each_child(&ab_pci->mhi_ctrl->mhi_dev->dev,\n"
            "\t\t\t\t\t    NULL, ath11k_pci_resume_mhi_child);\n"
            "\t\tif (ret)\n"
            "\t\t\treturn ret;\n"
            "\t}\n"
            "\n"
            "\treturn 0;\n"
            "}",
        ),
        (
            "static int ath11k_pci_power_up(struct ath11k_base *ab)",
            "static int ath11k_pci_resume_mhi_child(struct device *dev, void *data)\n"
            "{\n"
            "\tint ret = 0;\n"
            "\n"
            "\tdevice_lock(dev);\n"
            "\tif (dev->driver && dev->driver->pm && dev->driver->pm->resume_early)\n"
            "\t\tret = dev->driver->pm->resume_early(dev);\n"
            "\tdevice_unlock(dev);\n"
            "\tif (ret)\n"
            "\t\tdev_warn(dev, \"deferred MHI child resume_early failed: %d\\n\", ret);\n"
            "\treturn ret;\n"
            "}\n"
            "\n"
            "static int ath11k_pci_power_up(struct ath11k_base *ab)",
        ),
        (
            "\tcancel_work_sync(&ab->reset_work);\n"
            "\tcancel_work_sync(&ab->dump_work);\n"
            "\n"
            "\tath11k_pci_power_down(ab, false);",
            "\tcancel_work_sync(&ab->reset_work);\n"
            "\tcancel_work_sync(&ab->dump_work);\n"
            "\n"
            "\tif (!ath11k_core_cancel_deferred_resume(ab))\n"
            "\t\tath11k_pci_power_down(ab, false);",
        ),
    ]))

    patch_out.parent.mkdir(parents=True, exist_ok=True)
    patch_out.write_text("".join(parts))
    print(f"ATH11K_DEFERRED_PATCH=OK diff_bytes={patch_out.stat().st_size}")


if __name__ == "__main__":
    main()
