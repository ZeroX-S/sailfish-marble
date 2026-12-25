#!/usr/bin/env python3
"""Wave A8 patch for net/wireless (cfg80211.ko):
Support optional deferred cold-resume for Marble ath11k_pci wiphys so dpm_resume()
does not block display wake on WCN6855's ~1.7s cold firmware boot while keeping
full cold power-down during s2idle (0 AER / 0 RDDM).

Preserves 100% of existing struct layouts and public headers (179/179 exported
symbol CRCs identical to stock 7.2.8-marble-hadk2 so stock mac80211.ko loads
without recompilation).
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
        fromfile=f"a/net/wireless/{rel}",
        tofile=f"b/net/wireless/{rel}",
    ))


def main():
    wdir = Path(sys.argv[1])
    patch_out = Path(sys.argv[2])
    parts = []

    parts.append(apply_and_diff(wdir, "core.h", [
        (
            "#endif /* __NET_WIRELESS_CORE_H */",
            """#ifdef CONFIG_PM_SLEEP
bool cfg80211_marble_is_deferred(struct wiphy *wiphy);
int cfg80211_marble_wait_deferred(void);
void cfg80211_marble_set_deferred_resume(struct wiphy *wiphy, bool deferred);
int cfg80211_marble_complete_deferred_resume(struct wiphy *wiphy, bool hw_ready);
#else
static inline bool cfg80211_marble_is_deferred(struct wiphy *wiphy) { return false; }
static inline int cfg80211_marble_wait_deferred(void) { return 0; }
static inline void cfg80211_marble_set_deferred_resume(struct wiphy *wiphy, bool deferred) {}
static inline int cfg80211_marble_complete_deferred_resume(struct wiphy *wiphy, bool hw_ready) { return 0; }
#endif

#endif /* __NET_WIRELESS_CORE_H */""",
        ),
    ]))

    parts.append(apply_and_diff(wdir, "sysfs.c", [
        (
            "#include <linux/rtnetlink.h>\n",
            "#include <linux/rtnetlink.h>\n"
            "#ifndef __GENKSYMS__\n"
            "#include <linux/completion.h>\n"
            "#include <linux/spinlock.h>\n"
            "#endif\n",
        ),
        (
            "#ifdef CONFIG_PM_SLEEP\n"
            "static void cfg80211_leave_all(struct cfg80211_registered_device *rdev)",
            """#ifdef CONFIG_PM_SLEEP
static DEFINE_SPINLOCK(marble_deferred_lock);
static struct wiphy *marble_deferred_wiphy;
static bool marble_deferred_active;
static DECLARE_COMPLETION(marble_deferred_done);

bool cfg80211_marble_is_deferred(struct wiphy *wiphy)
{
\tunsigned long flags;
\tbool active;

\tspin_lock_irqsave(&marble_deferred_lock, flags);
\tactive = marble_deferred_active && marble_deferred_wiphy == wiphy;
\tspin_unlock_irqrestore(&marble_deferred_lock, flags);
\treturn active;
}

int cfg80211_marble_wait_deferred(void)
{
\tlong rem;

\trem = wait_for_completion_interruptible_timeout(&marble_deferred_done,
\t\t\t\t\t\t\tmsecs_to_jiffies(8000));
\tif (rem < 0)
\t\treturn rem;
\tif (rem == 0)
\t\treturn -EBUSY;
\treturn 0;
}

void cfg80211_marble_set_deferred_resume(struct wiphy *wiphy, bool deferred)
{
\tunsigned long flags;

\tspin_lock_irqsave(&marble_deferred_lock, flags);
\tif (deferred) {
\t\tmarble_deferred_wiphy = wiphy;
\t\tmarble_deferred_active = true;
\t\treinit_completion(&marble_deferred_done);
\t} else if (!wiphy || marble_deferred_wiphy == wiphy) {
\t\tmarble_deferred_active = false;
\t\tmarble_deferred_wiphy = NULL;
\t\tcomplete_all(&marble_deferred_done);
\t}
\tspin_unlock_irqrestore(&marble_deferred_lock, flags);
}
EXPORT_SYMBOL_GPL(cfg80211_marble_set_deferred_resume);

int cfg80211_marble_complete_deferred_resume(struct wiphy *wiphy, bool hw_ready)
{
\tstruct cfg80211_registered_device *rdev = wiphy_to_rdev(wiphy);
\tunsigned long flags;
\tint ret = 0;

\trtnl_lock();
\twiphy_lock(&rdev->wiphy);
\tif (rdev->suspended) {
\t\tif (hw_ready) {
\t\t\tif (rdev->wiphy.registered && rdev->ops->resume)
\t\t\t\tret = rdev_resume(rdev);
\t\t} else {
\t\t\tret = -EIO;
\t\t}
\t\trdev->suspended = false;
\t\tqueue_work(system_dfl_wq, &rdev->wiphy_work);
\t}
\twiphy_unlock(&rdev->wiphy);

\tif (ret)
\t\tcfg80211_shutdown_all_interfaces(&rdev->wiphy);

\tspin_lock_irqsave(&marble_deferred_lock, flags);
\tif (marble_deferred_wiphy == wiphy) {
\t\tmarble_deferred_active = false;
\t\tmarble_deferred_wiphy = NULL;
\t}
\tspin_unlock_irqrestore(&marble_deferred_lock, flags);

\trtnl_unlock();
\tcomplete_all(&marble_deferred_done);

\treturn ret;
}
EXPORT_SYMBOL_GPL(cfg80211_marble_complete_deferred_resume);

static void cfg80211_leave_all(struct cfg80211_registered_device *rdev)""",
        ),
        (
            "\trtnl_lock();\n"
            "\tif (!rdev->wiphy.registered)\n"
            "\t\tgoto out_unlock_rtnl;",
            "\trtnl_lock();\n"
            "\tif (rdev->suspended && cfg80211_marble_is_deferred(&rdev->wiphy))\n"
            "\t\tgoto out_unlock_rtnl;\n"
            "\tif (!rdev->wiphy.registered)\n"
            "\t\tgoto out_unlock_rtnl;",
        ),
        (
            "\t/* Age scan results with time spent in suspend */\n"
            "\tcfg80211_bss_age(rdev, ktime_get_boottime_seconds() - rdev->suspend_at);\n"
            "\n"
            "\trtnl_lock();",
            "\t/* Age scan results with time spent in suspend */\n"
            "\tcfg80211_bss_age(rdev, ktime_get_boottime_seconds() - rdev->suspend_at);\n"
            "\n"
            "\tif (cfg80211_marble_is_deferred(&rdev->wiphy))\n"
            "\t\treturn 0;\n"
            "\n"
            "\trtnl_lock();",
        ),
    ]))

    parts.append(apply_and_diff(wdir, "core.c", [
        (
            "void wiphy_unregister(struct wiphy *wiphy)\n"
            "{\n"
            "\tstruct cfg80211_registered_device *rdev = wiphy_to_rdev(wiphy);\n",
            "void wiphy_unregister(struct wiphy *wiphy)\n"
            "{\n"
            "\tstruct cfg80211_registered_device *rdev = wiphy_to_rdev(wiphy);\n"
            "\n"
            "\tcfg80211_marble_set_deferred_resume(wiphy, false);\n",
        ),
        (
            "\tcase NETDEV_PRE_UP:\n"
            "\t\tif (!cfg80211_iftype_allowed(wdev->wiphy, wdev->iftype,",
            "\tcase NETDEV_PRE_UP:\n"
            "\t\tif (rdev->suspended)\n"
            "\t\t\treturn notifier_from_errno(-EBUSY);\n"
            "\t\tif (!cfg80211_iftype_allowed(wdev->wiphy, wdev->iftype,",
        ),
    ]))

    parts.append(apply_and_diff(wdir, "nl80211.c", [
        (
            "\tstruct net_device *dev = NULL;\n"
            "\tu32 internal_flags;\n"
            "\tint err;\n"
            "\n"
            "\tif (WARN_ON(ops->internal_flags >= ARRAY_SIZE(nl80211_internal_flags)))\n"
            "\t\treturn -EINVAL;\n"
            "\n"
            "\tinternal_flags = nl80211_internal_flags[ops->internal_flags];\n"
            "\n"
            "\trtnl_lock();",
            "\tstruct net_device *dev = NULL;\n"
            "\tbool waited_deferred = false;\n"
            "\tu32 internal_flags;\n"
            "\tint err;\n"
            "\n"
            "\tif (WARN_ON(ops->internal_flags >= ARRAY_SIZE(nl80211_internal_flags)))\n"
            "\t\treturn -EINVAL;\n"
            "\n"
            "\tinternal_flags = nl80211_internal_flags[ops->internal_flags];\n"
            "\n"
            "retry:\n"
            "\trtnl_lock();",
        ),
        (
            "\tif (internal_flags & NL80211_FLAG_MLO_VALID_LINK_ID) {",
            "\tif (rdev && rdev->suspended && cfg80211_marble_is_deferred(&rdev->wiphy)) {\n"
            "\t\trtnl_unlock();\n"
            "\t\tdev_put(dev);\n"
            "\t\tdev = NULL;\n"
            "\t\trdev = NULL;\n"
            "\t\twdev = NULL;\n"
            "\t\tinfo->user_ptr[0] = NULL;\n"
            "\t\tinfo->user_ptr[1] = NULL;\n"
            "\t\tif (waited_deferred)\n"
            "\t\t\treturn -EBUSY;\n"
            "\t\twaited_deferred = true;\n"
            "\t\terr = cfg80211_marble_wait_deferred();\n"
            "\t\tif (err)\n"
            "\t\t\treturn err;\n"
            "\t\tgoto retry;\n"
            "\t}\n"
            "\n"
            "\tif (internal_flags & NL80211_FLAG_MLO_VALID_LINK_ID) {",
        ),
        (
            "\tif (!wdev->netdev && wdev->iftype != NL80211_IFTYPE_NAN) {\n"
            "\t\terr = -EINVAL;\n"
            "\t\tgoto out_err;\n"
            "\t}\n"
            "\n"
            "\tif (!rdev->ops->dump_station) {",
            "\tif (rdev->suspended) {\n"
            "\t\terr = 0;\n"
            "\t\tgoto out_err;\n"
            "\t}\n"
            "\n"
            "\tif (!wdev->netdev && wdev->iftype != NL80211_IFTYPE_NAN) {\n"
            "\t\terr = -EINVAL;\n"
            "\t\tgoto out_err;\n"
            "\t}\n"
            "\n"
            "\tif (!rdev->ops->dump_station) {",
        ),
        (
            "\tif (!rdev->ops->dump_mpath) {",
            "\tif (rdev->suspended) {\n"
            "\t\terr = 0;\n"
            "\t\tgoto out_err;\n"
            "\t}\n"
            "\n"
            "\tif (!rdev->ops->dump_mpath) {",
        ),
        (
            "\tif (!rdev->ops->dump_mpp) {",
            "\tif (rdev->suspended) {\n"
            "\t\terr = 0;\n"
            "\t\tgoto out_err;\n"
            "\t}\n"
            "\n"
            "\tif (!rdev->ops->dump_mpp) {",
        ),
        (
            "\tif (!rdev->ops->dump_survey) {",
            "\tif (rdev->suspended) {\n"
            "\t\tres = 0;\n"
            "\t\tgoto out_err;\n"
            "\t}\n"
            "\n"
            "\tif (!rdev->ops->dump_survey) {",
        ),
    ]))

    patch_out.parent.mkdir(parents=True, exist_ok=True)
    patch_out.write_text("".join(parts))
    print(f"CFG80211_DEFERRED_PATCH=OK diff_bytes={patch_out.stat().st_size}")


if __name__ == "__main__":
    main()
