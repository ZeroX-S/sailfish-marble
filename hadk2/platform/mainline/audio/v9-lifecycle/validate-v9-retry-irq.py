#!/usr/bin/env python3
"""Exercise literal V9/candidate outer retries and the actually enabled IRQ branch."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

p = argparse.ArgumentParser()
p.add_argument('vendor_reference', type=Path)
p.add_argument('vendor_main', type=Path)
p.add_argument('transaction_fixture', type=Path)
p.add_argument('candidate', type=Path)
p.add_argument('output', type=Path)
p.add_argument('--cc', default='cc')
a = p.parse_args()
v = (a.vendor_reference / 'src/aw882xx_device.c').read_text()
main = a.vendor_main.read_text()
c = (a.candidate / 'aw88261.c').read_text()
life = (a.candidate / 'aw88263s-lifecycle.h').read_text()
gpio = (a.candidate / 'aw88263s-v9-gpio.h').read_text()


def function(text, name):
    match = re.search(r'^(?:static )?[^\n;]+\b' + name + r'\([^;]+?\s*\{', text, re.M)
    assert match, name
    return text[match.start():text.index('\n}', match.end()) + 2]


def once(text, old, new):
    assert text.count(old) == 1, old[:100]
    return text.replace(old, new)


vendor = (a.transaction_fixture / 'V9-literal-transactions.c').read_text().split('\nint main(void)')[0]
candidate = (a.transaction_fixture / 'candidate-literal-transactions.c').read_text().split('\nint main(void)')[0]
shared = r'''
#include <stddef.h>
#define READ_ONCE(x) (x)
#define WRITE_ONCE(x,value) ((x)=(value))
#define IS_ENABLED(x) 0
#define AW_START_RETRIES 5
#define AW_DEV_FW_OK 1
#define AW882XX_DC_DELAY_TIME 1000
#define AW882XX_SOFT_RESET_REG 0
#define AW882XX_SOFT_RESET_VALUE 0x55aa
#define IRQ_HANDLED 1
#define aw_pr_err(...) ((void)0)
typedef int irqreturn_t;
struct work_struct {int placeholder;};
struct delayed_work {struct work_struct work;};
#define container_of(ptr,type,member) ((type *)((char *)(ptr)-offsetof(type,member)))
static struct delayed_work *queued;
static void *system_dfl_wq=(void *)1;
static unsigned long msecs_to_jiffies(unsigned v) {return v;}
static bool queue_delayed_work(void *q,struct delayed_work *work,unsigned long delay) {
 assert(q&&delay==0);queued=work;return true;
}
static void mutex_lock(int *lock) {assert(*lock==0);*lock=1;}
static void mutex_unlock(int *lock) {assert(*lock==1);*lock=0;}
'''
vendor = vendor.replace('struct operation {', shared + '\nstruct operation {', 1)
candidate = candidate.replace('struct operation {', shared + '\nstruct operation {', 1)
vendor = once(vendor, 'struct aw882xx {struct regmap *bus;void *dev;};', '''struct aw882xx {
 struct regmap *bus;void *dev,*work_queue;struct aw_device *aw_pa;
 int fw_status;bool allow_pw,dc_flag,phase_sync;struct delayed_work dc_work,interrupt_work;
};''')
vendor = once(vendor, 'int bstcfg_enable,set_prof,efuse_check,monitor_start;', 'int bstcfg_enable,set_prof,cur_prof,efuse_check,monitor_start;')
vendor = once(vendor, 'struct aw_device {\n', 'struct aw_soft_rst {int reg,reg_value;};\nstruct aw_device {\n struct aw_soft_rst soft_rst;\n')
setup = function(vendor, 'setup_vendor')
vendor = once(vendor, setup, setup[:-2] + '\n aw_pa->soft_rst=(struct aw_soft_rst){AW882XX_SOFT_RESET_REG,AW882XX_SOFT_RESET_VALUE};\n}')
vendor += '\n' + function(v, 'aw_dev_soft_reset') + '\n' + function(v, 'aw882xx_dev_reg_update')
vendor += '\n' + function(main, 'aw882xx_start_pa')
active_irq = main[main.index('#else\nstatic void aw882xx_interrupt_work'):]
vendor += '\n' + function(active_irq, 'aw882xx_interrupt_work') + '\n' + function(main, 'aw882xx_irq')
vendor += r'''
int main(void) {
 for(unsigned index=0;index<6;index++) {
  for(unsigned failure=0;failure<2;failure++) {
   struct aw_device d;struct aw882xx chip;
   initial(index>=3,0);setup_vendor(&d,&chip);selected=(struct aw_sec_data_desc){profiles[index],sizeof profile_0};
   chip.aw_pa=&d;chip.fw_status=AW_DEV_FW_OK;chip.allow_pw=true;chip.phase_sync=true;
   if(failure)bus.words[1]=0;
   aw882xx_start_pa(&chip);
   unsigned resets=0;for(unsigned n=0;n<bus.count;n++)if(bus.ops[n].kind==2&&bus.ops[n].reg==0&&bus.ops[n].value==0x55aa)resets++;
   assert(resets==(failure?5U:1U));assert(d.status==(failure?0:1));
   output(index,10+failure,d.status,0,resets);
  }
  struct aw_device d;struct aw882xx chip;
  initial(index>=3,0);setup_vendor(&d,&chip);selected=(struct aw_sec_data_desc){profiles[index],sizeof profile_0};
  assert(aw_dev_reg_fw_update(&d)==0);chip.aw_pa=&d;chip.work_queue=&chip;
  unsigned split=bus.count;bus.words[2]=0x4395;queued=NULL;
  assert(aw882xx_irq(7,&chip)==IRQ_HANDLED&&queued==&chip.interrupt_work);
  assert(bus.words[3]==0xefbf);
  aw882xx_interrupt_work(&chip.interrupt_work.work);
  assert(bus.words[3]==0xffff);
  output(index,20,0,0,split);
 }
 return 0;
}
'''

candidate = once(candidate, 'unsigned amppd_st,mute_st,v9_interrupt_mask,v9_tx_reserved;', '''unsigned amppd_st,mute_st,v9_interrupt_mask,v9_tx_reserved;
 bool playback_active,playback_triggered,stream_muted,suspended,phase_sync,profile_dirty;
 unsigned start_attempts,generation,v9_irq_handled,v9_irq_worker_runs;int lock;struct delayed_work v9_irq_work;void *v9_work_queue;''')
candidate += r'''
static unsigned selected_profile;
static int aw88261_dev_fw_update(struct aw88261 *aw) {
 return aw88261_dev_reg_update(aw,(unsigned char *)profiles[selected_profile],sizeof profile_0);
}
'''
candidate += '\n' + function(c, 'aw88261_reg_update')
candidate += '\n' + function(life, 'aw88263s_start_requested') + '\n' + function(life, 'aw88263s_start_locked')
candidate += '\n' + function(gpio, 'aw88263s_v9_interrupt_work') + '\n' + function(gpio, 'aw88263s_v9_irq')
candidate += r'''
int main(void) {
 const char *names[]={"Music","Receiver","Voice"};struct aw_prof_desc desc[]={{0},{1},{2}};
 for(unsigned index=0;index<6;index++) {
  for(unsigned failure=0;failure<2;failure++) {
   initial(index>=3,0);selected_profile=index;
   struct aw_device d={.regmap=&bus,.chip_id=0x2032,.prof_index=(int)(index%3),.prof_cur=(int)(index%3),.volume_desc={60,0,720},.prof_info={3,names,desc}};
   struct aw88261 chip={.aw_pa=&d,.regmap=&bus,.keep_fw_i2s=true,.playback_active=true,.playback_triggered=true,.phase_sync=true};
   if(failure)bus.words[1]=0;
   int ret=aw88263s_start_locked(&chip);
   unsigned resets=0;for(unsigned n=0;n<bus.count;n++)if(bus.ops[n].kind==2&&bus.ops[n].reg==0&&bus.ops[n].value==0x55aa)resets++;
   assert(resets==(failure?5U:1U));assert(d.status==(failure?0:1));assert((ret==0)==!failure);
   assert(chip.start_attempts==resets);
   output(index,10+failure,d.status,0,resets);
  }
  initial(index>=3,0);
  struct aw_device d={.regmap=&bus,.chip_id=0x2032,.prof_index=(int)(index%3),.prof_cur=(int)(index%3),.volume_desc={60,0,720},.prof_info={3,names,desc}};
  struct aw88261 chip={.aw_pa=&d,.regmap=&bus,.keep_fw_i2s=true};
  assert(aw88261_dev_reg_update(&chip,(unsigned char *)profiles[index],sizeof profile_0)==0);
  unsigned split=bus.count;bus.words[2]=0x4395;queued=NULL;chip.v9_work_queue=&chip;
  assert(aw88263s_v9_irq(7,&chip)==IRQ_HANDLED&&queued==&chip.v9_irq_work);
  assert(bus.words[3]==0xefbf);
  aw88263s_v9_interrupt_work(&chip.v9_irq_work.work);
  assert(chip.v9_irq_handled==1&&chip.v9_irq_worker_runs==1);
  assert(bus.words[3]==0xffff);
  output(index,20,0,0,split);
 }
 return 0;
}
'''

a.output.mkdir(parents=True, exist_ok=True)
results = {}
with tempfile.TemporaryDirectory(prefix='marble-v9-retry-irq.') as temporary:
    temporary = Path(temporary)
    for name, unit in [('V9', vendor), ('candidate', candidate)]:
        (a.output / (name + '-literal-retry-irq.c')).write_text(unit)
        path = temporary / (name + '.c')
        path.write_text(unit)
        binary = temporary / name
        subprocess.run([a.cc, '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror',
                        '-Wno-unused-function', '-Wno-unused-variable', '-Wno-unused-parameter', '-fsanitize=address,undefined',
                        '-fno-omit-frame-pointer', '-I', str(a.candidate), str(path), '-o', str(binary)], check=True)
        run = subprocess.run([str(binary)], capture_output=True, text=True, check=True)
        (a.output / (name + '-retry-irq.jsonl')).write_text(run.stdout)
        results[name] = [json.loads(line) for line in run.stdout.splitlines()]
assert len(results['V9']) == len(results['candidate']) == 18
different = []
for old, new in zip(results['V9'], results['candidate']):
    if old != new:
        mismatch = next((i for i, pair in enumerate(zip(old['ops'], new['ops'])) if pair[0] != pair[1]), None)
        different.append({'profile': old['profile'], 'scenario': old['scenario'],
                          'old_ops': len(old['ops']), 'new_ops': len(new['ops']), 'first_difference': mismatch,
                          'old_op': old['ops'][mismatch] if mismatch is not None else None,
                          'new_op': new['ops'][mismatch] if mismatch is not None else None})
(a.output / 'differences.json').write_text(json.dumps(different, indent=2) + '\n')
assert not different, different
result = {'state': 'pass', 'groups': 18, 'profiles': 6,
          'compared': 'literal five-attempt start_pa outer loop and actual enabled IRQ thread/deferred work; all register reads/writes/delays and final words',
          'IRQ_recovery': 'reference #if0 reset/restart excluded; exact active read/log/mask branch compared',
          'limits': 'Memory I2C/workqueue seams; no real interrupt edge or electrical simulation.',
          'source_pins': {str(path.resolve()): hashlib.sha256(path.read_bytes()).hexdigest()
                          for path in [Path(__file__), a.vendor_main, a.vendor_reference / 'src/aw882xx_device.c',
                                       a.candidate / 'aw88261.c', a.candidate / 'aw88263s-lifecycle.h',
                                       a.candidate / 'aw88263s-v9-gpio.h']}}
(a.output / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
print('V9_retry_IRQ=ready|groups=18|real_profiles=6|five_attempts=equal|active_IRQ_transactions=equal|phone_access=0')
