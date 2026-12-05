// SPDX-License-Identifier: GPL-2.0-only
/* Feeds deterministic CCF failures to VideoCC in QEMU virt. */
#include <linux/clk-provider.h>
#include <linux/module.h>
#include <linux/of_device.h>
#include <linux/platform_device.h>
#include <linux/slab.h>

struct fixture_clk {
	struct clk_hw hw;
	bool fail_prepare;
};

static int fixture_prepare(struct clk_hw *hw)
{
	struct fixture_clk *clock = container_of(hw, struct fixture_clk, hw);

	if (clock->fail_prepare) {
		pr_info("vpu20 fixture: injected clk_prepare -EIO\n");
		return -EIO;
	}
	return 0;
}

static void fixture_unprepare(struct clk_hw *hw)
{
	pr_info("vpu20 fixture: unprepared iface after clk_enable failure\n");
}

static int fixture_enable(struct clk_hw *hw)
{
	pr_info("vpu20 fixture: injected clk_enable -EIO\n");
	return -EIO;
}

static const struct clk_ops fixture_ops = {
	.prepare = fixture_prepare,
	.unprepare = fixture_unprepare,
	.enable = fixture_enable,
};

static int fixture_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct clk_init_data init = {
		.name = dev_name(dev),
		.ops = &fixture_ops,
	};
	struct fixture_clk *clock;
	int ret;

	clock = devm_kzalloc(dev, sizeof(*clock), GFP_KERNEL);
	if (!clock)
		return -ENOMEM;
	clock->fail_prepare = of_property_read_bool(dev->of_node, "fail-prepare");
	clock->hw.init = &init;
	ret = devm_clk_hw_register(dev, &clock->hw);
	if (ret)
		return ret;
	return devm_of_clk_add_hw_provider(dev, of_clk_hw_simple_get, &clock->hw);
}

static const struct of_device_id fixture_of_match[] = {
	{ .compatible = "test,vpu20-failing-clock" },
	{ }
};

static struct platform_driver fixture_driver = {
	.probe = fixture_probe,
	.driver = {
		.name = "vpu20-fixture-clock",
		.of_match_table = fixture_of_match,
	},
};
module_platform_driver(fixture_driver);
MODULE_LICENSE("GPL");
