/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef MARBLE_TDM_SINK_H
#define MARBLE_TDM_SINK_H

#include "marble-tdm.h"

/* Qualcomm hw_intf_cmn_api.h: the sink derives clock ID and Hz from its
 * selected interface. V9 ACDB supplies {0, 0, 4, 0}, not the PRM ID/Hz.
 */
#define MARBLE_PARAM_ID_HW_INTF_CLK_CFG	0x0800113c

struct marble_tdm_clock_param {
	struct apm_module_param_data param;
	struct audio_hw_clk_cfg clock;
} __packed;

/* One physical tertiary bit clock. Use its last successful prepare, so a
 * change of the root-only switch during an open cannot split the two votes.
 */
static bool marble_inverted;

void marble_ter_tdm_clock_applied(bool inverted)
{
	WRITE_ONCE(marble_inverted, inverted);
}
EXPORT_SYMBOL_GPL(marble_ter_tdm_clock_applied);

static int marble_tdm_sink_clock(struct q6apm_graph *graph,
				 const struct audioreach_module_config *cfg)
{
	struct marble_tdm_clock_param *payload;
	struct audioreach_sub_graph *sg;
	struct audioreach_container *container;
	struct audioreach_module *module;
	struct q6apm *apm = graph->apm;
	struct gpr_pkt *pkt;
	u32 iid = 0;
	int rc;

	static_assert(sizeof(struct marble_tdm_clock_param) == 32);
	if (!READ_ONCE(marble_inverted))
		return 0;

	/* Caller has already excluded the voice bridge, capture and other BEs. */
	if (cfg->sample_rate != 96000 || cfg->bit_width != 32 ||
	    cfg->tdm_slot_width != 32 || cfg->tdm_nslots != 4)
		return -EINVAL;

	list_for_each_entry(sg, &graph->info->sg_list, node) {
		list_for_each_entry(container, &sg->container_list, node) {
			list_for_each_entry(module, &container->modules_list, node) {
				if (module->module_id != MODULE_ID_TDM_SINK)
					continue;
				if (iid || module->hw_interface_idx != 2)
					return -EINVAL;
				iid = module->instance_id;
			}
		}
	}
	if (!iid)
		return -ENODEV;

	pkt = audioreach_alloc_apm_cmd_pkt(sizeof(*payload), APM_CMD_SET_CFG, 0);
	if (IS_ERR(pkt))
		return PTR_ERR(pkt);

	payload = (void *)pkt + GPR_HDR_SIZE + APM_CMD_HDR_SIZE;
	*payload = (struct marble_tdm_clock_param) {
		.param = {
			.module_instance_id = iid,
			.param_id = MARBLE_PARAM_ID_HW_INTF_CLK_CFG,
			.param_size = sizeof(payload->clock),
		},
		.clock = {
			.clock_attri = MARBLE_V9_TDM_ATTR_INVERT_NO_COUPLING,
		},
	};

	/* Same serialized APM service path as q6apm_send_cmd_sync(). */
	rc = audioreach_send_cmd_sync(&apm->gdev->dev, apm->gdev,
				       &apm->result, &apm->lock, NULL,
				       &apm->wait, pkt, 0);
	kfree(pkt);
	dev_info_ratelimited(graph->dev,
			     "marble_tdm_sink|iid=%#x|pid=%#x|attr=4|rc=%d\n",
			     iid, MARBLE_PARAM_ID_HW_INTF_CLK_CFG, rc);
	return rc;
}

#endif
