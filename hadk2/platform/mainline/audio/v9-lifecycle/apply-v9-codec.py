#!/usr/bin/env python3
"""Apply the PID2032 V9 transaction adapter to the exact AW3 source baseline."""
import argparse
import hashlib
from pathlib import Path
import re
import shutil

p = argparse.ArgumentParser()
p.add_argument('baseline', type=Path)
p.add_argument('output', type=Path)
a = p.parse_args()
here = Path(__file__).resolve().parent
expected = {
    'aw88261.c': '15025ef0d098f610211d1c6d04cbb31e94167a49f6e2c5e726262369fccb6ea3',
    'aw88261.h': '5fc39e7aa5dd0ac59df2bdf76b79811af0280d6d3ae74771ba56e1987929b51f',
    'aw88263s-lifecycle.h': 'db3d70d73430039933fe98a2f0daa884bd5b17a0f4157e05fa25fdb6b6e9ee0d',
}
for name, digest in expected.items():
    if digest:
        assert hashlib.sha256((a.baseline / name).read_bytes()).hexdigest() == digest, name
assert not a.output.exists()
a.output.mkdir(parents=True)
c = (a.baseline / 'aw88261.c').read_text()
h = (a.baseline / 'aw88261.h').read_text()
life = (a.baseline / 'aw88263s-lifecycle.h').read_text()


def replace_once(text, old, new):
    assert text.count(old) == 1, old[:100]
    return text.replace(old, new)


def function(text, name):
    match = re.search(r'^static [^\n]*\b' + name + r'\(', text, re.M)
    assert match, name
    return text[match.start():text.index('\n}', match.start()) + 2]


def replace_function(text, name, body):
    return replace_once(text, function(text, name), body.strip())


c = replace_once(c, '#include <linux/workqueue.h>', '#include <linux/workqueue.h>\n#include <linux/gpio/consumer.h>\n#include <linux/interrupt.h>\n#include <linux/delay.h>')
c = replace_once(c, '\n/*\n * att = 8 units/dB.', '\n#include "aw88263s-v9-registers.h"\n\n/*\n * att = 8 units/dB.')
c = replace_function(c, 'aw88261_marble_attenuation', '''
static unsigned int aw88261_marble_attenuation(struct aw_device *dev, unsigned int att)
{
    /* PID2032 follows its V9 profile/control volume without AW3's extra cap. */
    (void)dev;
    return att;
}''')
old = function(c, 'aw88261_dev_set_volume')
new = old.replace('{\n', '{\n\tif (aw_dev->chip_id == AW88263S_CHIP_ID)\n\t\treturn aw88263s_v9_volume_set(aw_dev, value);\n', 1)
c = replace_once(c, old, new)
old = function(c, 'aw88261_dev_mute')
begin = old.index('\tif (aw_dev->chip_id == AW88263S_CHIP_ID) {')
end = old.index('\n\tif (is_mute) {', begin)
new = old[:begin] + '\tif (aw_dev->chip_id == AW88263S_CHIP_ID)\n\t\treturn aw88263s_v9_mute(aw_dev, is_mute);\n' + old[end:]
c = replace_once(c, old, new)

old = function(c, 'aw88261_dev_reg_update')
new = old
insert = '''
        if (aw_dev->chip_id == AW88263S_CHIP_ID && reg_addr == AW88261_SYSINTM_REG) {
            aw88261->v9_interrupt_mask = reg_val;
            reg_val = AW_V9_SYSINTM_DEFAULT;
        }
        if (aw_dev->chip_id == AW88263S_CHIP_ID && reg_addr == AW88263S_I2SCFG1_REG)
            aw88261->v9_tx_reserved = reg_val & 1;
'''
new = replace_once(new, '\t\tif (reg_addr == AW88261_SYSCTRL_REG) {', insert + '\n\t\tif (reg_addr == AW88261_SYSCTRL_REG) {')
begin = new.index('\t\tif (reg_addr == AW88261_SYSCTRL_REG) {')
end = new.index('\n\t\tif (reg_addr == AW88261_DBGCTRL_REG)', begin)
old_control = new[begin:end]
v9_control = '''
        if (reg_addr == AW88261_SYSCTRL_REG && aw_dev->chip_id == AW88263S_CHIP_ID) {
            aw88261->amppd_st = reg_val & 2;
            ret = regmap_read(aw_dev->regmap, reg_addr, &read_val);
            if (ret) break;
            reg_val = (reg_val & ~2) | (read_val & 2);
            ret = regmap_read(aw_dev->regmap, reg_addr, &read_val);
            if (ret) break;
            reg_val = (reg_val & ~1) | (read_val & 1);
        } else ''' + old_control.lstrip()
new = new[:begin] + v9_control + new[end:]
new = replace_once(new, 'if (reg_addr == AW88261_DBGCTRL_REG)', 'if (reg_addr == AW88261_DBGCTRL_REG && aw_dev->chip_id != AW88263S_CHIP_ID)')
old_mute = '''\t\t\t\t/* Keep the real hardware mute set throughout profile loading. */
\t\t\t\treg_val |= AW88263S_HMUTE_MASK;'''
new_mute = '''                aw88261->mute_st = reg_val & AW88263S_HMUTE_MASK;
                ret = regmap_read(aw_dev->regmap, reg_addr, &read_val);
                if (ret) break;
                reg_val = (reg_val & ~AW88263S_HMUTE_MASK) | (read_val & AW88263S_HMUTE_MASK);'''
new = replace_once(new, old_mute, new_mute)
tail = '''
    if (aw_dev->chip_id == AW88263S_CHIP_ID) {
        ret = aw88263s_v9_volume_get(aw_dev, &read_vol);
        if (ret) return ret;
        vol_desc->init_volume = read_vol;
        vol_desc->ctl_volume = read_vol;
        return aw88263s_v9_volume_set(aw_dev, vol_desc->mute_volume);
    }
'''
new = replace_once(new, '\n\tif (aw_dev->prof_cur != aw_dev->prof_index', tail + '\n\tif (aw_dev->prof_cur != aw_dev->prof_index')
c = replace_once(c, old, new)

life = replace_function(life, 'aw88263s_power_down_locked', '''
static int aw88263s_power_down_locked(struct aw88261 *aw)
{
    int ret = aw88263s_v9_stop_transaction(aw);
    if (READ_ONCE(aw->suspended)) aw->power_state = AW88263S_SUSPENDED;
    if (ret) aw->profile_dirty = true;
    return ret;
}''')
life = replace_function(life, 'aw88263s_prepare_locked', '''
static int aw88263s_prepare_locked(struct aw88261 *aw)
{
    int ret;
    if (READ_ONCE(aw->suspended)) return -EHOSTDOWN;
    if (aw->aw_pa->fw_status != AW88261_DEV_FW_OK) return -EAGAIN;
    ret = aw88263s_v9_stop_transaction(aw);
    if (ret) return ret;
    /* V9 reloads from its start_pa retry loop, not twice in DAPM prepare. */
    aw->power_state = AW88263S_PREPARED;
    aw->generation++;
    aw->start_attempts = 0;
    return 0;
}''')
life = replace_function(life, 'aw88263s_start_locked', '''
static int aw88263s_start_locked(struct aw88261 *aw)
{
    int ret = -EIO, attempt;
    if (!aw88263s_start_requested(aw)) return -ECANCELED;
    if (aw->aw_pa->status == AW88261_DEV_PW_ON) return 0;
    for (attempt = 0; attempt < AW_V9_START_RETRIES; attempt++) {
        if (!aw88263s_start_requested(aw)) return -ECANCELED;
        aw->start_attempts++;
        ret = aw88261_reg_update(aw, aw->phase_sync);
        if (ret) continue;
        ret = aw88263s_v9_start_transaction(aw);
        if (!ret) {
            aw->profile_dirty = false;
            dev_info(aw->aw_pa->dev,
                "marble_v9_start=ready|generation=%u|attempts=%u|mask=%04x|profile_volume=%u\\n",
                aw->generation, aw->start_attempts, aw->v9_interrupt_mask,
                aw->aw_pa->volume_desc.init_volume);
            return 0;
        }
    }
    return ret;
}''')
life = replace_function(life, 'aw88263s_start_work', '''
static void aw88263s_start_work(struct aw88261 *aw)
{
    int ret;
    mutex_lock(&aw->lock);
    if (!aw88263s_start_requested(aw)) {
        aw88263s_power_down_locked(aw);
    } else {
        ret = aw88263s_start_locked(aw);
        if (ret) {
            aw88263s_power_down_locked(aw);
            aw->profile_dirty = true;
            aw->power_state = AW88263S_FAULT;
            dev_err(aw->aw_pa->dev, "V9 start failed: %d\\n", ret);
        }
    }
    mutex_unlock(&aw->lock);
}''')
life = replace_function(life, 'aw88263s_start_sync', '''
static int aw88263s_start_sync(struct aw88261 *aw)
{
    int ret;
    WRITE_ONCE(aw->playback_triggered, true);
    cancel_delayed_work_sync(&aw->start_work);
    mutex_lock(&aw->lock);
    ret = aw88263s_start_requested(aw) ? aw88263s_start_locked(aw) : 0;
    if (ret) {
        aw88263s_power_down_locked(aw);
        aw->profile_dirty = true;
        aw->power_state = AW88263S_FAULT;
    }
    mutex_unlock(&aw->lock);
    return ret;
}''')
stop_sync = '''
static int aw88263s_stop_sync(struct aw88261 *aw)
{
    int ret;
    WRITE_ONCE(aw->playback_triggered, false);
    cancel_delayed_work_sync(&aw->start_work);
    mutex_lock(&aw->lock);
    ret = aw88263s_power_down_locked(aw);
    mutex_unlock(&aw->lock);
    return ret;
}
'''
life = replace_once(life, '\nstatic int aw88263s_component_suspend', stop_sync + '\nstatic int aw88263s_component_suspend')
life = replace_once(life, '\t\tvolume->ctl_volume = value;', '\t\tvolume->ctl_volume = value;\n\t\tvolume->init_volume = value;')
life = life.replace('queue_delayed_work(system_dfl_wq,', 'queue_delayed_work(aw->v9_work_queue,')
life = life.replace('mod_delayed_work(system_dfl_wq,', 'mod_delayed_work(aw->v9_work_queue,')

c = replace_once(c, '#include "aw88263s-lifecycle.h"', '#include "aw88263s-lifecycle.h"\n#include "aw88263s-v9-gpio.h"')
c = c.replace('mod_delayed_work(system_dfl_wq, &aw88261->start_work, 0);',
              'mod_delayed_work(aw88261->v9_work_queue, &aw88261->start_work, 0);')
old_probe = function(c, 'aw88261_codec_probe')
new_probe = replace_once(old_probe, '\tret = aw88261_request_firmware_file(aw88261);', '''
    if (aw88261->aw_pa->chip_id == AW88263S_CHIP_ID) {
        ret = aw88263s_v9_create_queue(aw88261, aw88261->aw_pa->dev);
        if (ret) return ret;
    }
\n\tret = aw88261_request_firmware_file(aw88261);''')
c = replace_once(c, old_probe, new_probe)
old = function(c, 'aw88261_trigger')
new = replace_once(old, '\treturn aw88263s_trigger(aw, cmd);', '''
    if ((cmd == SNDRV_PCM_TRIGGER_STOP || cmd == SNDRV_PCM_TRIGGER_SUSPEND) &&
        substream->pcm->nonatomic && aw88263s_sync_media_start(substream))
        return aw88263s_stop_sync(aw);
    return aw88263s_trigger(aw, cmd);''')
c = replace_once(c, old, new)

old = function(c, 'aw88261_dev_init')
new = replace_once(old, '\n\taw88261_dev_clear_int_status(aw_dev);', '''
    if (aw_dev->chip_id == AW88263S_CHIP_ID) {
        aw_dev->status = AW88261_DEV_PW_ON;
        return aw88263s_v9_stop_transaction(aw88261);
    }
\n\taw88261_dev_clear_int_status(aw_dev);''')
c = replace_once(c, old, new)
c = replace_once(c, '\taw88261->profile_dirty = true;\n\n\t/* set defaults */', '\taw88261->profile_dirty = true;\n\taw88261->v9_interrupt_mask = 0xffff;\n\n\t/* set defaults */')
c = replace_once(c, '\ti2c_set_clientdata(i2c, aw88261);', '''
    ret = devm_delayed_work_autocancel(&i2c->dev, &aw88261->v9_irq_work,
                                     aw88263s_v9_interrupt_work);
    if (ret) return ret;
\n\ti2c_set_clientdata(i2c, aw88261);''')
c = replace_once(c, '\t/* aw pa init */\n', '''
    ret = aw88263s_v9_reset_probe(aw88261, &i2c->dev);
    if (ret) return ret;
\n\t/* aw pa init */\n''')
c = replace_once(c, '\tret = devm_snd_soc_register_component(&i2c->dev,', '''
    ret = aw88263s_v9_request_irq(aw88261, &i2c->dev);
    if (ret) return ret;
\n\tret = devm_snd_soc_register_component(&i2c->dev,''')
# No fake dvdd vote is introduced by the V9 resource profile.
c = replace_once(c, '\tret = devm_regulator_get_enable(&i2c->dev, "dvdd");\n\tif (ret)\n\t\treturn dev_err_probe(&i2c->dev, ret, "Failed to enable dvdd supply\\n");', '''
    if (!of_property_read_bool(i2c->dev.of_node, "awinic,v9-resources")) {
        ret = devm_regulator_get_enable(&i2c->dev, "dvdd");
        if (ret) return dev_err_probe(&i2c->dev, ret, "Failed to enable dvdd supply\\n");
    }''')
for name in ['aw88261_component_remove', 'aw88261_i2c_shutdown']:
    old = function(c, name)
    new = old.replace('\t\taw88263s_quiesce(aw, true);', '\t{\n\t\taw88263s_v9_irq_quiesce(aw);\n\t\taw88263s_quiesce(aw, true);\n\t}')
    assert new != old
    c = replace_once(c, old, new)
c = replace_once(c, '\tif (ret)\n\t\tdev_err(&i2c->dev, "failed to register aw88261: %d", ret);\n\n\treturn ret;', '''
    if (ret) return ret;
    if (aw88261->aw_pa->chip_id == AW88263S_CHIP_ID)
        return devm_device_add_group(&i2c->dev, &aw88263s_v9_attribute_group);
    return 0;''')
c = replace_once(c, 'MODULE_VERSION("r56.aw88263s3");', 'MODULE_VERSION("r56.aw88263s4-v9");')
h = replace_once(h, '\tstruct gpio_desc *reset_gpio;', '''
    struct delayed_work v9_irq_work;
    struct workqueue_struct *v9_work_queue;
    struct gpio_desc *v9_irq_gpio;
    int v9_irq;
    bool v9_irq_registered, v9_irq_disabled, v9_hardware_reset;
    unsigned int v9_interrupt_mask, v9_tx_reserved;
    unsigned int v9_irq_handled, v9_irq_worker_runs;
\tstruct gpio_desc *reset_gpio;''')
(a.output / 'aw88261.c').write_text(c)
(a.output / 'aw88261.h').write_text(h)
(a.output / 'aw88263s-lifecycle.h').write_text(life)
for name in ['aw88263s-v9-registers.h', 'aw88263s-v9-pid2032.h', 'aw88263s-v9-gpio.h']:
    shutil.copyfile(here / name, a.output / name)
print('V9_codec_source=prepared|version=r56.aw88263s4-v9|hardware_tests=not-run')
