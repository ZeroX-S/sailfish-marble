// SPDX-License-Identifier: GPL-2.0-only
/*
 * Normal-mode NCI transport for Marble's original Android NFC HAL.
 * The downstream /dev/nq-nci ioctls use scalar arguments, including on AArch32.
 */
#include <linux/delay.h>
#include <linux/fs.h>
#include <linux/gpio/consumer.h>
#include <linux/i2c.h>
#include <linux/interrupt.h>
#include <linux/kref.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/regulator/consumer.h>
#include <linux/slab.h>
#include <linux/uaccess.h>
#include <linux/wait.h>

#define NFC_SET_PWR		_IOW(0xe9, 0x01, unsigned int)
#define NFC_GET_PLATFORM_TYPE	_IO(0xe9, 0x04)
#define NFC_GET_IRQ_STATE	_IO(0xe9, 0x06)
#define NFCC_GET_INFO		_IOW(0xe9, 0x09, unsigned int)

#define NCI_HEADER_SIZE		3
#define NCI_MAX_PACKET		(NCI_HEADER_SIZE + 255)

struct marble_nci {
	struct i2c_client *client;
	struct gpio_desc *data_ready;
	struct gpio_desc *ven;
	struct regulator *supply;
	struct miscdevice misc;
	struct kref refs;
	struct mutex io_lock;
	struct mutex read_lock;
	wait_queue_head_t wait;
	atomic_t event;
	u32 info;
	bool online;
	bool open;
	bool powered;
	bool supply_enabled;
};

static void marble_nci_free(struct kref *refs)
{
	struct marble_nci *nci = container_of(refs, struct marble_nci, refs);

	mutex_destroy(&nci->read_lock);
	mutex_destroy(&nci->io_lock);
	kfree(nci);
}

static void marble_nci_put(void *data)
{
	struct marble_nci *nci = data;

	kref_put(&nci->refs, marble_nci_free);
}

static void marble_nci_signal(struct marble_nci *nci)
{
	atomic_inc(&nci->event);
	wake_up_interruptible(&nci->wait);
}

static irqreturn_t marble_nci_irq(int irq, void *data)
{
	marble_nci_signal(data);
	return IRQ_HANDLED;
}

static int marble_nci_power(struct marble_nci *nci, bool on)
{
	int error = 0;

	if (on && !nci->supply_enabled) {
		error = regulator_enable(nci->supply);
		if (error)
			return error;
		nci->supply_enabled = true;
	}
	if (nci->powered != on) {
		gpiod_set_value_cansleep(nci->ven, on);
		usleep_range(10000, 11000);
		nci->powered = on;
		marble_nci_signal(nci);
	}
	if (!on && nci->supply_enabled) {
		error = regulator_disable(nci->supply);
		if (!error)
			nci->supply_enabled = false;
	}
	return error;
}

static int marble_nci_open(struct inode *inode, struct file *file)
{
	struct marble_nci *nci = container_of(file->private_data, struct marble_nci, misc);
	int error = 0;

	mutex_lock(&nci->io_lock);
	if (!nci->online) {
		error = -ENODEV;
	} else if (nci->open) {
		error = -EBUSY;
	} else {
		nci->open = true;
		kref_get(&nci->refs);
		file->private_data = nci;
	}
	mutex_unlock(&nci->io_lock);
	return error ?: stream_open(inode, file);
}

static int marble_nci_release(struct inode *inode, struct file *file)
{
	struct marble_nci *nci = file->private_data;
	int error = 0;

	mutex_lock(&nci->io_lock);
	if (nci->online)
		error = marble_nci_power(nci, false);
	nci->open = false;
	mutex_unlock(&nci->io_lock);
	marble_nci_put(nci);
	return error;
}

static ssize_t marble_nci_read(struct file *file, char __user *out, size_t size,
			       loff_t *offset)
{
	struct marble_nci *nci = file->private_data;
	u8 data[NCI_MAX_PACKET];
	int event;
	int ret;

	if (!size)
		return 0;
	size = min(size, sizeof(data));
	ret = mutex_lock_interruptible(&nci->read_lock);
	if (ret)
		return ret;

	for (;;) {
		mutex_lock(&nci->io_lock);
		event = atomic_read(&nci->event);
		if (!nci->online)
			ret = -ENODEV;
		else if (!nci->powered)
			ret = -EIO;
		else {
			ret = gpiod_get_value(nci->data_ready);
			if (ret > 0) {
				ret = i2c_master_recv(nci->client, data, size);
				mutex_unlock(&nci->io_lock);
				break;
			}
			if (!ret)
				ret = -EAGAIN;
		}
		mutex_unlock(&nci->io_lock);

		if (ret != -EAGAIN || (file->f_flags & O_NONBLOCK))
			break;
		ret = wait_event_interruptible(nci->wait, atomic_read(&nci->event) != event);
		if (ret)
			break;
	}
	if (ret > 0 && copy_to_user(out, data, ret))
		ret = -EFAULT;
	mutex_unlock(&nci->read_lock);
	return ret;
}

static ssize_t marble_nci_write(struct file *file, const char __user *in, size_t size,
				loff_t *offset)
{
	struct marble_nci *nci = file->private_data;
	u8 data[NCI_MAX_PACKET];
	int ret;

	if (!size)
		return 0;
	if (size < NCI_HEADER_SIZE || size > sizeof(data))
		return -EMSGSIZE;
	if (copy_from_user(data, in, size))
		return -EFAULT;
	if (data[0] >> 5 > 1 || size != NCI_HEADER_SIZE + data[2])
		return -EPROTO;
	/* A vendor CORE_RESET value also enters the firmware loader. */
	if (data[0] == 0x20 && data[1] == 0 && (data[2] != 1 || data[3] > 1))
		return -EOPNOTSUPP;

	mutex_lock(&nci->io_lock);
	if (!nci->online)
		ret = -ENODEV;
	else if (!nci->powered)
		ret = -EIO;
	else
		ret = i2c_master_send(nci->client, data, size);
	mutex_unlock(&nci->io_lock);
	return ret;
}

static long marble_nci_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	struct marble_nci *nci = file->private_data;
	long ret;

	mutex_lock(&nci->io_lock);
	if (!nci->online) {
		ret = -ENODEV;
		goto unlock;
	}
	switch (cmd) {
	case NFC_SET_PWR:
		switch (arg) {
		case 0: /* VEN low */
		case 1: /* VEN high */
			ret = marble_nci_power(nci, arg);
			break;
		case 5: /* VEN reset in NCI mode */
			ret = marble_nci_power(nci, false);
			if (!ret)
				ret = marble_nci_power(nci, true);
			break;
		case 6: /* Firmware request low, held low by this driver */
		case 7: /* HAL enabled notification */
		case 8: /* HAL disabled notification */
			ret = 0;
			break;
		default:
			ret = -EOPNOTSUPP;
		}
		break;
	case NFC_GET_PLATFORM_TYPE:
		ret = 0; /* I2C */
		break;
	case NFC_GET_IRQ_STATE:
		ret = nci->powered ? gpiod_get_value(nci->data_ready) : 0;
		break;
	case NFCC_GET_INFO:
		ret = nci->info;
		break;
	default:
		ret = -ENOTTY;
	}
unlock:
	mutex_unlock(&nci->io_lock);
	return ret;
}

static const struct file_operations marble_nci_fops = {
	.owner = THIS_MODULE,
	.open = marble_nci_open,
	.release = marble_nci_release,
	.read = marble_nci_read,
	.write = marble_nci_write,
	.unlocked_ioctl = marble_nci_ioctl,
	.compat_ioctl = marble_nci_ioctl,
};

static int marble_nci_recv_packet(struct marble_nci *nci, u8 *packet)
{
	int length;
	int ret;

	ret = wait_event_interruptible_timeout(nci->wait,
			gpiod_get_value(nci->data_ready) > 0, msecs_to_jiffies(800));
	if (ret <= 0)
		return ret ?: -ETIMEDOUT;
	ret = i2c_master_recv(nci->client, packet, NCI_HEADER_SIZE);
	if (ret != NCI_HEADER_SIZE)
		return ret < 0 ? ret : -EIO;
	length = packet[2];
	if (!length)
		return 0;
	ret = i2c_master_recv(nci->client, packet + NCI_HEADER_SIZE, length);
	return ret == length ? ret : (ret < 0 ? ret : -EIO);
}

static int marble_nci_identify(struct marble_nci *nci)
{
	static const u8 core_reset[] = { 0x20, 0x00, 0x01, 0x00 };
	u8 packet[NCI_MAX_PACKET];
	const u8 *version;
	int ret;
	int error;

	error = marble_nci_power(nci, true);
	if (error)
		return error;
	/* Match the board's normal-mode VEN reset before talking to the chip. */
	gpiod_set_value_cansleep(nci->ven, 0);
	usleep_range(10000, 11000);
	gpiod_set_value_cansleep(nci->ven, 1);
	msleep(100);

	ret = i2c_master_send(nci->client, core_reset, sizeof(core_reset));
	if (ret != sizeof(core_reset)) {
		error = ret < 0 ? ret : -EIO;
		goto power_off;
	}
	ret = marble_nci_recv_packet(nci, packet);
	if (ret != 1 || packet[0] != 0x40 || packet[1] != 0 || packet[3] != 0) {
		error = ret < 0 ? ret : -EPROTO;
		goto power_off;
	}
	ret = marble_nci_recv_packet(nci, packet);
	if (ret < 9 || packet[0] != 0x60 || packet[1] != 0 || packet[5] >> 4 != 2) {
		error = ret < 0 ? ret : -EPROTO;
		goto power_off;
	}
	version = packet + NCI_HEADER_SIZE + ret - 4;
	nci->info = version[0] | ((u32)version[1] << 8) |
		((u32)version[2] << 16) | ((u32)version[3] << 24);
	dev_info(&nci->client->dev, "NCI controller 0x%02x ROM %u firmware %u.%u\n",
		 version[0], version[1], version[2], version[3]);
power_off:
	ret = marble_nci_power(nci, false);
	return error ?: ret;
}

static int marble_nci_probe(struct i2c_client *client)
{
	struct device *dev = &client->dev;
	struct gpio_desc *gpio;
	struct marble_nci *nci;
	int error;

	if (!of_machine_is_compatible("xiaomi,marble") ||
	    !i2c_check_functionality(client->adapter, I2C_FUNC_I2C))
		return -ENODEV;
	nci = kzalloc(sizeof(*nci), GFP_KERNEL);
	if (!nci)
		return -ENOMEM;
	nci->client = client;
	kref_init(&nci->refs);
	mutex_init(&nci->io_lock);
	mutex_init(&nci->read_lock);
	init_waitqueue_head(&nci->wait);
	atomic_set(&nci->event, 0);
	error = devm_add_action_or_reset(dev, marble_nci_put, nci);
	if (error)
		return error;

	nci->data_ready = devm_gpiod_get(dev, "irq", GPIOD_IN);
	if (IS_ERR(nci->data_ready))
		return dev_err_probe(dev, PTR_ERR(nci->data_ready), "IRQ GPIO\n");
	if (gpiod_cansleep(nci->data_ready) || client->irq <= 0)
		return -EINVAL;
	nci->ven = devm_gpiod_get(dev, "enable", GPIOD_OUT_LOW);
	if (IS_ERR(nci->ven))
		return dev_err_probe(dev, PTR_ERR(nci->ven), "VEN GPIO\n");
	gpio = devm_gpiod_get(dev, "firmware", GPIOD_OUT_LOW);
	if (IS_ERR(gpio))
		return dev_err_probe(dev, PTR_ERR(gpio), "firmware request GPIO\n");
	gpio = devm_gpiod_get(dev, "clock-request", GPIOD_IN);
	if (IS_ERR(gpio))
		return dev_err_probe(dev, PTR_ERR(gpio), "clock request GPIO\n");
	nci->supply = devm_regulator_get(dev, "vddio");
	if (IS_ERR(nci->supply))
		return dev_err_probe(dev, PTR_ERR(nci->supply), "VDDIO supply\n");
	error = devm_request_irq(dev, client->irq, marble_nci_irq, 0, "marble-nci", nci);
	if (error)
		return dev_err_probe(dev, error, "data ready IRQ\n");

	error = marble_nci_identify(nci);
	if (error)
		return dev_err_probe(dev, error, "NCI CORE_RESET\n");
	nci->misc = (struct miscdevice) {
		.minor = MISC_DYNAMIC_MINOR,
		.name = "nq-nci",
		.fops = &marble_nci_fops,
		.parent = dev,
		.mode = 0600,
	};
	i2c_set_clientdata(client, nci);
	nci->online = true;
	return misc_register(&nci->misc);
}

static void marble_nci_shutdown(struct i2c_client *client)
{
	struct marble_nci *nci = i2c_get_clientdata(client);

	mutex_lock(&nci->io_lock);
	nci->online = false;
	if (marble_nci_power(nci, false))
		dev_warn(&client->dev, "could not disable VDDIO\n");
	marble_nci_signal(nci);
	mutex_unlock(&nci->io_lock);
}

static void marble_nci_remove(struct i2c_client *client)
{
	struct marble_nci *nci = i2c_get_clientdata(client);

	misc_deregister(&nci->misc);
	marble_nci_shutdown(client);
}

static const struct of_device_id marble_nci_match[] = {
	{ .compatible = "xiaomi,marble-nci-halium" },
	{}
};
MODULE_DEVICE_TABLE(of, marble_nci_match);

static struct i2c_driver marble_nci_driver = {
	.driver = {
		.name = "marble-nci",
		.of_match_table = marble_nci_match,
	},
	.probe = marble_nci_probe,
	.remove = marble_nci_remove,
	.shutdown = marble_nci_shutdown,
};
module_i2c_driver(marble_nci_driver);

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Marble NCI transport for the Android NFC HAL");
