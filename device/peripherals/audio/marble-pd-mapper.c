// SPDX-License-Identifier: GPL-2.0-only
// UKee protection-domain locator for the paired ADSP2 and SLPI2 firmware.
// Uses the same QMI wire definitions as the 5.10 PDR client. The build gate
// compares every entry with the four shipped Qualcomm service manifests.
#include <linux/module.h>
#include <linux/of.h>
#include <linux/slab.h>
#include <linux/soc/qcom/qmi.h>
#include "pdr_internal.h"

static const struct {
	const char *service;
	const char *domain;
	u32 instance;
} domains[] = {
	{ "tms/servreg", "msm/adsp/root_pd", 74 },
	{ "tms/servreg", "msm/adsp/audio_pd", 74 },
	{ "avs/audio", "msm/adsp/audio_pd", 74 },
	{ "tms/servreg", "msm/slpi/root_pd", 90 },
	{ "tms/servreg", "msm/slpi/sensor_pd", 90 },
};

static struct qmi_handle locator;

static void list_domains(struct qmi_handle *handle, struct sockaddr_qrtr *peer,
			 struct qmi_txn *txn, const void *decoded)
{
	const struct servreg_get_domain_list_req *req = decoded;
	struct servreg_get_domain_list_resp *resp;
	u32 offset = req->domain_offset_valid ? req->domain_offset : 0;
	size_t i;
	ssize_t rc;

	resp = kzalloc(sizeof(*resp), GFP_KERNEL);
	if (!resp)
		return;
	resp->db_rev_count_valid = true;
	resp->db_rev_count = 1;
	resp->total_domains_valid = true;
	for (i = 0; i < ARRAY_SIZE(domains); i++) {
		struct servreg_location_entry *entry;

		if (strcmp(req->service_name, domains[i].service))
			continue;
		if (resp->total_domains++ < offset)
			continue;
		entry = &resp->domain_list[resp->domain_list_len++];
		strscpy(entry->name, domains[i].domain, sizeof(entry->name));
		entry->instance = domains[i].instance;
	}
	resp->domain_list_valid = resp->domain_list_len != 0;
	rc = qmi_send_response(handle, peer, txn, SERVREG_GET_DOMAIN_LIST_REQ,
			       SERVREG_GET_DOMAIN_LIST_RESP_MAX_LEN,
			       servreg_get_domain_list_resp_ei, resp);
	if (rc < 0)
		pr_warn_ratelimited("Marble PD locator response failed: %zd\n", rc);
	kfree(resp);
}

static const struct qmi_msg_handler handlers[] = {
	{
		.type = QMI_REQUEST,
		.msg_id = SERVREG_GET_DOMAIN_LIST_REQ,
		.ei = servreg_get_domain_list_req_ei,
		.decoded_size = sizeof(struct servreg_get_domain_list_req),
		.fn = list_domains,
	},
	{}
};

static int __init marble_pdm_init(void)
{
	int rc;

	if (!of_machine_is_compatible("qcom,ukee-mtp"))
		return -ENODEV;
	BUILD_BUG_ON(ARRAY_SIZE(domains) > SERVREG_DOMAIN_LIST_LENGTH);
	rc = qmi_handle_init(&locator, SERVREG_GET_DOMAIN_LIST_REQ_MAX_LEN, NULL, handlers);
	if (rc)
		return rc;
	rc = qmi_add_server(&locator, SERVREG_LOCATOR_SERVICE, 0x101, 0);
	if (rc)
		qmi_handle_release(&locator);
	return rc;
}

static void __exit marble_pdm_exit(void)
{
	qmi_handle_release(&locator);
}

module_init(marble_pdm_init);
module_exit(marble_pdm_exit);
MODULE_DESCRIPTION("Marble ADSP and SLPI protection-domain locator");
MODULE_LICENSE("GPL");
