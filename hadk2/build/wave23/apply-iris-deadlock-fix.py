#!/usr/bin/env python3
"""Patch drivers/media/platform/qcom/iris to fix error-state clobber & core->lock/disable_irq AB-BA deadlock."""
import difflib
from pathlib import Path
import sys


def apply_and_diff(root: Path, rel: str, edits: list[tuple[str, str]]) -> str:
    p = root / rel
    old = p.read_text()
    new = old
    for target, repl in edits:
        cnt = new.count(target)
        assert cnt == 1, f'{rel}: expected 1 occurrence, found {cnt}:\n{target[:160]}'
        new = new.replace(target, repl, 1)
    p.write_text(new)
    return ''.join(difflib.unified_diff(
        old.splitlines(keepends=True),
        new.splitlines(keepends=True),
        fromfile=f'a/drivers/media/platform/qcom/iris/{rel}',
        tofile=f'b/drivers/media/platform/qcom/iris/{rel}',
    ))


def main():
    iris_dir = Path(sys.argv[1])
    patch_out = Path(sys.argv[2])
    parts = []

    # 1. iris_core.h: track whether VPU power/clocks are active for safe ISR handoff
    parts.append(apply_and_diff(iris_dir, 'iris_core.h', [
        (
            '\tstruct qcom_scm_pas_context\t\t*pas_ctx;\n};',
            '\tstruct qcom_scm_pas_context\t\t*pas_ctx;\n\tbool\t\t\t\t\tvpu_powered;\n};',
        ),
    ]))

    # 2. iris_core.c:
    #    - Never overwrite IRIS_CORE_ERROR -> IRIS_CORE_DEINIT on concurrent iris_open()
    #    - Reinit core_init_done completion before iris_hfi_core_init()
    #    - Call synchronize_irq() OUTSIDE core->lock after iris_vpu_power_off()
    parts.append(apply_and_diff(iris_dir, 'iris_core.c', [
        (
            '#include <linux/pm_runtime.h>',
            '#include <linux/interrupt.h>\n#include <linux/pm_runtime.h>',
        ),
        (
            '''void iris_core_deinit(struct iris_core *core)
{
\tint ret;

\tret = pm_runtime_resume_and_get(core->dev);

\tmutex_lock(&core->lock);
\tif (core->state != IRIS_CORE_DEINIT) {
\t\tiris_fw_unload(core);

\t\tif (!ret)
\t\t\tiris_vpu_power_off(core);

\t\tiris_hfi_queues_deinit(core);
\t\tcore->state = IRIS_CORE_DEINIT;
\t}
\tmutex_unlock(&core->lock);

\tif (!ret)
\t\tpm_runtime_put_sync(core->dev);
}''',
            '''void iris_core_deinit(struct iris_core *core)
{
\tbool need_sync_irq = false;
\tint ret;

\tret = pm_runtime_resume_and_get(core->dev);

\tmutex_lock(&core->lock);
\tif (core->state != IRIS_CORE_DEINIT) {
\t\tiris_fw_unload(core);

\t\tif (!ret) {
\t\t\tiris_vpu_power_off(core);
\t\t\tneed_sync_irq = true;
\t\t}

\t\tiris_hfi_queues_deinit(core);
\t\tcore->state = IRIS_CORE_DEINIT;
\t}
\tmutex_unlock(&core->lock);

\tif (need_sync_irq)
\t\tsynchronize_irq(core->irq);

\tif (!ret)
\t\tpm_runtime_put_sync(core->dev);
}''',
        ),
        (
            '''int iris_core_init(struct iris_core *core)
{
\tint ret;

\tmutex_lock(&core->lock);
\tif (core->state == IRIS_CORE_INIT) {
\t\tret = 0;
\t\tgoto exit;
\t} else if (core->state == IRIS_CORE_ERROR) {
\t\tret = -EINVAL;
\t\tgoto error;
\t}''',
            '''int iris_core_init(struct iris_core *core)
{
\tbool need_sync_irq = false;
\tint ret;

\tmutex_lock(&core->lock);
\tif (core->state == IRIS_CORE_INIT) {
\t\tret = 0;
\t\tgoto exit;
\t} else if (core->state == IRIS_CORE_ERROR) {
\t\tret = -EINVAL;
\t\tgoto exit;
\t}''',
        ),
        (
            '''\tcore->iris_firmware_data->init_hfi_ops(core);

\tret = iris_hfi_core_init(core);''',
            '''\tcore->iris_firmware_data->init_hfi_ops(core);

\treinit_completion(&core->core_init_done);
\tret = iris_hfi_core_init(core);''',
        ),
        (
            '''error_power_off:
\tiris_vpu_power_off(core);
error_queue_deinit:
\tiris_hfi_queues_deinit(core);
error:
\tcore->state = IRIS_CORE_DEINIT;
exit:
\tmutex_unlock(&core->lock);

\treturn ret;''',
            '''error_power_off:
\tiris_vpu_power_off(core);
\tneed_sync_irq = true;
error_queue_deinit:
\tiris_hfi_queues_deinit(core);
error:
\tcore->state = IRIS_CORE_DEINIT;
exit:
\tmutex_unlock(&core->lock);

\tif (need_sync_irq)
\t\tsynchronize_irq(core->irq);

\treturn ret;''',
        ),
    ]))

    # 3. iris_vpu_common.c:
    #    - Never call blocking disable_irq() while holding core->lock (AB-BA deadlock vs iris_hfi_isr_handler)
    #    - Set vpu_powered=false + disable_irq_nosync() BEFORE turning off clocks/power domains
    #    - Set vpu_powered=true in iris_vpu_power_on()
    parts.append(apply_and_diff(iris_dir, 'iris_vpu_common.c', [
        (
            '''void iris_vpu_power_off(struct iris_core *core)
{
\tiris_opp_set_rate(core->dev, 0);
\tcore->iris_platform_data->vpu_ops->power_off_hw(core);
\tcore->iris_platform_data->vpu_ops->power_off_controller(core);
\tiris_unset_icc_bw(core);

\tif (!iris_vpu_watchdog(core, core->intr_status))
\t\tdisable_irq(core->irq);
}''',
            '''void iris_vpu_power_off(struct iris_core *core)
{
\tif (!core->vpu_powered)
\t\treturn;

\tcore->vpu_powered = false;
\tif (!iris_vpu_watchdog(core, core->intr_status))
\t\tdisable_irq_nosync(core->irq);

\tiris_opp_set_rate(core->dev, 0);
\tcore->iris_platform_data->vpu_ops->power_off_hw(core);
\tcore->iris_platform_data->vpu_ops->power_off_controller(core);
\tiris_unset_icc_bw(core);
}''',
        ),
        (
            '''\tiris_vpu_interrupt_init(core);
\tcore->intr_status = 0;
\tenable_irq(core->irq);

\treturn 0;''',
            '''\tiris_vpu_interrupt_init(core);
\tcore->intr_status = 0;
\tcore->vpu_powered = true;
\tenable_irq(core->irq);

\treturn 0;''',
        ),
    ]))

    # 4. iris_hfi_common.c:
    #    - If VPU was already powered off while ISR thread waited on core->lock,
    #      do NOT touch unclocked registers; balance iris_hfi_isr's disable_irq_nosync()
    #      with enable_irq(irq) (depth drops 2->1, staying disabled) and exit cleanly.
    parts.append(apply_and_diff(iris_dir, 'iris_hfi_common.c', [
        (
            '''\tmutex_lock(&core->lock);
\tpm_runtime_mark_last_busy(core->dev);
\tiris_vpu_clear_interrupt(core);
\tmutex_unlock(&core->lock);''',
            '''\tmutex_lock(&core->lock);
\tif (!core->vpu_powered) {
\t\tmutex_unlock(&core->lock);
\t\tenable_irq(irq);
\t\treturn IRQ_HANDLED;
\t}
\tpm_runtime_mark_last_busy(core->dev);
\tiris_vpu_clear_interrupt(core);
\tmutex_unlock(&core->lock);''',
        ),
    ]))

    # 5. iris_probe.c: synchronize_irq() outside core->lock after iris_hfi_pm_suspend()
    parts.append(apply_and_diff(iris_dir, 'iris_probe.c', [
        (
            '#include <linux/clk.h>',
            '#include <linux/clk.h>\n#include <linux/interrupt.h>',
        ),
        (
            '''\tmutex_lock(&core->lock);
\tif (core->state != IRIS_CORE_INIT)
\t\tgoto exit;

\tret = iris_hfi_pm_suspend(core);

exit:
\tmutex_unlock(&core->lock);

\treturn ret;''',
            '''\tbool need_sync_irq = false;

\tmutex_lock(&core->lock);
\tif (core->state != IRIS_CORE_INIT)
\t\tgoto exit;

\tret = iris_hfi_pm_suspend(core);
\tif (!ret)
\t\tneed_sync_irq = true;

exit:
\tmutex_unlock(&core->lock);

\tif (need_sync_irq)
\t\tsynchronize_irq(core->irq);

\treturn ret;''',
        ),
    ]))

    patch_out.write_text(''.join(parts))
    print(f'WROTE_IRIS_DEADLOCK_PATCH={patch_out} bytes={patch_out.stat().st_size}')


if __name__ == '__main__':
    main()
