#!/usr/bin/env python3
"""Patch drivers/net/ipa to prevent infinite GSI wait deadlocks during modem SSR crash recovery."""
import difflib
from pathlib import Path
import sys


def apply_and_diff(root: Path, rel: str, edits: list[tuple[str, str]]) -> str:
    p = root / rel
    old = p.read_text()
    new = old
    for target, repl in edits:
        cnt = new.count(target)
        assert cnt == 1, f'{rel}: expected 1 occurrence, found {cnt}:\n{target[:140]}'
        new = new.replace(target, repl, 1)
    p.write_text(new)
    return ''.join(difflib.unified_diff(
        old.splitlines(keepends=True),
        new.splitlines(keepends=True),
        fromfile=f'a/drivers/net/ipa/{rel}',
        tofile=f'b/drivers/net/ipa/{rel}',
    ))


def main():
    ipa_dir = Path(sys.argv[1])
    patch_out = Path(sys.argv[2])
    parts = []

    # 1. gsi_trans.h: declare gsi_trans_commit_wait_timeout
    parts.append(apply_and_diff(ipa_dir, 'gsi_trans.h', [
        (
            'void gsi_trans_commit_wait(struct gsi_trans *trans);',
            'int gsi_trans_commit_wait_timeout(struct gsi_trans *trans,\n'
            '\t\t\t\t  unsigned long timeout_ms);\n'
            'void gsi_trans_commit_wait(struct gsi_trans *trans);',
        ),
    ]))

    # 2. gsi_trans.c: bounded wait_for_completion_timeout (never hang forever in D-state)
    parts.append(apply_and_diff(ipa_dir, 'gsi_trans.c', [
        (
            '''/* Commit a GSI transaction and wait for it to complete */
void gsi_trans_commit_wait(struct gsi_trans *trans)
{
\tif (!trans->used_count)
\t\tgoto out_trans_free;

\trefcount_inc(&trans->refcount);

\t__gsi_trans_commit(trans, true);

\twait_for_completion(&trans->completion);

out_trans_free:
\tgsi_trans_free(trans);
}''',
            '''/* Commit a GSI transaction and wait with a bounded timeout */
int gsi_trans_commit_wait_timeout(struct gsi_trans *trans,
\t\t\t\t  unsigned long timeout_ms)
{
\tunsigned long timeout = msecs_to_jiffies(timeout_ms);
\tint ret = 0;

\tif (!trans->used_count)
\t\tgoto out_trans_free;

\trefcount_inc(&trans->refcount);

\t__gsi_trans_commit(trans, true);

\tif (!wait_for_completion_timeout(&trans->completion, timeout)) {
\t\tdev_err(trans->gsi->dev,
\t\t\t"channel %u transaction timed out after %lu ms\\n",
\t\t\ttrans->channel_id, timeout_ms);
\t\tret = -ETIMEDOUT;
\t}

out_trans_free:
\tgsi_trans_free(trans);

\treturn ret;
}

/* Commit a GSI transaction and wait for it to complete (bounded) */
void gsi_trans_commit_wait(struct gsi_trans *trans)
{
\t(void)gsi_trans_commit_wait_timeout(trans, 5000);
}''',
        ),
    ]))

    # 3. gsi.h & gsi.c: bounded quiesce + gsi_channel_recover()
    parts.append(apply_and_diff(ipa_dir, 'gsi.h', [
        (
            'void gsi_channel_reset(struct gsi *gsi, u32 channel_id, bool doorbell);',
            'void gsi_channel_reset(struct gsi *gsi, u32 channel_id, bool doorbell);\n'
            'int gsi_channel_recover(struct gsi *gsi, u32 channel_id);',
        ),
    ]))

    parts.append(apply_and_diff(ipa_dir, 'gsi.c', [
        (
            '''\tif (trans) {
\t\twait_for_completion(&trans->completion);
\t\tgsi_trans_free(trans);
\t}''',
            '''\tif (trans) {
\t\tif (!wait_for_completion_timeout(&trans->completion,
\t\t\t\t\t\t msecs_to_jiffies(2000)))
\t\t\tdev_err(channel->gsi->dev,
\t\t\t\t"channel %u quiesce timed out\\n",
\t\t\t\tgsi_channel_id(channel));
\t\tgsi_trans_free(trans);
\t}''',
        ),
        (
            '''void gsi_channel_reset(struct gsi *gsi, u32 channel_id, bool doorbell)
{
\tstruct gsi_channel *channel = &gsi->channel[channel_id];

\tmutex_lock(&gsi->mutex);

\tgsi_channel_reset_command(channel);
\t/* Due to a hardware quirk we may need to reset RX channels twice. */
\tif (gsi->version < IPA_VERSION_4_0 && !channel->toward_ipa)
\t\tgsi_channel_reset_command(channel);

\t/* Hardware assumes this is 0 following reset */
\tchannel->tre_ring.index = 0;
\tgsi_channel_program(channel, doorbell);
\tgsi_channel_trans_cancel_pending(channel);

\tmutex_unlock(&gsi->mutex);
}''',
            '''void gsi_channel_reset(struct gsi *gsi, u32 channel_id, bool doorbell)
{
\tstruct gsi_channel *channel = &gsi->channel[channel_id];

\tmutex_lock(&gsi->mutex);

\tgsi_channel_reset_command(channel);
\t/* Due to a hardware quirk we may need to reset RX channels twice. */
\tif (gsi->version < IPA_VERSION_4_0 && !channel->toward_ipa)
\t\tgsi_channel_reset_command(channel);

\t/* Hardware assumes this is 0 following reset */
\tchannel->tre_ring.index = 0;
\tgsi_channel_program(channel, doorbell);
\tgsi_channel_trans_cancel_pending(channel);

\tmutex_unlock(&gsi->mutex);
}

/* Recover a stalled GSI channel after a timed-out transaction */
int gsi_channel_recover(struct gsi *gsi, u32 channel_id)
{
\tstruct gsi_channel *channel = &gsi->channel[channel_id];
\tint ret;

\t(void)__gsi_channel_stop(channel, false);
\tgsi_irq_ieob_disable_one(gsi, channel->evt_ring_id);
\tnapi_disable(&channel->napi);

\tgsi_channel_reset(gsi, channel_id, true);

\tret = gsi_channel_start(gsi, channel_id);
\tif (!ret)
\t\tnapi_schedule(&channel->napi);

\treturn ret;
}''',
        ),
    ]))

    # 4. ipa_cmd.c: bound pipeline clear wait
    parts.append(apply_and_diff(ipa_dir, 'ipa_cmd.c', [
        (
            '''void ipa_cmd_pipeline_clear_wait(struct ipa *ipa)
{
\twait_for_completion(&ipa->completion);
}''',
            '''void ipa_cmd_pipeline_clear_wait(struct ipa *ipa)
{
\tif (!wait_for_completion_timeout(&ipa->completion,
\t\t\t\t\t msecs_to_jiffies(2000)))
\t\tdev_err(ipa->dev, "pipeline clear timed out\\n");
}''',
        ),
    ]))

    # 5. ipa_table.h & ipa_table.c: return error on timeout and stop cascading waits
    parts.append(apply_and_diff(ipa_dir, 'ipa_table.h', [
        (
            'void ipa_table_reset(struct ipa *ipa, bool modem);',
            'int ipa_table_reset(struct ipa *ipa, bool modem);',
        ),
    ]))

    parts.append(apply_and_diff(ipa_dir, 'ipa_table.c', [
        (
            '''\tgsi_trans_commit_wait(trans);

\treturn 0;
}

/* Theoretically, each filter table could have more filter slots to''',
            '''\treturn gsi_trans_commit_wait_timeout(trans, 2000);
}

/* Theoretically, each filter table could have more filter slots to''',
        ),
        (
            '''\tgsi_trans_commit_wait(trans);

\treturn 0;
}

void ipa_table_reset(struct ipa *ipa, bool modem)
{
\tstruct device *dev = ipa->dev;
\tconst char *ee_name;
\tint ret;

\tee_name = modem ? "modem" : "AP";

\t/* Report errors, but reset filter and route tables */
\tret = ipa_filter_reset(ipa, modem);
\tif (ret)
\t\tdev_err(dev, "error %d resetting filter table for %s\\n",
\t\t\t\tret, ee_name);

\tret = ipa_route_reset(ipa, modem);
\tif (ret)
\t\tdev_err(dev, "error %d resetting route table for %s\\n",
\t\t\t\tret, ee_name);
}''',
            '''\treturn gsi_trans_commit_wait_timeout(trans, 2000);
}

int ipa_table_reset(struct ipa *ipa, bool modem)
{
\tstruct device *dev = ipa->dev;
\tconst char *ee_name;
\tint ret;

\tee_name = modem ? "modem" : "AP";

\t/* Report errors, but abort immediately if the command channel timed out */
\tret = ipa_filter_reset(ipa, modem);
\tif (ret) {
\t\tdev_err(dev, "error %d resetting filter table for %s\\n",
\t\t\t\tret, ee_name);
\t\tif (ret == -ETIMEDOUT)
\t\t\treturn ret;
\t}

\tret = ipa_route_reset(ipa, modem);
\tif (ret)
\t\tdev_err(dev, "error %d resetting route table for %s\\n",
\t\t\t\tret, ee_name);

\treturn ret;
}''',
        ),
        (
            '''\tgsi_trans_commit_wait(trans);

\treturn 0;
}

static void ipa_table_init_add(''',
            '''\treturn gsi_trans_commit_wait_timeout(trans, 2000);
}

static void ipa_table_init_add(''',
        ),
    ]))

    # 6. ipa_endpoint.c & ipa_mem.c: propagate timeout cleanly
    parts.append(apply_and_diff(ipa_dir, 'ipa_endpoint.c', [
        (
            '''\tgsi_trans_commit_wait(trans);

\tipa_cmd_pipeline_clear_wait(ipa);

\treturn 0;''',
            '''\tif (gsi_trans_commit_wait_timeout(trans, 2000))
\t\treturn -ETIMEDOUT;

\tipa_cmd_pipeline_clear_wait(ipa);

\treturn 0;''',
        ),
    ]))

    parts.append(apply_and_diff(ipa_dir, 'ipa_mem.c', [
        (
            '''\tgsi_trans_commit_wait(trans);

\treturn 0;
}

/**
 * ipa_imem_init()''',
            '''\treturn gsi_trans_commit_wait_timeout(trans, 2000);
}

/**
 * ipa_imem_init()''',
        ),
    ]))

    # 7. ipa.h & ipa_modem.c: track cmd_channel_stalled and recover in QCOM_SSR_AFTER_SHUTDOWN
    parts.append(apply_and_diff(ipa_dir, 'ipa.h', [
        (
            '\tbool setup_complete;',
            '\tbool setup_complete;\n\tbool cmd_channel_stalled;',
        ),
    ]))

    parts.append(apply_and_diff(ipa_dir, 'ipa_modem.c', [
        (
            '''\tipa_endpoint_modem_pause_all(ipa, true);

\tipa_endpoint_modem_hol_block_clear_all(ipa);

\tipa_table_reset(ipa, true);

\tret = ipa_table_hash_flush(ipa);
\tif (ret)
\t\tdev_err(dev, "error %d flushing hash caches\\n", ret);

\tret = ipa_endpoint_modem_exception_reset_all(ipa);
\tif (ret)
\t\tdev_err(dev, "error %d resetting exception endpoint\\n", ret);

\tipa_endpoint_modem_pause_all(ipa, false);

\tret = ipa_modem_stop(ipa);
\tif (ret)
\t\tdev_err(dev, "error %d stopping modem\\n", ret);

\t/* Now prepare for the next modem boot */
\tret = ipa_mem_zero_modem(ipa);
\tif (ret)
\t\tdev_err(dev, "error %d zeroing modem memory regions\\n", ret);''',
            '''\tipa->cmd_channel_stalled = false;

\tipa_endpoint_modem_pause_all(ipa, true);

\tipa_endpoint_modem_hol_block_clear_all(ipa);

\tret = ipa_table_reset(ipa, true);
\tif (ret == -ETIMEDOUT) {
\t\tipa->cmd_channel_stalled = true;
\t\tdev_err(dev, "modem crash table reset timed out; deferring recovery until modem offline\\n");
\t} else {
\t\tret = ipa_table_hash_flush(ipa);
\t\tif (ret) {
\t\t\tdev_err(dev, "error %d flushing hash caches\\n", ret);
\t\t\tif (ret == -ETIMEDOUT)
\t\t\t\tipa->cmd_channel_stalled = true;
\t\t}

\t\tif (!ipa->cmd_channel_stalled) {
\t\t\tret = ipa_endpoint_modem_exception_reset_all(ipa);
\t\t\tif (ret) {
\t\t\t\tdev_err(dev, "error %d resetting exception endpoint\\n", ret);
\t\t\t\tif (ret == -ETIMEDOUT)
\t\t\t\t\tipa->cmd_channel_stalled = true;
\t\t\t}
\t\t}
\t}

\tipa_endpoint_modem_pause_all(ipa, false);

\tret = ipa_modem_stop(ipa);
\tif (ret)
\t\tdev_err(dev, "error %d stopping modem\\n", ret);

\t/* Now prepare for the next modem boot */
\tif (!ipa->cmd_channel_stalled) {
\t\tret = ipa_mem_zero_modem(ipa);
\t\tif (ret) {
\t\t\tdev_err(dev, "error %d zeroing modem memory regions\\n", ret);
\t\t\tif (ret == -ETIMEDOUT)
\t\t\t\tipa->cmd_channel_stalled = true;
\t\t}
\t}''',
        ),
        (
            '''\tcase QCOM_SSR_AFTER_SHUTDOWN:
\t\tdev_info(dev, "received modem offline event\\n");
\t\tbreak;''',
            '''\tcase QCOM_SSR_AFTER_SHUTDOWN:
\t\tdev_info(dev, "received modem offline event\\n");
\t\tif (ipa->setup_complete && ipa->cmd_channel_stalled) {
\t\t\tstruct ipa_endpoint *cmd_ep =
\t\t\t\tipa->name_map[IPA_ENDPOINT_AP_COMMAND_TX];
\t\t\tint ret = pm_runtime_get_sync(dev);

\t\t\tif (ret < 0) {
\t\t\t\tdev_err(dev, "error %d getting power for post-offline recovery\\n", ret);
\t\t\t\tpm_runtime_put_noidle(dev);
\t\t\t\tbreak;
\t\t\t}
\t\t\tdev_warn(dev, "recovering stalled AP command channel %u after modem offline\\n",
\t\t\t\t cmd_ep->channel_id);
\t\t\tret = gsi_channel_recover(&ipa->gsi, cmd_ep->channel_id);
\t\t\tif (ret) {
\t\t\t\tdev_err(dev, "error %d recovering command channel %u\\n",
\t\t\t\t\tret, cmd_ep->channel_id);
\t\t\t} else {
\t\t\t\t(void)ipa_table_reset(ipa, true);
\t\t\t\t(void)ipa_table_hash_flush(ipa);
\t\t\t\t(void)ipa_mem_zero_modem(ipa);
\t\t\t}
\t\t\tipa->cmd_channel_stalled = false;
\t\t\t(void)pm_runtime_put_autosuspend(dev);
\t\t}
\t\tbreak;''',
        ),
    ]))

    patch_out.parent.mkdir(parents=True, exist_ok=True)
    patch_out.write_text(''.join(parts))
    print(f'IPA_SSR_PATCH=OK diff_bytes={patch_out.stat().st_size}')


if __name__ == '__main__':
    main()
