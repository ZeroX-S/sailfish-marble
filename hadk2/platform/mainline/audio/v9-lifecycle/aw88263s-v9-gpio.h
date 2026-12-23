/* SPDX-License-Identifier: GPL-2.0-only */
/* V9 PID2032 reset and enabled IRQ behavior, adapted to mainline descriptors. */

static int aw88263s_v9_reset_probe(struct aw88261 *aw, struct device *dev)
{
	if (!of_machine_is_compatible("xiaomi,marble"))
		return 0;
	aw->reset_gpio = devm_gpiod_get_optional(dev, "reset", GPIOD_OUT_LOW);
	if (IS_ERR(aw->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(aw->reset_gpio), "V9 reset GPIO unavailable\n");
	aw->v9_irq_gpio = devm_gpiod_get_optional(dev, "irq", GPIOD_IN);
	if (IS_ERR(aw->v9_irq_gpio))
		return dev_err_probe(dev, PTR_ERR(aw->v9_irq_gpio), "V9 IRQ GPIO unavailable\n");
	if (aw->reset_gpio) {
		gpiod_set_value_cansleep(aw->reset_gpio, 0);
		mdelay(1);
		gpiod_set_value_cansleep(aw->reset_gpio, 1);
		mdelay(2);
		aw->v9_hardware_reset = true;
	}
	return 0;
}

/* The reference's active #else only reads/logs and restores the profile mask.
 * Its disabled IRQ stop/reset/restart branch is deliberately not introduced.
 */
static void aw88263s_v9_interrupt_work(struct work_struct *work)
{
	struct aw88261 *aw = container_of(work, struct aw88261, v9_irq_work.work);
	struct aw_device *dev = aw->aw_pa;
	int ret;

	ret = aw88263s_v9_interrupt_transaction(aw);
	WRITE_ONCE(aw->v9_irq_worker_runs, READ_ONCE(aw->v9_irq_worker_runs) + 1);
	if (ret)
		dev_err(dev->dev, "v9 IRQ mask restore failed: %d\n", ret);
}

static irqreturn_t aw88263s_v9_irq(int irq, void *data)
{
	struct aw88261 *aw = data;
	int ret;
	(void)irq;

	ret = aw88263s_v9_mask(aw, false);
	WRITE_ONCE(aw->v9_irq_handled, READ_ONCE(aw->v9_irq_handled) + 1);
	if (ret)
		dev_err(aw->aw_pa->dev, "v9 IRQ default mask failed: %d\n", ret);
	if (aw->v9_work_queue)
		queue_delayed_work(aw->v9_work_queue, &aw->v9_irq_work, 0);
	return IRQ_HANDLED;
}

static int aw88263s_v9_request_irq(struct aw88261 *aw, struct device *dev)
{
	int ret;

	if (!of_machine_is_compatible("xiaomi,marble") ||
	    aw->aw_pa->chip_id != AW88263S_CHIP_ID)
		return 0;
	if (aw->v9_irq_gpio) {
		aw->v9_irq = gpiod_to_irq(aw->v9_irq_gpio);
		if (aw->v9_irq < 0)
			return aw->v9_irq;
		ret = devm_request_threaded_irq(dev, aw->v9_irq, NULL, aw88263s_v9_irq,
			IRQF_TRIGGER_FALLING | IRQF_ONESHOT, "aw88263s-v9", aw);
		if (ret)
			return dev_err_probe(dev, ret, "V9 falling-edge IRQ request failed\n");
		aw->v9_irq_registered = true;
	}
	if (of_property_read_bool(dev->of_node, "awinic,v9-resources") &&
	    (!aw->v9_hardware_reset || !aw->v9_irq_registered))
		return dev_err_probe(dev, -ENODEV, "V9 paired reset/IRQ resources incomplete\n");
	dev_info(dev, "marble_v9_resources=ready|channel=%u|reset=%u|irq=%u|reset_low_ms=1|reset_high_ms=2\n",
		aw->aw_pa->channel, aw->v9_hardware_reset, aw->v9_irq_registered);
	return 0;
}

static void aw88263s_v9_irq_quiesce(struct aw88261 *aw)
{
	if (aw->v9_irq_registered && !aw->v9_irq_disabled) {
		disable_irq(aw->v9_irq);
		aw->v9_irq_disabled = true;
	}
	cancel_delayed_work_sync(&aw->v9_irq_work);
}

static void aw88263s_v9_release_queue(void *data)
{
	struct aw88261 *aw = data;

	aw88263s_v9_irq_quiesce(aw);
	cancel_delayed_work_sync(&aw->start_work);
	if (aw->v9_work_queue) {
		destroy_workqueue(aw->v9_work_queue);
		aw->v9_work_queue = NULL;
	}
}

static int aw88263s_v9_create_queue(struct aw88261 *aw, struct device *dev)
{
	if (aw->v9_work_queue)
		return 0;
	/* Same per-device ordered/memory-reclaim semantics as create_singlethread_workqueue. */
	aw->v9_work_queue = alloc_ordered_workqueue("aw882xx", WQ_MEM_RECLAIM);
	if (!aw->v9_work_queue)
		return -EINVAL;
	return devm_add_action_or_reset(dev, aw88263s_v9_release_queue, aw);
}

/* Cached diagnostics only: no register or GPIO reads from a sysfs query. */
static ssize_t v9_state_show(struct device *dev, struct device_attribute *attribute, char *buffer)
{
	struct aw88261 *aw = dev_get_drvdata(dev);
	ssize_t size;
	(void)attribute;

	mutex_lock(&aw->lock);
	size = sysfs_emit(buffer,
		"schema=pid2032-v9-1|channel=%u|reset=%u|irq=%u|irq_number=%d|irq_handled=%u|irq_worker_runs=%u|ordered_wq=%u|profile_mask=%04x|default_mask=%04x|fw_ready=%u|power_state=%u|generation=%u|start_attempts=%u|profile_volume=%u\n",
		aw->aw_pa->channel, aw->v9_hardware_reset, aw->v9_irq_registered,
		aw->v9_irq, READ_ONCE(aw->v9_irq_handled), READ_ONCE(aw->v9_irq_worker_runs),
		aw->v9_work_queue != NULL,
		aw->v9_interrupt_mask, AW_V9_SYSINTM_DEFAULT,
		aw->aw_pa->fw_status == AW88261_DEV_FW_OK, aw->power_state,
		aw->generation, aw->start_attempts, aw->aw_pa->volume_desc.init_volume);
	mutex_unlock(&aw->lock);
	return size;
}
static DEVICE_ATTR_RO(v9_state);
static struct attribute *aw88263s_v9_attributes[] = {
	&dev_attr_v9_state.attr,
	NULL,
};
static const struct attribute_group aw88263s_v9_attribute_group = {
	.attrs = aw88263s_v9_attributes,
};
