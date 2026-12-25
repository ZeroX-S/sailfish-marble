#!/usr/bin/env python3
"""Wave A7 incremental patch on top of Wave A4 drivers/net/ipa:
1. Fix upstream ipa_filter_reset_table() SRAM corruption on modem SSR:
   Pass dense filtered-endpoint slot index (0, 1, 2, ...) instead of raw
   endpoint_id (12, 15) to ipa_table_reset_add(). On IPA v5.1 (0x78 table +
   0x08 canary = 0x80 stride), endpoint_id=15 wrote at offset+0x80, clobbering
   the endpoint bitmap of V4_FILTER, V6_FILTER_HASHED, and V6_FILTER, breaking
   post-SSR IPv6 RA (DataFailCause 2250 IPV6_PREFIX_UNAVAILABLE) and VoLTE/VoNR IMS.
2. Hold a bounded 3000 ms wakeup event on IPA_IRQ_TX_SUSPEND so incoming
   cellular/IMS packets waking a suspended IPA endpoint are not re-frozen
   by autosleep before userspace reads them.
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
        fromfile=f"a/drivers/net/ipa/{rel}",
        tofile=f"b/drivers/net/ipa/{rel}",
    ))


def main():
    ipa_dir = Path(sys.argv[1])
    patch_out = Path(sys.argv[2])
    parts = []

    # 1. ipa_table.c: fix ipa_filter_reset_table() dense filter-slot indexing
    parts.append(apply_and_diff(ipa_dir, "ipa_table.c", [
        (
            """static int
ipa_filter_reset_table(struct ipa *ipa, bool hashed, bool ipv6, bool modem)
{
\tu64 ep_mask = ipa->filtered;
\tstruct gsi_trans *trans;
\tenum gsi_ee_id ee_id;

\ttrans = ipa_cmd_trans_alloc(ipa, hweight64(ep_mask));
\tif (!trans) {
\t\tdev_err(ipa->dev, "no transaction for %s filter reset\\n",
\t\t\tmodem ? "modem" : "AP");
\t\treturn -EBUSY;
\t}

\tee_id = modem ? GSI_EE_MODEM : GSI_EE_AP;
\twhile (ep_mask) {
\t\tu32 endpoint_id = __ffs(ep_mask);
\t\tstruct ipa_endpoint *endpoint;

\t\tep_mask ^= BIT(endpoint_id);

\t\tendpoint = &ipa->endpoint[endpoint_id];
\t\tif (endpoint->ee_id != ee_id)
\t\t\tcontinue;

\t\tipa_table_reset_add(trans, true, hashed, ipv6, endpoint_id, 1);
\t}""",
            """static int
ipa_filter_reset_table(struct ipa *ipa, bool hashed, bool ipv6, bool modem)
{
\tu64 ep_mask = ipa->filtered;
\tstruct gsi_trans *trans;
\tenum gsi_ee_id ee_id;
\tu16 index = 0;

\ttrans = ipa_cmd_trans_alloc(ipa, hweight64(ep_mask));
\tif (!trans) {
\t\tdev_err(ipa->dev, "no transaction for %s filter reset\\n",
\t\t\tmodem ? "modem" : "AP");
\t\treturn -EBUSY;
\t}

\tee_id = modem ? GSI_EE_MODEM : GSI_EE_AP;
\twhile (ep_mask) {
\t\tu32 endpoint_id = __ffs(ep_mask);
\t\tstruct ipa_endpoint *endpoint;

\t\tep_mask ^= BIT_ULL(endpoint_id);

\t\tendpoint = &ipa->endpoint[endpoint_id];
\t\tif (endpoint->ee_id == ee_id)
\t\t\tipa_table_reset_add(trans, true, hashed, ipv6, index, 1);

\t\tindex++;
\t}""",
        ),
    ]))

    # 2. ipa_interrupt.c: bounded 3000 ms wakeup event on IPA_IRQ_TX_SUSPEND
    parts.append(apply_and_diff(ipa_dir, "ipa_interrupt.c", [
        (
            """#include <linux/pm_runtime.h>
#include <linux/pm_wakeirq.h>""",
            """#include <linux/pm_runtime.h>
#include <linux/pm_wakeirq.h>
#include <linux/pm_wakeup.h>""",
        ),
        (
            """\tcase IPA_IRQ_TX_SUSPEND:
\t\t/* Clearing the SUSPEND_TX interrupt also clears the
\t\t * register that tells us which suspended endpoint(s)
\t\t * caused the interrupt, so defer clearing until after
\t\t * the handler has been called.
\t\t */
\t\tipa_interrupt_suspend_clear_all(interrupt);
\t\tfallthrough;""",
            """\tcase IPA_IRQ_TX_SUSPEND:
\t\t/* Clearing the SUSPEND_TX interrupt also clears the
\t\t * register that tells us which suspended endpoint(s)
\t\t * caused the interrupt, so defer clearing until after
\t\t * the handler has been called.
\t\t */
\t\tipa_interrupt_suspend_clear_all(interrupt);
\t\tpm_wakeup_event(ipa->dev, 3000);
\t\tfallthrough;""",
        ),
    ]))

    patch_out.parent.mkdir(parents=True, exist_ok=True)
    patch_out.write_text("".join(parts))
    print(f"IPA_WAVE7_PATCH=OK diff_bytes={patch_out.stat().st_size}")


if __name__ == "__main__":
    main()
