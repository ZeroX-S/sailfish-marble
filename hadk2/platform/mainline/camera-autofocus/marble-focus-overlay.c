// SPDX-License-Identifier: GPL-2.0-only
/* Reversible, board-checked GT9764 device-tree attachment for the native kernel. */
#include <linux/errno.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/slab.h>
#include "marble-focus-blob.h"

static int overlay_id;
static int __init marble_focus_init(void)
{
    struct device_node *sensor;
    u32 reg, io_supply, motor_supply;
    void *aligned_fdt;
    int ret = -ENODEV;
    if (!of_machine_is_compatible("xiaomi,marble"))
        return -ENODEV;
    sensor = of_find_node_by_path("/soc@0/cci@ac15000/i2c-bus@1/camera@10");
    if (!sensor)
        return -ENODEV;
    if (of_property_read_u32(sensor, "reg", &reg) || reg != 0x10 ||
        of_property_read_u32(sensor, "dovdd-supply", &io_supply) || io_supply != 0xe2 ||
        of_property_read_u32(sensor, "afvdd-supply", &motor_supply) || motor_supply != 0x16d)
        goto out;
    if (of_find_property(sensor, "lens-focus", NULL)) {
        ret = -EEXIST;
        goto out;
    }
    /* libfdt requires eight-byte alignment; a byte array is insufficient. */
    aligned_fdt = kmemdup(marble_focus_blob, sizeof(marble_focus_blob), GFP_KERNEL);
    if (!aligned_fdt) {
        ret = -ENOMEM;
        goto out;
    }
    ret = of_overlay_fdt_apply(aligned_fdt, sizeof(marble_focus_blob), &overlay_id, NULL);
    kfree(aligned_fdt);
    if (ret && overlay_id > 0)
        of_overlay_remove(&overlay_id);
    if (!ret)
        pr_info("marble_focus_overlay=ready|actuator=gt9764|bus=4|address=0x0c|overlay=%d\n", overlay_id);
out:
    of_node_put(sensor);
    return ret;
}
static void __exit marble_focus_exit(void)
{
    int ret = of_overlay_remove(&overlay_id);
    pr_info("marble_focus_overlay=removed|result=%d\n", ret);
}
module_init(marble_focus_init);
module_exit(marble_focus_exit);
MODULE_DESCRIPTION("Marble GT9764 lens attachment with verified native power supplies");
MODULE_LICENSE("GPL");
