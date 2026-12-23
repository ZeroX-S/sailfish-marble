// SPDX-License-Identifier: GPL-2.0-only
/* Report the registered mainline sound card using the Marble Audio HAL ABI. */
#include <linux/kobject.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/string.h>
#include <linux/sysfs.h>
#include <sound/core.h>

#define MARBLE_CARD_NAME "ukee-mtp-snd-card"

static struct kobject *snd_card_kobj;

static ssize_t card_state_show(struct kobject *kobj, struct kobj_attribute *attr,
			       char *buf)
{
	struct snd_card *card = snd_card_ref(0);
	bool online = false;

	if (card) {
		online = !READ_ONCE(card->shutdown) && READ_ONCE(card->registered) &&
			 !strcmp(card->longname, MARBLE_CARD_NAME);
		snd_card_unref(card);
	}

	return sysfs_emit(buf, "%u\n", online);
}

static ssize_t card_state_store(struct kobject *kobj, struct kobj_attribute *attr,
				const char *buf, size_t count)
{
	/* AGM opens the attribute with O_RDWR even when only reading it. */
	return -EOPNOTSUPP;
}

static struct kobj_attribute card_state_attribute =
	__ATTR(card_state, 0660, card_state_show, card_state_store);

static int __init marble_snd_card_state_init(void)
{
	struct device_node *node;
	const char *model;
	int ret;

	if (!of_machine_is_compatible("xiaomi,marble"))
		return -ENODEV;

	node = of_find_node_by_path("/sound");
	if (!node)
		return -ENODEV;
	ret = of_property_read_string(node, "model", &model);
	if (!ret && strcmp(model, MARBLE_CARD_NAME))
		ret = -ENODEV;
	of_node_put(node);
	if (ret)
		return ret;

	snd_card_kobj = kobject_create_and_add("snd_card", kernel_kobj);
	if (!snd_card_kobj)
		return -ENOMEM;

	ret = sysfs_create_file(snd_card_kobj, &card_state_attribute.attr);
	if (ret)
		kobject_put(snd_card_kobj);
	return ret;
}

static void __exit marble_snd_card_state_exit(void)
{
	sysfs_remove_file(snd_card_kobj, &card_state_attribute.attr);
	kobject_put(snd_card_kobj);
}

module_init(marble_snd_card_state_init);
module_exit(marble_snd_card_state_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Marble Audio HAL sound card readiness");
