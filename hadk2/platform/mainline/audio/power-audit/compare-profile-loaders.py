#!/usr/bin/env python3
"""Replay six real ACF register sequences through literal V9/current loaders.

This models register transactions, not rails, I2C timing or acoustic output.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('vendor_reference', type=Path)
p.add_argument('current_source', type=Path)
p.add_argument('current_header', type=Path)
p.add_argument('profiles', type=Path)
p.add_argument('output', type=Path)
p.add_argument('--cc', default='cc')
a = p.parse_args()
v = (a.vendor_reference / 'src/aw882xx_device.c').read_text()
vi = (a.vendor_reference / 'src/aw882xx_init.c').read_text()
vh = (a.vendor_reference / 'inc/aw882xx_device.h').read_text()
vr = (a.vendor_reference / 'inc/aw882xx_pid_2032_reg.h').read_text()
c = a.current_source.read_text()
ch = a.current_header.read_text().split('struct aw88261 {', 1)[0] + '\n#endif\n'


def function(text, name):
    match = re.search(r'^(?:static )?[^\n;]+\b' + re.escape(name) + r'\([^;]+?\n\{', text, re.M)
    assert match, name
    return text[match.start():text.index('\n}', match.end()) + 2]


def structure(name):
    begin = vh.index('struct ' + name + ' {')
    return vh[begin:vh.index('\n};', begin) + 3]


data = json.loads(a.profiles.read_text())
profiles = [row for row in data['v9'] if row.get('registers')]
current = {(row['device'], row['profile']): row for row in data['current']}
assert len(profiles) == 6
for row in profiles:
    assert row['registers'] == current[(row['device'], row['profile'])]['registers']

arrays = []
for index, row in enumerate(profiles):
    words = [int(value, 16) for pair in row['registers'] for value in pair]
    assert len(words) == 88 and max(words[::2]) < 128
    arrays.append('static uint16_t profile_%u[] = {%s};' % (index, ','.join(map(str, words))))
array_text = '\n'.join(arrays)
profile_pointers = 'static uint16_t *profiles[] = {' + ','.join('profile_' + str(i) for i in range(6)) + '};\n'

common = r'''
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
typedef uint32_t u32;
typedef uint16_t u16;
typedef uint8_t u8;
#define BIT(n) (1U << (n))
#define GENMASK(h,l) ((~0U >> (31-(h))) & (~0U << (l)))
#define min(a,b) ((a)<(b)?(a):(b))
#define max(a,b) ((a)>(b)?(a):(b))
#define dev_err(...) ((void)0)
#define dev_dbg(...) ((void)0)
#define aw_dev_err(...) ((void)0)
#define aw_dev_dbg(...) ((void)0)
#define aw_dev_info(...) ((void)0)
struct operation {unsigned reg,value;};
struct regmap {unsigned words[128],writes[128];struct operation ops[512];unsigned count;};
static struct regmap bus;
static int regmap_read(struct regmap *m,unsigned r,unsigned *value) {
 assert(r<128);*value=m->words[r];return 0;
}
static int regmap_write(struct regmap *m,unsigned r,unsigned value) {
 assert(r<128 && m->count<512);value&=65535;
 m->words[r]=value;m->writes[r]++;m->ops[m->count++]=(struct operation){r,value};return 0;
}
static int regmap_update_bits(struct regmap *m,unsigned r,unsigned mask,unsigned value) {
 unsigned old;int ret=regmap_read(m,r,&old);if(ret)return ret;
 return regmap_write(m,r,(old&~mask)|(value&mask));
}
static void initial(unsigned device) {
 memset(&bus,0,sizeof bus);bus.words[0]=0x2032;bus.words[4]=0x4003;bus.words[5]=0xf039;
 bus.words[0x7a]=device ? 0x4025 : 0x402b;
 bus.words[0x78]=device ? 0xc3fe : 0xc01a;
}
static void output(unsigned index,unsigned init_volume) {
 printf("{\"case\":%u,\"init_volume\":%u,\"words\":[",index,init_volume);
 for(unsigned n=0;n<128;n++)printf("%s%u",n?",":"",bus.words[n]);
 printf("],\"writes\":[");
 for(unsigned n=0;n<bus.count;n++)printf("%s[%u,%u]",n?",":"",bus.ops[n].reg,bus.ops[n].value);
 puts("]}");
}
'''

vendor_structs = '\n'.join(structure(name) for name in [
    'aw_int_desc', 'aw_work_mode', 'aw_pwd_desc', 'aw_amppd_desc', 'aw_vcalb_desc',
    'aw_mute_desc', 'aw_txen_desc', 'aw_profctrl_desc', 'aw_bstctrl_desc', 'aw_volume_desc'])
vendor_types = r'''
#define AW_REG_NONE 255
#define AW_PROFILE_DATA_TYPE_REG 4
#define AW_CALI_MODE_NONE 0
#define AW_EF_OR_CHECK 1
#define AW_EF_AND_CHECK 0
#define AW_BSTCFG_DISABLE 0
struct aw_efcheck_desc {unsigned reg,mask,or_val;};
struct aw_cali_desc {int mode;};
struct aw_sec_data_desc {void *data;unsigned len;};
struct aw_device;
struct aw882xx {struct regmap *bus;void *dev;};
struct aw_operations {
 int (*aw_i2c_read)(struct aw_device *,unsigned char,unsigned *);
 int (*aw_i2c_write)(struct aw_device *,unsigned char,unsigned);
 int (*aw_get_volume)(struct aw_device *,unsigned *);
 int (*aw_set_volume)(struct aw_device *,unsigned);
};
struct aw_device {
 struct aw_int_desc int_desc;struct aw_work_mode work_mode;
 struct aw_pwd_desc pwd_desc;struct aw_amppd_desc amppd_desc;
 struct aw_mute_desc mute_desc;struct aw_txen_desc txen_desc;
 struct aw_vcalb_desc vcalb_desc;struct aw_profctrl_desc profctrl_desc;
 struct aw_bstctrl_desc bstctrl_desc;struct aw_volume_desc volume_desc;
 struct aw_cali_desc cali_desc;struct aw_efcheck_desc efcheck_desc;
 struct aw_operations ops;void *private_data,*dev;
 int bstcfg_enable,set_prof,efuse_check,monitor_start;
 unsigned amppd_st,mute_st;
};
static struct aw_sec_data_desc selected;
static int aw882xx_i2c_read(struct aw882xx *aw,unsigned r,unsigned *value) {return regmap_read(aw->bus,r,value);}
static int aw882xx_i2c_write(struct aw882xx *aw,unsigned r,unsigned value) {return regmap_write(aw->bus,r,value);}
static int read_bus(struct aw_device *d,unsigned char r,unsigned *v) {return aw882xx_i2c_read(d->private_data,r,v);}
static int write_bus(struct aw_device *d,unsigned char r,unsigned v) {return aw882xx_i2c_write(d->private_data,r,v);}
static char *aw882xx_dev_get_prof_name(struct aw_device *d,unsigned index) {(void)d;(void)index;return "real-profile-fixture";}
static struct aw_sec_data_desc *aw882xx_dev_get_prof_data(struct aw_device *d,unsigned index,unsigned type) {
 (void)d;(void)index;assert(type==4);return &selected;
}
/* The real function has no transaction at its default g_spin_mode=0.
 * User overrides are outside this fixture and remain unqualified. */
static void aw882xx_spin_set_record_val(struct aw_device *d) {(void)d;}
'''
volume_functions = '\n'.join(function(vi, name) for name in [
    'aw_pid_2032_reg_val_to_db', 'aw_pid_2032_db_val_to_reg',
    'aw_pid_2032_set_volume', 'aw_pid_2032_get_volume'])
vendor_functions = '\n'.join(function(v, name) for name in [
    'aw_dev_get_icalk', 'aw_dev_get_vcalk', 'aw_dev_set_vcalb', 'aw_dev_reg_fw_update'])

# Use the literal PID2032 descriptor assignments, rather than a duplicate map.
init = function(vi, 'aw_pid_2032_dev_init')
field_patterns = ['int_desc.', 'pwd_desc.', 'amppd_desc.', 'mute_desc.', 'work_mode.',
                  'txen_desc.', 'vcalb_desc.', 'volume_desc.', 'bstcfg_enable']
statements = []
for match in re.finditer(r'\taw_pa->[^;]+;', init):
    statement = match.group()
    if any('aw_pa->' + name in statement for name in field_patterns):
        statements.append(statement)
assert len(statements) > 35
vendor_setup = '\n'.join(statements)
vendor_main = r'''
static void setup_vendor(struct aw_device *aw_pa,struct aw882xx *chip) {
 memset(aw_pa,0,sizeof *aw_pa);memset(chip,0,sizeof *chip);
 chip->bus=&bus;aw_pa->private_data=chip;
 aw_pa->ops=(struct aw_operations){read_bus,write_bus,aw_pid_2032_get_volume,aw_pid_2032_set_volume};
 aw_pa->efcheck_desc.reg=AW_REG_NONE;aw_pa->cali_desc.mode=AW_CALI_MODE_NONE;
DESCRIPTORS
}
int main(void) {
 for(unsigned index=0;index<6;index++) {
  struct aw_device d;struct aw882xx chip;
  initial(index>=3);setup_vendor(&d,&chip);
  selected=(struct aw_sec_data_desc){profiles[index],sizeof profile_0};
  assert(aw_dev_reg_fw_update(&d)==0);
  output(index,d.volume_desc.init_volume);
 }
 return 0;
}
'''.replace('DESCRIPTORS', vendor_setup)

current_types = r'''
static int32_t sign_extend32(uint32_t v,unsigned bit) {return (int32_t)(v<<(31-bit))>>(31-bit);}
static bool of_machine_is_compatible(const char *n) {return !strcmp(n,"xiaomi,marble");}
struct aw_volume_desc {unsigned ctl_volume,init_volume,mute_volume;};
struct aw_prof_desc {int id;};
struct aw_prof_info {int count;const char **prof_name_list;struct aw_prof_desc *prof_desc;};
struct aw_device {struct regmap *regmap;int chip_id,prof_index,prof_cur;void *dev;struct aw_volume_desc volume_desc;struct aw_prof_info prof_info;};
struct aw88261 {struct aw_device *aw_pa;struct regmap *regmap;bool keep_fw_i2s;unsigned amppd_st;int efuse_check,frcset_en;};
'''
current_functions = '\n'.join(function(c, name) for name in [
    'aw88261_marble_attenuation', 'aw88261_dev_set_volume', 'aw88261_dev_get_icalk',
    'aw88261_dev_get_vcalk', 'aw88263s_dev_set_vcalb', 'aw88261_dev_set_vcalb',
    'aw88261_dev_reg_update'])
current_main = r'''
int main(void) {
 const char *names[]={"Music","Receiver","Voice"};
 struct aw_prof_desc desc[]={{0},{1},{2}};
 for(unsigned index=0;index<6;index++) {
  initial(index>=3);
  struct aw_device d={.regmap=&bus,.chip_id=0x2032,.prof_index=(int)(index%3),.prof_cur=(int)(index%3),
   .volume_desc={60,0,720},.prof_info={3,names,desc}};
  struct aw88261 chip={.aw_pa=&d,.regmap=&bus,.keep_fw_i2s=true};
  assert(aw88261_dev_reg_update(&chip,(unsigned char *)profiles[index],sizeof profile_0)==0);
  output(index,d.volume_desc.init_volume);
 }
 return 0;
}
'''

vendor_unit = common + vr + vendor_structs + vendor_types + array_text + profile_pointers + volume_functions + vendor_functions + vendor_main
current_unit = common + ch + current_types + array_text + profile_pointers + current_functions + current_main
a.output.mkdir(parents=True, exist_ok=True)
results = {}
with tempfile.TemporaryDirectory(prefix='marble-profile-loader-replay.') as temporary:
    temporary = Path(temporary)
    for name, unit in [('V9', vendor_unit), ('current', current_unit)]:
        source = temporary / (name + '.c')
        binary = temporary / name
        source.write_text(unit)
        # Retain generated source and complete transactions, not fixture binaries.
        (a.output / (name + '-literal-loader-fixture.c')).write_text(unit)
        subprocess.run([a.cc, '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror',
                        '-Wno-unused-function', '-fsanitize=address,undefined',
                        '-fno-omit-frame-pointer', str(source), '-o', str(binary)], check=True)
        run = subprocess.run([str(binary)], capture_output=True, text=True, check=True)
        (a.output / (name + '-register-transactions.jsonl')).write_text(run.stdout)
        results[name] = [json.loads(line) for line in run.stdout.splitlines()]
        assert len(results[name]) == 6

comparison = []
for index, profile in enumerate(profiles):
    old, new = results['V9'][index], results['current'][index]
    different = [reg for reg in range(128) if old['words'][reg] != new['words'][reg]]
    row = {'device': profile['device'], 'profile': profile['profile'],
           'actual_parsed_profile_registers': len(profile['registers']),
           'V9_write_count': len(old['writes']), 'current_write_count': len(new['writes']),
           'V9_init_volume': old['init_volume'], 'current_init_volume': new['init_volume'],
           'register_differences_after_literal_loaders': [
               {'reg': hex(reg), 'V9': hex(old['words'][reg]), 'current': hex(new['words'][reg])}
               for reg in different],
           'V9_SYSCTRL2': hex(old['words'][5]), 'current_SYSCTRL2': hex(new['words'][5]),
           'V9_BSTCTRL1': hex(old['words'][0x61]), 'current_BSTCTRL1': hex(new['words'][0x61]),
           'V9_VCALB': hex(old['words'][0x56]), 'current_VCALB': hex(new['words'][0x56])}
    assert old['words'][0x61] == new['words'][0x61]
    assert old['words'][5] & 15 == new['words'][5] & 15 == 9
    assert old['words'][0x56] == new['words'][0x56]
    assert different == [3], different
    assert old['words'][3] == 0xefbf and new['words'][3] == 0xffff
    comparison.append(row)

inputs = [a.vendor_reference / 'src/aw882xx_device.c', a.vendor_reference / 'src/aw882xx_init.c',
          a.vendor_reference / 'inc/aw882xx_device.h', a.vendor_reference / 'inc/aw882xx_pid_2032_reg.h',
          a.current_source, a.current_header, a.profiles, Path(__file__)]
report = {'mode': 'literal-profile-loader-functions-with-explicit-memory-register-seams',
          'profiles': comparison,
          'inputs': {str(path.resolve()): hashlib.sha256(path.read_bytes()).hexdigest() for path in inputs},
          'scope': 'No phone or audio. Exact six parsed ACF register sequences; calibration uses previously captured top/bottom efuse words.',
          'limits': ['Register-memory fixture does not emulate supply/current/analog or bus timing.',
                     'Default vendor spin mode=0 is a no-operation seam; historical user overrides are unknown.',
                     'This test covers literal loaders/calibration, not complete start/stop/monitor/IRQ or acoustic behavior.',
                     'Compiler sanitizers qualify fixture memory behavior, not the hardware.']}
(a.output / 'comparison.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
print('profile_loader_replay=ready|real_profiles=6|boost_IPEAK_calibration=matched|phone_access=0|acoustic_verdict=not-assigned')
