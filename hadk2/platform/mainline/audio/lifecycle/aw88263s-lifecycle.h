/* SPDX-License-Identifier: GPL-2.0-only */
/* Included after the shared register/profile helpers in aw88261.c. */

static bool aw88263s_start_requested(struct aw88261 *aw)
{
	return READ_ONCE(aw->playback_active) && READ_ONCE(aw->playback_triggered) &&
		!READ_ONCE(aw->stream_muted) &&
		!READ_ONCE(aw->suspended);
}

/* Call with aw->lock held. Do not trust a cached OFF status after power loss. */
static int aw88263s_power_down_locked(struct aw88261 *aw)
{
	struct aw_device *dev = aw->aw_pa;
	int ret, error;

	ret = aw88261_dev_mute(dev, true);
	/* Let the 0x2032 hardware mute settle before removing amplifier power. */
	if (!ret)
		usleep_range(5000, 5050);
	error = aw88261_dev_i2s_tx_enable(dev, false);
	if (!ret)
		ret = error;
	error = aw88261_dev_amppd(dev, true);
	if (!ret)
		ret = error;
	error = aw88261_dev_pwd(dev, true);
	if (!ret)
		ret = error;

	dev->status = AW88261_DEV_PW_OFF;
	aw->power_state = READ_ONCE(aw->suspended) ? AW88263S_SUSPENDED :
		(ret ? AW88263S_FAULT : AW88263S_OFF);
	if (ret) {
		aw->profile_dirty = true;
		dev_err(dev->dev, "lifecycle power-down failed: %d, gen=%u\n",
			ret, aw->generation);
	}
	return ret;
}

/* Finish the reset, ACF and calibration transaction before PCM data can start. */
static int aw88263s_prepare_locked(struct aw88261 *aw)
{
	struct aw_device *dev = aw->aw_pa;
	unsigned int id;
	int ret;

	if (READ_ONCE(aw->suspended))
		return -EHOSTDOWN;
	if (dev->fw_status != AW88261_DEV_FW_OK)
		return -EAGAIN;

	ret = aw88263s_power_down_locked(aw);
	if (ret)
		goto fault;
	ret = regmap_read(dev->regmap, AW88261_ID_REG, &id);
	if (ret)
		goto fault;
	if (id != AW88263S_CHIP_ID) {
		ret = -ENODEV;
		goto fault;
	}

	ret = aw88261_reg_update(aw, aw->phase_sync || aw->profile_dirty);
	if (ret)
		goto fault;
	ret = aw88261_dev_mute(dev, true);
	if (ret)
		goto fault;
	ret = aw88261_dev_i2s_tx_enable(dev, false);
	if (ret)
		goto fault;

	aw->profile_dirty = false;
	aw->power_state = AW88263S_PREPARED;
	aw->start_attempts = 0;
	aw->generation++;
	return 0;

fault:
	aw88263s_power_down_locked(aw);
	aw->profile_dirty = true;
	aw->power_state = AW88263S_FAULT;
	return ret;
}

/* One bounded readiness check; all I2C operations remain under aw->lock. */
static int aw88263s_start_locked(struct aw88261 *aw)
{
	struct aw_device *dev = aw->aw_pa;
	unsigned int status, ignored;
	int ret;

	if (!aw88263s_start_requested(aw))
		return -ECANCELED;
	if (aw->power_state == AW88263S_RUNNING)
		return 0;
	if (aw->power_state == AW88263S_PREPARED) {
		ret = aw88261_dev_pwd(dev, false);
		if (ret)
			return ret;
		usleep_range(2000, 2010);
		aw->power_state = AW88263S_WAIT_PLL;
	}
	if (aw->power_state != AW88263S_WAIT_PLL &&
	    aw->power_state != AW88263S_WAIT_SYSST)
		return -EPIPE;

	ret = regmap_read(dev->regmap, AW88261_SYSST_REG, &status);
	if (ret)
		return ret;
	/* A missing clock is expected initially; electrical/thermal faults are not. */
	if (status & (AW88263S_SYSST_FAULT & ~BIT(5)))
		return -EIO;
	if ((status & AW88261_BIT_PLL_CHECK) != AW88261_BIT_PLL_CHECK)
		return -EAGAIN;
	if (aw->power_state == AW88263S_WAIT_PLL) {
		ret = aw88261_dev_amppd(dev, false);
		if (ret)
			return ret;
		usleep_range(1000, 1050);
		aw->power_state = AW88263S_WAIT_SYSST;
	}

	ret = regmap_read(dev->regmap, AW88261_SYSST_REG, &status);
	if (ret)
		return ret;
	/* PLL alone is insufficient: boost and class-D must be ready too. */
	if (status & AW88263S_SYSST_FAULT)
		return -EIO;
	if ((status & AW88263S_SYSST_READY) != AW88263S_SYSST_READY)
		return -EAGAIN;

	ret = aw88261_dev_i2s_tx_enable(dev, true);
	if (ret)
		return ret;
	ret = regmap_read(dev->regmap, AW88261_SYSINT_REG, &ignored);
	if (ret)
		return ret;
	ret = regmap_read(dev->regmap, AW88261_SYSINT_REG, &ignored);
	if (ret)
		return ret;
	ret = aw88261_dev_set_volume(dev, dev->volume_desc.ctl_volume);
	if (ret)
		return ret;

	if (!aw88263s_start_requested(aw))
		return -ECANCELED;
	if (time_after_eq(jiffies, aw->start_deadline))
		return -ETIMEDOUT;
	if (aw->amppd_st) {
		ret = aw88261_dev_amppd(dev, true);
		if (ret)
			return ret;
	} else if (!aw->mute_st) {
		/* The last write enables output, after clocks, analog readiness and data setup. */
		ret = regmap_update_bits(dev->regmap, AW88261_SYSCTRL2_REG,
					AW88263S_HMUTE_MASK, 0);
		if (ret)
			return ret;
	}
	/* A stop can arrive while the final I2C transfer was in progress. */
	if (!aw88263s_start_requested(aw))
		return -ECANCELED;

	dev->status = AW88261_DEV_PW_ON;
	aw->power_state = AW88263S_RUNNING;
	dev_dbg(dev->dev, "lifecycle ready gen=%u attempts=%u\n",
		aw->generation, aw->start_attempts);
	return 0;
}

static void aw88263s_start_work(struct aw88261 *aw)
{
	int ret;

	mutex_lock(&aw->lock);
	if (!aw88263s_start_requested(aw)) {
		if (!READ_ONCE(aw->suspended) && aw->power_state != AW88263S_OFF &&
		    aw->power_state != AW88263S_FAULT)
			aw88263s_power_down_locked(aw);
		goto out;
	}
	if (time_after_eq(jiffies, aw->start_deadline)) {
		ret = -ETIMEDOUT;
		goto fault;
	}

	aw->start_attempts++;
	ret = aw88263s_start_locked(aw);
	if (!ret)
		goto out;
	if (ret == -EAGAIN && aw88263s_start_requested(aw)) {
		queue_delayed_work(system_dfl_wq, &aw->start_work,
				   msecs_to_jiffies(AW88263S_CLOCK_POLL_MS));
		goto out;
	}

fault:
	aw88263s_power_down_locked(aw);
	aw->profile_dirty = true;
	if (ret != -ECANCELED) {
		aw->power_state = AW88263S_FAULT;
		dev_err(aw->aw_pa->dev, "lifecycle start failed: %d, gen=%u\n",
			ret, aw->generation);
	}
out:
	mutex_unlock(&aw->lock);
}

/* Invalidate the request before waiting for a worker holding the I2C mutex. */
static int aw88263s_quiesce(struct aw88261 *aw, bool suspend)
{
	int ret;

	WRITE_ONCE(aw->playback_active, false);
	if (suspend) {
		WRITE_ONCE(aw->playback_triggered, false);
		WRITE_ONCE(aw->stream_muted, true);
		WRITE_ONCE(aw->suspended, true);
	}
	cancel_delayed_work_sync(&aw->start_work);
	mutex_lock(&aw->lock);
	ret = aw88263s_power_down_locked(aw);
	if (suspend)
		aw->profile_dirty = true;
	aw->generation++;
	mutex_unlock(&aw->lock);
	return ret;
}

static int aw88263s_playback_event(struct aw88261 *aw, int event)
{
	int ret = 0;

	if (event == SND_SOC_DAPM_POST_PMD)
		return aw88263s_quiesce(aw, false);
	if (event != SND_SOC_DAPM_PRE_PMU)
		return 0;

	cancel_delayed_work_sync(&aw->start_work);
	mutex_lock(&aw->lock);
	WRITE_ONCE(aw->playback_active, true);
	ret = aw88263s_prepare_locked(aw);
	if (ret) {
		WRITE_ONCE(aw->playback_active, false);
	} else if (aw88263s_start_requested(aw)) {
		/* A DAPM route can be re-enabled while its PCM is already running. */
		aw->start_deadline = jiffies + msecs_to_jiffies(AW88263S_CLOCK_TIMEOUT_MS);
		queue_delayed_work(system_dfl_wq, &aw->start_work, 0);
	}
	mutex_unlock(&aw->lock);
	return ret;
}

static int aw88263s_mute_stream(struct aw88261 *aw, bool mute)
{
	int ret = 0;

	WRITE_ONCE(aw->stream_muted, mute);
	if (mute)
		cancel_delayed_work_sync(&aw->start_work);
	mutex_lock(&aw->lock);
	if (mute) {
		ret = aw88263s_power_down_locked(aw);
	} else if (READ_ONCE(aw->suspended)) {
		ret = -EHOSTDOWN;
	} else if (READ_ONCE(aw->playback_active)) {
		if (aw->power_state == AW88263S_OFF || aw->power_state == AW88263S_FAULT)
			ret = aw88263s_prepare_locked(aw);
		if (!ret && aw88263s_start_requested(aw)) {
			aw->start_deadline = jiffies + msecs_to_jiffies(AW88263S_CLOCK_TIMEOUT_MS);
			queue_delayed_work(system_dfl_wq, &aw->start_work, 0);
		}
	}
	mutex_unlock(&aw->lock);
	return ret;
}

/* Trigger callbacks are atomic: only publish intent and schedule I2C work. */
static int aw88263s_trigger(struct aw88261 *aw, int cmd)
{
	switch (cmd) {
	case SNDRV_PCM_TRIGGER_START:
		if (READ_ONCE(aw->suspended))
			return -EHOSTDOWN;
		if (READ_ONCE(aw->playback_active) &&
		    READ_ONCE(aw->power_state) == AW88263S_FAULT)
			return -EIO;
		WRITE_ONCE(aw->start_deadline,
			jiffies + msecs_to_jiffies(AW88263S_CLOCK_TIMEOUT_MS));
		WRITE_ONCE(aw->playback_triggered, true);
		if (aw88263s_start_requested(aw))
			mod_delayed_work(system_dfl_wq, &aw->start_work, 0);
		return 0;
	case SNDRV_PCM_TRIGGER_STOP:
	case SNDRV_PCM_TRIGGER_SUSPEND:
		WRITE_ONCE(aw->playback_triggered, false);
		mod_delayed_work(system_dfl_wq, &aw->start_work, 0);
		return 0;
	case SNDRV_PCM_TRIGGER_RESUME:
	case SNDRV_PCM_TRIGGER_PAUSE_PUSH:
	case SNDRV_PCM_TRIGGER_PAUSE_RELEASE:
		return -ENOSYS;
	default:
		return -EINVAL;
	}
}

static int aw88263s_component_suspend(struct aw88261 *aw)
{
	/* ASoC only calls this for a component whose active paths permit suspend. */
	return aw88263s_quiesce(aw, true);
}

static int aw88263s_component_resume(struct aw88261 *aw)
{
	/* Reinitialise on demand; resume alone must not enable an idle speaker. */
	WRITE_ONCE(aw->playback_active, false);
	WRITE_ONCE(aw->playback_triggered, false);
	WRITE_ONCE(aw->stream_muted, true);
	cancel_delayed_work_sync(&aw->start_work);
	mutex_lock(&aw->lock);
	aw->aw_pa->status = AW88261_DEV_PW_OFF;
	aw->power_state = AW88263S_OFF;
	aw->profile_dirty = true;
	WRITE_ONCE(aw->playback_active, false);
	WRITE_ONCE(aw->playback_triggered, false);
	WRITE_ONCE(aw->stream_muted, true);
	WRITE_ONCE(aw->suspended, false);
	mutex_unlock(&aw->lock);
	return 0;
}

static int aw88263s_set_target_volume(struct aw88261 *aw, unsigned int value)
{
	struct aw_volume_desc *volume = &aw->aw_pa->volume_desc;
	unsigned int previous;
	int ret = 0;

	mutex_lock(&aw->lock);
	previous = volume->ctl_volume;
	if (previous != value) {
		volume->ctl_volume = value;
		if (aw->power_state == AW88263S_RUNNING && aw88263s_start_requested(aw)) {
			ret = aw88261_dev_set_volume(aw->aw_pa, value);
			if (ret)
				volume->ctl_volume = previous;
		}
		if (!ret)
			ret = 1;
	}
	mutex_unlock(&aw->lock);
	return ret;
}

static int aw88263s_profile_changed_locked(struct aw88261 *aw)
{
	aw->profile_dirty = true;
	if (READ_ONCE(aw->suspended) || !READ_ONCE(aw->playback_active))
		return 0;
	return aw88263s_prepare_locked(aw);
}
