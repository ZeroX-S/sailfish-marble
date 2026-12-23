// SPDX-License-Identifier: GPL-2.0-only
#include <linux/init.h>
#include <linux/module.h>
#include <linux/of.h>

#include "enable-imx355.h"

static int overlay_id;

static void remove_camera_overlay(void)
{
	int ret;

	if (!overlay_id)
		return;

	ret = of_overlay_remove(&overlay_id);
	if (ret)
		pr_err("marble_imx355_id_overlay=remove-failed|error=%d\n", ret);
	else
		pr_info("marble_imx355_id_overlay=removed\n");
}

static int __init enable_camera_overlay(void)
{
	int ret;

	if (!of_machine_is_compatible("xiaomi,marble"))
		return -ENODEV;

	ret = of_overlay_fdt_apply(overlay, sizeof(overlay), &overlay_id, NULL);
	if (ret) {
		remove_camera_overlay();
		return ret;
	}

	pr_info("marble_imx355_id_overlay=applied\n");
	return 0;
}

module_init(enable_camera_overlay);
module_exit(remove_camera_overlay);
MODULE_DESCRIPTION("Temporary IMX355 identification path on Xiaomi Marble");
MODULE_LICENSE("GPL");
