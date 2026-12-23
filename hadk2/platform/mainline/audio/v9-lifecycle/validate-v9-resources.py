#!/usr/bin/env python3
"""Compare literal reset/IRQ resource routines with explicit GPIO/devm seams."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

p = argparse.ArgumentParser()
p.add_argument('vendor_main', type=Path)
p.add_argument('candidate', type=Path)
p.add_argument('output', type=Path)
p.add_argument('--cc', default='cc')
a = p.parse_args()
v = a.vendor_main.read_text()
g = (a.candidate / 'aw88263s-v9-gpio.h').read_text()


def function(text, name):
    match = re.search(r'^(?:static )?[^\n;]+\b' + name + r'\([^;]+?\n\{', text, re.M)
    assert match, name
    return text[match.start():text.index('\n}', match.end()) + 2]


model = r'''
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#define EPROBE_DEFER 517
#define GPIOF_OUT_INIT_LOW 0
#define GPIOF_DIR_IN 1
#define GPIOD_OUT_LOW 3
#define GPIOD_IN 1
#define IRQF_TRIGGER_FALLING 2
#define IRQF_ONESHOT 0x2000
#define IRQ_HANDLED 1
#define AW88263S_CHIP_ID 0x2032
#define aw_dev_info(...) ((void)0)
#define aw_dev_err(...) ((void)0)
#define dev_info(...) ((void)0)
#define dev_err_probe(d,r,...) ((void)(d),(r))
#define ERR_PTR(r) ((void *)(intptr_t)(r))
#define IS_ERR(p) ((intptr_t)(p)<0 && (intptr_t)(p)>-4096)
#define PTR_ERR(p) ((int)(intptr_t)(p))
typedef int irqreturn_t;
struct device {bool paired;void *of_node;};
struct gpio_desc {int line;};
struct delayed_work {int pending;};
struct aw_device {int chip_id;unsigned channel;};
struct aw882xx {struct device *dev;int reset_gpio,irq_gpio,spksw_gpio;};
struct aw88261 {
 struct gpio_desc *reset_gpio,*v9_irq_gpio;struct aw_device *aw_pa;
 int v9_irq;bool v9_hardware_reset,v9_irq_registered,v9_irq_disabled;
 struct delayed_work v9_irq_work;
};
struct event {unsigned kind,line,arg;};
static struct event events[64];static unsigned count,groups;
static struct gpio_desc reset_desc,irq_desc;
static int fail_line=-1,fail_request=0;static bool marble=true,missing_reset,missing_irq;
static void record(unsigned kind,unsigned line,unsigned arg) {
 /* GPIO52 remains owned by the existing mainline receiver helper. Compare
  * reset1/120 and IRQ88/63, not a second request for that switch. */
 if(line==52 && kind==1)return;
 assert(count<64);events[count++]=(struct event){kind,line,arg};
}
static bool gpio_is_valid(int number) {return number>=0;}
static int devm_gpio_request_one(struct device *dev,int line,unsigned flags,const char *label) {
 (void)dev;assert(label);if(line==fail_line)return -EPROBE_DEFER;
 record(1,line,flags==GPIOF_DIR_IN?1:0);return 0;
}
static void gpio_set_value_cansleep(int line,int value) {record(2,line,value);}
static void mdelay(unsigned value) {record(3,0,value);}
static int gpio_to_irq(int line) {return line+1000;}
static irqreturn_t aw882xx_irq(int irq,void *data) {(void)irq;(void)data;return 1;}
static irqreturn_t aw88263s_v9_irq(int irq,void *data) {(void)irq;(void)data;return 1;}
static int devm_request_threaded_irq(struct device *dev,int irq,void *primary,
 irqreturn_t (*thread)(int,void *),unsigned flags,const char *name,void *data) {
 (void)dev;assert(!primary&&thread&&name&&data&&flags==(IRQF_TRIGGER_FALLING|IRQF_ONESHOT));
 if(fail_request)return fail_request;
 record(4,irq-1000,flags);
 return 0;
}
static bool of_machine_is_compatible(const char *name) {assert(!strcmp(name,"xiaomi,marble"));return marble;}
static struct gpio_desc *devm_gpiod_get_optional(struct device *dev,const char *name,int flags) {
 (void)dev;
 struct gpio_desc *desc;
 if(!strcmp(name,"reset")) {assert(flags==GPIOD_OUT_LOW);if(missing_reset)return NULL;desc=&reset_desc;}
 else {assert(!strcmp(name,"irq")&&flags==GPIOD_IN);if(missing_irq)return NULL;desc=&irq_desc;}
 if(desc->line==fail_line)return ERR_PTR(-EPROBE_DEFER);
 record(1,desc->line,flags==GPIOD_IN?1:0);return desc;
}
static void gpiod_set_value_cansleep(struct gpio_desc *desc,int value) {assert(desc);record(2,desc->line,value);}
static int gpiod_to_irq(struct gpio_desc *desc) {assert(desc);return desc->line+1000;}
static bool of_property_read_bool(void *node,const char *key) {
 assert(!strcmp(key,"awinic,v9-resources"));return ((struct device *)node)->paired;
}
static void disable_irq(int irq) {record(5,irq-1000,0);}
static void cancel_delayed_work_sync(struct delayed_work *work) {(void)work;record(6,0,0);}
VENDOR_ROUTINES
TARGET_ROUTINES

static void reset_model(unsigned channel) {
 count=0;fail_line=-1;fail_request=0;marble=true;missing_reset=missing_irq=false;
 reset_desc=(struct gpio_desc){channel?120:1};irq_desc=(struct gpio_desc){channel?63:88};
}
int main(void) {
 struct event expected[64];unsigned expected_count;
 for(unsigned channel=0;channel<2;channel++) {
  struct device dev={.paired=true};dev.of_node=&dev;
  struct aw_device awdev={AW88263S_CHIP_ID,channel};
  struct aw882xx old={&dev,channel?120:1,channel?63:88,channel?-1:52};
  struct aw88261 target={.aw_pa=&awdev};
  reset_model(channel);
  assert(aw882xx_gpio_request(&old)==0&&aw882xx_hw_reset(&old)==0&&aw882xx_interrupt_init(&old)==0);
  expected_count=count;memcpy(expected,events,count*sizeof *events);
  reset_model(channel);
  assert(aw88263s_v9_reset_probe(&target,&dev)==0&&aw88263s_v9_request_irq(&target,&dev)==0);
  assert(target.v9_hardware_reset&&target.v9_irq_registered);
  assert(count==expected_count&&!memcmp(expected,events,count*sizeof *events));groups++;
  /* Teardown drains the IRQ worker, with only one disable even if repeated. */
  unsigned before=count;aw88263s_v9_irq_quiesce(&target);aw88263s_v9_irq_quiesce(&target);
  assert(events[before].kind==5&&events[before+1].kind==6&&events[before+2].kind==6);groups++;
  reset_model(channel);target=(struct aw88261){.aw_pa=&awdev};fail_line=reset_desc.line;
  assert(aw88263s_v9_reset_probe(&target,&dev)==-EPROBE_DEFER&&count==0);groups++;
  reset_model(channel);target=(struct aw88261){.aw_pa=&awdev};fail_line=irq_desc.line;
  assert(aw88263s_v9_reset_probe(&target,&dev)==-EPROBE_DEFER&&count==1&&events[0].kind==1);groups++;
  reset_model(channel);target=(struct aw88261){.aw_pa=&awdev};fail_request=-EBUSY;
  assert(aw88263s_v9_reset_probe(&target,&dev)==0);
  assert(aw88263s_v9_request_irq(&target,&dev)==-EBUSY&&!target.v9_irq_registered);groups++;
  reset_model(channel);target=(struct aw88261){.aw_pa=&awdev};missing_reset=true;
  assert(aw88263s_v9_reset_probe(&target,&dev)==0);
  assert(aw88263s_v9_request_irq(&target,&dev)==-ENODEV);groups++;
  reset_model(channel);target=(struct aw88261){.aw_pa=&awdev};missing_irq=true;
  assert(aw88263s_v9_reset_probe(&target,&dev)==0);
  assert(aw88263s_v9_request_irq(&target,&dev)==-ENODEV);groups++;
 }
 reset_model(0);marble=false;struct device dev={0};dev.of_node=&dev;
 struct aw_device d={AW88263S_CHIP_ID,0};struct aw88261 target={.aw_pa=&d};
 assert(aw88263s_v9_reset_probe(&target,&dev)==0&&aw88263s_v9_request_irq(&target,&dev)==0&&count==0);groups++;
 reset_model(0);missing_reset=missing_irq=true;target=(struct aw88261){.aw_pa=&d};
 assert(aw88263s_v9_reset_probe(&target,&dev)==0&&aw88263s_v9_request_irq(&target,&dev)==0&&count==0);groups++;
 printf("V9_resource_transactions=ready|groups=%u|GPIO1_120_reset_low1_high2=equal|IRQ88_63_falling_oneshot=equal|deferred_probe_and_teardown=pass|physical_GPIO_access=0\n",groups);
 return 0;
}
'''
vendor = '\n'.join(function(v, name) for name in ['aw882xx_gpio_request', 'aw882xx_hw_reset', 'aw882xx_interrupt_init'])
target = '\n'.join(function(g, name) for name in ['aw88263s_v9_reset_probe', 'aw88263s_v9_request_irq', 'aw88263s_v9_irq_quiesce'])
model = model.replace('VENDOR_ROUTINES', vendor).replace('TARGET_ROUTINES', target)
a.output.mkdir(parents=True, exist_ok=True)
(a.output / 'literal-resource-fixture.c').write_text(model)
with tempfile.TemporaryDirectory(prefix='marble-v9-resource-test.') as temporary:
    source = Path(temporary) / 'test.c'
    source.write_text(model)
    binary = Path(temporary) / 'test'
    subprocess.run([a.cc, '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror',
                    '-Wno-unused-function', '-fsanitize=address,undefined', '-fno-omit-frame-pointer',
                    str(source), '-o', str(binary)], check=True)
    run = subprocess.run([str(binary)], capture_output=True, text=True, check=True)
    (a.output / 'result.log').write_text(run.stdout)
    print(run.stdout, end='')
result = {'groups': 16, 'state': 'pass',
          'compared': 'literal GPIO request semantics, probe reset transitions/delays, falling-edge oneshot IRQ requests, paired-resource failures and idempotent IRQ teardown',
          'limits': 'GPIO/devm seams; physical timing/electrical edges are not simulated. GPIO52 remains under the existing receiver owner.',
          'source_pins': {str(path.resolve()): hashlib.sha256(path.read_bytes()).hexdigest()
                          for path in [Path(__file__), a.vendor_main, a.candidate / 'aw88263s-v9-gpio.h']}}
(a.output / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
