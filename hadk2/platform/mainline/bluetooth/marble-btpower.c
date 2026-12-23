// SPDX-License-Identifier: GPL-2.0-only
/* Legacy QTI Bluetooth power ioctls backed by the Marble WCN6855 sequencer. */
#include <linux/compat.h>
#include <linux/fs.h>
#include <linux/gpio/consumer.h>
#include <linux/kref.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/platform_device.h>
#include <linux/pwrseq/consumer.h>
#include <linux/slab.h>
#include <linux/uaccess.h>

#define BT_CMD_PWR_CTRL		0xbfad
#define BT_CMD_CHIPSET_VERS	0xbfae
#define BT_CMD_GET_CHIPSET_ID	0xbfaf
#define BT_CMD_CHECK_SW_CTRL	0xbfb0

struct marble_bt_power {
	struct miscdevice misc;
	struct kref refs;
	struct mutex lock;
	struct pwrseq_desc *pwrseq;
	bool powered;
	bool online;
};

static void marble_bt_free(struct kref *ref)
{
	struct marble_bt_power *bt = container_of(ref, struct marble_bt_power, refs);

	mutex_destroy(&bt->lock);
	kfree(bt);
}

static void marble_bt_put(void *data)
{
	struct marble_bt_power *bt = data;

	kref_put(&bt->refs, marble_bt_free);
}

static int marble_bt_set_power(struct marble_bt_power *bt, bool enabled)
{
	int error;

	if (bt->powered == enabled)
		return 0;
	error = enabled ? pwrseq_power_on(bt->pwrseq) : pwrseq_power_off(bt->pwrseq);
	if (!error) {
		bt->powered = enabled;
		dev_info(bt->misc.parent, "Bluetooth power %s\n", enabled ? "enabled" : "disabled");
	}
	return error;
}

static int marble_bt_open(struct inode *inode, struct file *file)
{
	struct marble_bt_power *bt = container_of(file->private_data, struct marble_bt_power, misc);
	int error = 0;

	mutex_lock(&bt->lock);
	if (bt->online) {
		kref_get(&bt->refs);
		file->private_data = bt;
	} else {
		error = -ENODEV;
	}
	mutex_unlock(&bt->lock);
	return error ?: nonseekable_open(inode, file);
}

static int marble_bt_release(struct inode *inode, struct file *file)
{
	/* Power votes belong to the HAL session, which holds the UART separately. */
	marble_bt_put(file->private_data);
	return 0;
}

static long marble_bt_ioctl(struct file *file, unsigned int command, unsigned long arg)
{
	static const char chipset[32] = "qcom,qca6490";
	struct marble_bt_power *bt = file->private_data;
	struct gpio_desc *swctrl;
	long ret = 0;

	mutex_lock(&bt->lock);
	if (!bt->online) {
		ret = -ENODEV;
		goto out;
	}
	switch (command) {
	case BT_CMD_PWR_CTRL:
		ret = arg <= 1 ? marble_bt_set_power(bt, arg) : -EOPNOTSUPP;
		break;
	case BT_CMD_CHIPSET_VERS:
		dev_info(bt->misc.parent, "HAL reported Bluetooth SoC version 0x%08x\n", (u32)arg);
		break;
	case BT_CMD_GET_CHIPSET_ID:
		if (copy_to_user((void __user *)arg, chipset, sizeof(chipset)))
			ret = -EFAULT;
		break;
	case BT_CMD_CHECK_SW_CTRL:
		swctrl = gpiod_get(bt->misc.parent, "swctrl", GPIOD_IN);
		if (IS_ERR(swctrl)) {
			ret = PTR_ERR(swctrl);
			break;
		}
		ret = gpiod_get_value_cansleep(swctrl);
		gpiod_put(swctrl);
		if (ret >= 0) {
			dev_dbg(bt->misc.parent, "SW_CTRL level %ld\n", ret);
			ret = 0;
		}
		break;
	default:
		ret = -ENOTTY;
		break;
	}
out:
	mutex_unlock(&bt->lock);
	return ret;
}

#ifdef CONFIG_COMPAT
static long marble_bt_compat_ioctl(struct file *file, unsigned int command, unsigned long arg)
{
	if (command == BT_CMD_GET_CHIPSET_ID)
		arg = (unsigned long)compat_ptr(arg);
	return marble_bt_ioctl(file, command, arg);
}
#endif

static const struct file_operations marble_bt_fops = {
	.owner = THIS_MODULE,
	.open = marble_bt_open,
	.release = marble_bt_release,
	.unlocked_ioctl = marble_bt_ioctl,
#ifdef CONFIG_COMPAT
	.compat_ioctl = marble_bt_compat_ioctl,
#endif
};

static int marble_bt_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct marble_bt_power *bt;
	int error;

	if (!of_machine_is_compatible("xiaomi,marble"))
		return -ENODEV;
	bt = kzalloc(sizeof(*bt), GFP_KERNEL);
	if (!bt)
		return -ENOMEM;
	kref_init(&bt->refs);
	mutex_init(&bt->lock);
	error = devm_add_action_or_reset(dev, marble_bt_put, bt);
	if (error)
		return error;

	bt->pwrseq = devm_pwrseq_get(dev, "bluetooth");
	if (IS_ERR(bt->pwrseq))
		return dev_err_probe(dev, PTR_ERR(bt->pwrseq), "WCN6855 power sequencer\n");
	bt->misc = (struct miscdevice) {
		.minor = MISC_DYNAMIC_MINOR,
		.name = "btpower",
		.fops = &marble_bt_fops,
		.parent = dev,
		.mode = 0600,
	};
	platform_set_drvdata(pdev, bt);
	bt->online = true;
	return misc_register(&bt->misc);
}

static void marble_bt_shutdown(struct platform_device *pdev)
{
	struct marble_bt_power *bt = platform_get_drvdata(pdev);

	mutex_lock(&bt->lock);
	bt->online = false;
	if (marble_bt_set_power(bt, false))
		dev_warn(&pdev->dev, "Could not release the Bluetooth power sequence\n");
	mutex_unlock(&bt->lock);
}

static void marble_bt_remove(struct platform_device *pdev)
{
	struct marble_bt_power *bt = platform_get_drvdata(pdev);

	misc_deregister(&bt->misc);
	marble_bt_shutdown(pdev);
}

static const struct of_device_id marble_bt_of_match[] = {
	{ .compatible = "xiaomi,marble-btpower-halium" },
	{}
};
MODULE_DEVICE_TABLE(of, marble_bt_of_match);

static struct platform_driver marble_bt_driver = {
	.driver = {
		.name = "marble-btpower",
		.of_match_table = marble_bt_of_match,
	},
	.probe = marble_bt_probe,
	.remove = marble_bt_remove,
	.shutdown = marble_bt_shutdown,
};
module_platform_driver(marble_bt_driver);

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Marble WCN6855 power control for the Android Bluetooth HAL");
