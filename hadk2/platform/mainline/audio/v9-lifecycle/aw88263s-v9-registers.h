/* SPDX-License-Identifier: GPL-2.0-only */
/* PID2032 device transactions ported from the shipped Awinic reference.
 * Copyright (c) 2019 AWINIC Technology CO., LTD.
 * Mainline regmap error returns are propagated by this adapter.
 */
#ifndef MARBLE_AW88263S_V9_REGISTERS_H
#define MARBLE_AW88263S_V9_REGISTERS_H
#include "aw88263s-v9-pid2032.h"

#define AW_V9_SYSINTM_DEFAULT 0xefbf
#define AW_V9_PLL_REG 0x66
#define AW_V9_CCO_BYPASS BIT(14)
#define AW_V9_CHECKS 10
#define AW_V9_START_RETRIES 5
#define AW_V9_VOLUME_STEP 48
#define AW_V9_FADE_IN_US 100
#define AW_V9_FADE_OUT_US 500

/* Vendor write_bits always reads and writes, including unchanged values. */
static int aw88263s_v9_update(struct aw_device *dev, unsigned int reg,
			      unsigned int changed_bits, unsigned int value)
{
	unsigned int before;
	int ret = regmap_read(dev->regmap, reg, &before);

	if (ret)
		return ret;
	return regmap_write(dev->regmap, reg,
			    (before & ~changed_bits) | (value & changed_bits));
}

static int aw88263s_v9_volume_get(struct aw_device *dev, unsigned int *value)
{
	unsigned int raw;
	int ret = regmap_read(dev->regmap, AW88261_SYSCTRL2_REG, &raw);

	if (ret)
		return ret;
	raw >>= 6;
	*value = (raw >> 6) * 48 + (raw & 63);
	return 0;
}

static int aw88263s_v9_volume_set(struct aw_device *dev, unsigned int value)
{
	unsigned int raw = ((value / 48) << 6) + value % 48;

	return aw88263s_v9_update(dev, AW88261_SYSCTRL2_REG, 0xffc0, raw << 6);
}

static int aw88263s_v9_fade_in(struct aw_device *dev)
{
	int i, ret;
	unsigned int target = dev->volume_desc.init_volume;

	for (i = dev->volume_desc.mute_volume; i >= (int)target; i -= AW_V9_VOLUME_STEP) {
		ret = aw88263s_v9_volume_set(dev, i);
		if (ret)
			return ret;
		usleep_range(AW_V9_FADE_IN_US, AW_V9_FADE_IN_US + 10);
	}
	if (i != (int)target)
		return aw88263s_v9_volume_set(dev, target);
	return 0;
}

static int aw88263s_v9_fade_out(struct aw_device *dev)
{
	unsigned int start_volume;
	int i, ret = aw88263s_v9_volume_get(dev, &start_volume);

	if (ret)
		return ret;
	for (i = start_volume; i <= (int)dev->volume_desc.mute_volume; i += AW_V9_VOLUME_STEP) {
		ret = aw88263s_v9_volume_set(dev, i);
		if (ret)
			return ret;
		usleep_range(AW_V9_FADE_OUT_US, AW_V9_FADE_OUT_US + 10);
	}
	if (i != (int)dev->volume_desc.mute_volume) {
		ret = aw88263s_v9_volume_set(dev, dev->volume_desc.mute_volume);
		if (ret)
			return ret;
		usleep_range(AW_V9_FADE_OUT_US, AW_V9_FADE_OUT_US + 10);
	}
	return 0;
}

static int aw88263s_v9_mute(struct aw_device *dev, bool mute)
{
	int ret;

	if (mute) {
		ret = aw88263s_v9_fade_out(dev);
		if (ret)
			return ret;
		ret = aw88263s_v9_update(dev, AW88261_SYSCTRL2_REG, BIT(4), BIT(4));
		if (ret)
			return ret;
		usleep_range(5000, 5050);
		return 0;
	}
	ret = aw88263s_v9_update(dev, AW88261_SYSCTRL2_REG, BIT(4), 0);
	return ret ? ret : aw88263s_v9_fade_in(dev);
}

static int aw88263s_v9_clear_interrupts(struct aw_device *dev)
{
	unsigned int ignored;
	int ret = regmap_read(dev->regmap, AW88261_SYSINT_REG, &ignored);

	if (ret)
		return ret;
	return regmap_read(dev->regmap, AW88261_SYSINT_REG, &ignored);
}

static int aw88263s_v9_mode1_pll(struct aw_device *dev)
{
	unsigned int value;
	int i, ret;

	for (i = 0; i < AW_V9_CHECKS; i++) {
		ret = regmap_read(dev->regmap, AW88261_SYSST_REG, &value);
		if (ret)
			return ret;
		if ((value & 0x11) == 0x11)
			return 0;
		usleep_range(2000, 2010);
	}
	return -1;
}

static int aw88263s_v9_pll(struct aw_device *dev)
{
	unsigned int value;
	int ret = aw88263s_v9_mode1_pll(dev);

	if (!ret)
		return 0;
	if (ret != -1)
		return ret;
	ret = regmap_read(dev->regmap, AW_V9_PLL_REG, &value);
	if (ret)
		return ret;
	if (!(value & AW_V9_CCO_BYPASS))
		return -1;
	ret = aw88263s_v9_update(dev, AW_V9_PLL_REG, AW_V9_CCO_BYPASS, 0);
	if (ret)
		return ret;
	ret = aw88263s_v9_mode1_pll(dev);
	/* V9 restores bypass even when the divided-mode check fails. */
	if (aw88263s_v9_update(dev, AW_V9_PLL_REG, AW_V9_CCO_BYPASS, AW_V9_CCO_BYPASS))
		return -EIO;
	if (!ret) {
		usleep_range(2000, 2010);
		ret = aw88263s_v9_mode1_pll(dev);
	}
	return ret;
}

static int aw88263s_v9_sysst(struct aw_device *dev)
{
	unsigned int value;
	int i, ret;

	/* Match the actual PID2032 V9 readiness predicate, not the AW3 extension. */
	for (i = 0; i < AW_V9_CHECKS; i++) {
		ret = regmap_read(dev->regmap, AW88261_SYSST_REG, &value);
		if (ret)
			return ret;
		if ((value & 0x0311) == 0x0311)
			return 0;
		usleep_range(2000, 2010);
	}
	return -1;
}

static int aw88263s_v9_tx(struct aw88261 *aw, bool enable)
{
	return aw88263s_v9_update(aw->aw_pa, AW88263S_I2SCFG1_REG, BIT(0),
				 enable ? aw->v9_tx_reserved : 0);
}

static int aw88263s_v9_mask(struct aw88261 *aw, bool profile)
{
	return regmap_write(aw->aw_pa->regmap, AW88261_SYSINTM_REG,
			    profile ? READ_ONCE(aw->v9_interrupt_mask) : AW_V9_SYSINTM_DEFAULT);
}

static int aw88263s_v9_interrupt_transaction(struct aw88261 *aw)
{
	unsigned int status, interrupt;
	int ret, first = 0;

	ret = regmap_read(aw->aw_pa->regmap, AW88261_SYSST_REG, &status);
	if (ret) first = ret;
	else dev_info(aw->aw_pa->dev, "v9 IRQ SYSST=0x%04x\n", status);
	ret = regmap_read(aw->aw_pa->regmap, AW88261_SYSINT_REG, &interrupt);
	if (ret && !first) first = ret;
	else if (!ret) dev_info(aw->aw_pa->dev, "v9 IRQ SYSINT=0x%04x\n", interrupt);
	ret = aw88263s_v9_mask(aw, true);
	return first ? first : ret;
}

static void aw88263s_v9_dump(struct aw_device *dev)
{
	unsigned int reg, value;

	for (reg = 0; reg < AW_PID_2032_REG_MAX; reg++)
		if (aw_pid_2032_reg_access[reg] & AW_PID_2032_REG_RD_ACCESS) {
			if (!regmap_read(dev->regmap, reg, &value))
				dev_dbg(dev->dev, "v9 failure reg=%02x value=%04x\n", reg, value);
		}
}

static int aw88263s_v9_start_transaction(struct aw88261 *aw)
{
	struct aw_device *dev = aw->aw_pa;
	int ret;

	if (dev->status == AW88261_DEV_PW_ON)
		return 0;
	ret = aw88263s_v9_update(dev, AW88261_SYSCTRL_REG, BIT(0), 0);
	if (ret)
		return ret;
	usleep_range(2000, 2010);
	ret = aw88263s_v9_pll(dev);
	if (ret) {
		aw88263s_v9_dump(dev);
		aw88263s_v9_update(dev, AW88261_SYSCTRL_REG, BIT(0), BIT(0));
		return ret;
	}
	ret = aw88263s_v9_update(dev, AW88261_SYSCTRL_REG, BIT(1), 0);
	if (ret)
		return ret;
	usleep_range(1000, 1050);
	ret = aw88263s_v9_sysst(dev);
	if (ret) {
		aw88263s_v9_dump(dev);
		aw88263s_v9_tx(aw, false);
		aw88263s_v9_clear_interrupts(dev);
		aw88263s_v9_update(dev, AW88261_SYSCTRL_REG, BIT(1), BIT(1));
		aw88263s_v9_update(dev, AW88261_SYSCTRL_REG, BIT(0), BIT(0));
		return ret == -1 ? -EINVAL : ret;
	}
	ret = aw88263s_v9_tx(aw, true);
	if (ret)
		return ret;
	if (aw->amppd_st) {
		ret = aw88263s_v9_update(dev, AW88261_SYSCTRL_REG, BIT(1), BIT(1));
		if (ret)
			return ret;
	}
	/* PID2032 has no software force-boost, ULS-HMUTE or BOP operation. */
	if (!aw->mute_st) {
		ret = aw88263s_v9_mute(dev, false);
		if (ret)
			return ret;
	}
	ret = aw88263s_v9_clear_interrupts(dev);
	if (ret)
		return ret;
	ret = aw88263s_v9_mask(aw, true);
	if (ret)
		return ret;
	dev->status = AW88261_DEV_PW_ON;
	aw->power_state = AW88263S_RUNNING;
	return 0;
}

static int aw88263s_v9_stop_transaction(struct aw88261 *aw)
{
	struct aw_device *dev = aw->aw_pa;
	int first = 0, ret;

	if (dev->status == AW88261_DEV_PW_OFF)
		return 0;
	dev->status = AW88261_DEV_PW_OFF;
#define V9_STOP(call) do { ret = (call); if (!first) first = ret; } while (0)
	V9_STOP(aw88263s_v9_clear_interrupts(dev));
	V9_STOP(aw88263s_v9_mask(aw, false));
	V9_STOP(aw88263s_v9_mute(dev, true));
	V9_STOP(aw88263s_v9_tx(aw, false));
	usleep_range(1000, 1100);
	V9_STOP(aw88263s_v9_update(dev, AW88261_SYSCTRL_REG, BIT(1), BIT(1)));
	V9_STOP(aw88263s_v9_update(dev, AW88261_SYSCTRL_REG, BIT(0), BIT(0)));
#undef V9_STOP
	aw->power_state = AW88263S_OFF;
	return first;
}

#endif
