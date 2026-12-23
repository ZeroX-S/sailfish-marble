#include <linux/capability.h>
#include <linux/fs.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/netdevice.h>
#include <linux/nsproxy.h>
#include <linux/of.h>
#include <linux/pci.h>
#include <linux/rtnetlink.h>
#include <linux/uaccess.h>
#include <net/cfg80211.h>
#include <net/net_namespace.h>

static bool marble_wireless_device(const struct net_device *interface)
{
	struct device *parent;
	const struct pci_dev *pci;

	if (!interface || !interface->ieee80211_ptr)
		return false;
	parent = wiphy_dev(interface->ieee80211_ptr->wiphy);
	if (!parent || !dev_is_pci(parent) || !parent->driver ||
	    strcmp(parent->driver->name, "ath11k_pci"))
		return false;
	pci = to_pci_dev(parent);
	return pci->vendor == 0x17cb && pci->device == 0x1103;
}

static ssize_t wlan_write(struct file *file, const char __user *buffer,
			  size_t count, loff_t *offset)
{
	struct net *net = current->nsproxy->net_ns;
	struct net_device *interface;
	char command[4];
	size_t length = count;
	unsigned int flags;
	bool enable;
	int result;

	if (!ns_capable(net->user_ns, CAP_NET_ADMIN))
		return -EPERM;
	if (count < 2 || count > sizeof(command))
		return -EINVAL;
	if (copy_from_user(command, buffer, count))
		return -EFAULT;
	if (command[length - 1] == '\0')
		length--;
	if (length == 2 && !memcmp(command, "ON", length))
		enable = true;
	else if (length == 3 && !memcmp(command, "OFF", length))
		enable = false;
	else
		return -EINVAL;

	rtnl_lock();
	interface = __dev_get_by_name(net, "wlan0");
	if (!marble_wireless_device(interface)) {
		result = -ENODEV;
		if (!interface)
			pr_info_ratelimited("marble_wlan_state: wlan0 is absent in netns %u\n",
					    net->ns.inum);
		else
			netdev_warn(interface, "Android Wi-Fi HAL refused a non-Marble WLAN endpoint\n");
	} else {
		flags = enable ? interface->flags | IFF_UP : interface->flags & ~IFF_UP;
		result = dev_change_flags(interface, flags, NULL);
		if (!result)
			netdev_info(interface, "Android Wi-Fi HAL requested %s\n",
				    enable ? "ON" : "OFF");
		else
			netdev_warn(interface, "Android Wi-Fi HAL %s failed: %d\n",
				    enable ? "ON" : "OFF", result);
	}
	rtnl_unlock();
	if (result)
		return result;
	return count;
}

static const struct file_operations wlan_fops = {
	.owner = THIS_MODULE,
	.write = wlan_write,
};

static struct miscdevice wlan_device = {
	.minor = MISC_DYNAMIC_MINOR,
	.name = "wlan",
	.fops = &wlan_fops,
	.mode = 0600,
};

static int __init wlan_init(void)
{
	if (!of_machine_is_compatible("xiaomi,marble"))
		return -ENODEV;
	return misc_register(&wlan_device);
}

static void __exit wlan_exit(void)
{
	misc_deregister(&wlan_device);
}

module_init(wlan_init);
module_exit(wlan_exit);
MODULE_DESCRIPTION("Marble Android Wi-Fi driver state on mainline ath11k");
MODULE_LICENSE("GPL");
