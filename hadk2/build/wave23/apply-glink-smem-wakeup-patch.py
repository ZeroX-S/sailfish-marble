#!/usr/bin/env python3
"""Wave A7 patch for drivers/rpmsg/qcom_glink_smem.c:
Enable a bounded 4000 ms wakeup hold on the modem GLINK SMEM edge
(DT label == "modem", 4080000.remoteproc:glink-edge) so modem QRTR/QMI
wakeups during s2idle do not get re-frozen 10 us after PM: suspend exit
(preventing nr5g_rrc_misc.c:639 DS wait timer expired modem asserts).
Non-modem edges (lpass/cdsp/slpi) are left untouched to preserve sleep residency.
"""
import difflib
from pathlib import Path
import sys


def main():
    glink_file = Path(sys.argv[1])
    patch_out = Path(sys.argv[2])
    old = glink_file.read_text()
    new = old

    edits = [
        (
            "#include <linux/list.h>\n",
            "#include <linux/list.h>\n"
            "#ifndef __GENKSYMS__\n"
            "#include <linux/pm_wakeup.h>\n"
            "#include <linux/string.h>\n"
            "#include <linux/suspend.h>\n"
            "#endif\n",
        ),
        (
            "struct qcom_glink_smem {\n",
            "#define GLINK_SMEM_MODEM_WAKEUP_MS 4000\n\nstruct qcom_glink_smem {\n",
        ),
        (
            """static irqreturn_t qcom_glink_smem_intr(int irq, void *data)
{
\tstruct qcom_glink_smem *smem = data;

\tqcom_glink_native_rx(smem->glink);

\treturn IRQ_HANDLED;
}""",
            """static irqreturn_t qcom_glink_smem_intr(int irq, void *data)
{
\tstruct qcom_glink_smem *smem = data;

\tif (device_may_wakeup(&smem->dev))
\t\tpm_wakeup_dev_event(&smem->dev, GLINK_SMEM_MODEM_WAKEUP_MS,
\t\t\t\t    pm_suspend_target_state != PM_SUSPEND_ON);

\tqcom_glink_native_rx(smem->glink);

\treturn IRQ_HANDLED;
}""",
        ),
        (
            """\tsmem->glink = glink;

\tenable_irq(smem->irq);

\treturn smem;""",
            """\tsmem->glink = glink;

\t{
\t\tconst char *label = NULL;

\t\tif (!of_property_read_string(dev->of_node, "label", &label) &&
\t\t    !strcmp(label, "modem")) {
\t\t\tif (!device_init_wakeup(dev, true))
\t\t\t\tdev_info(dev, "marble: enabled modem GLINK wakeup hold (%u ms)\\n",
\t\t\t\t\t GLINK_SMEM_MODEM_WAKEUP_MS);
\t\t}
\t}

\tenable_irq(smem->irq);

\treturn smem;""",
        ),
        (
            """void qcom_glink_smem_unregister(struct qcom_glink_smem *smem)
{
\tstruct qcom_glink *glink = smem->glink;

\tdisable_irq(smem->irq);""",
            """void qcom_glink_smem_unregister(struct qcom_glink_smem *smem)
{
\tstruct qcom_glink *glink = smem->glink;

\tdisable_irq(smem->irq);
\tif (device_can_wakeup(&smem->dev))
\t\tdevice_init_wakeup(&smem->dev, false);""",
        ),
    ]

    for target, repl in edits:
        cnt = new.count(target)
        assert cnt == 1, f"qcom_glink_smem.c: expected 1 occurrence, found {cnt}:\n{target[:160]}"
        new = new.replace(target, repl, 1)

    glink_file.write_text(new)
    diff = "".join(difflib.unified_diff(
        old.splitlines(keepends=True),
        new.splitlines(keepends=True),
        fromfile="a/drivers/rpmsg/qcom_glink_smem.c",
        tofile="b/drivers/rpmsg/qcom_glink_smem.c",
    ))
    patch_out.parent.mkdir(parents=True, exist_ok=True)
    patch_out.write_text(diff)
    print(f"GLINK_SMEM_WAVE7_PATCH=OK diff_bytes={patch_out.stat().st_size}")


if __name__ == "__main__":
    main()
