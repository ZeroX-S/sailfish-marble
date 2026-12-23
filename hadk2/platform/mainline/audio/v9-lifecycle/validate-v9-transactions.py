#!/usr/bin/env python3
"""Compare literal V9/current PID2032 load/start/stop/IRQ transactions."""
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
p.add_argument('loader_fixture', type=Path)
p.add_argument('candidate', type=Path)
p.add_argument('output', type=Path)
p.add_argument('--cc', default='cc')
a = p.parse_args()
here = Path(__file__).resolve().parent
v = (a.vendor_reference / 'src/aw882xx_device.c').read_text()
vi = (a.vendor_reference / 'src/aw882xx_init.c').read_text()
vh = (a.vendor_reference / 'inc/aw882xx_device.h').read_text()
vmain = a.vendor_main.read_text()
c = (a.candidate / 'aw88261.c').read_text()


def function(text, name):
    match = re.search(r'^(?:static )?[^\n;]+\b' + name + r'\([^;]+?\n\{', text, re.M)
    assert match, name
    return text[match.start():text.index('\n}', match.end()) + 2]


def structure(name):
    begin = vh.index('struct ' + name + ' {')
    return vh[begin:vh.index('\n};', begin) + 3]


def replace_once(text, old, new):
    assert text.count(old) == 1, old[:120]
    return text.replace(old, new)


# The earlier fixture contains complete real profile arrays and literal loaders.
# Only the explicit register-memory seams/output/main are extended below.
old_vendor = (a.loader_fixture / 'V9-literal-loader-fixture.c').read_text()
old_current = (a.loader_fixture / 'current-literal-loader-fixture.c').read_text()
old_vendor = old_vendor[:old_vendor.index('\nint main(void)')]
old_current = old_current[:old_current.index('\nint main(void)')]

trace_bus = r'''
struct operation {unsigned kind,reg,value,extra;};
struct regmap {unsigned words[128],writes[128];struct operation ops[4096];unsigned count;};
static struct regmap bus;
static unsigned status_words[128],status_count,status_index;
static void record(unsigned kind,unsigned reg,unsigned value,unsigned extra) {
 assert(bus.count<4096);bus.ops[bus.count++]=(struct operation){kind,reg,value,extra};
}
static int regmap_read(struct regmap *m,unsigned r,unsigned *value) {
 assert(r<128);
 if(r==1 && status_index<status_count)*value=status_words[status_index++];
 else *value=m->words[r];
 record(1,r,*value,0);return 0;
}
static int regmap_write(struct regmap *m,unsigned r,unsigned value) {
 assert(r<128);value&=65535;m->words[r]=value;m->writes[r]++;
 record(2,r,value,0);return 0;
}
static int regmap_update_bits(struct regmap *m,unsigned r,unsigned mask,unsigned value) {
 unsigned old;int ret=regmap_read(m,r,&old);if(ret)return ret;
 return regmap_write(m,r,(old&~mask)|(value&mask));
}
static void usleep_range(unsigned lo,unsigned hi) {assert(hi>=lo);record(3,0,lo,hi);}
static void initial(unsigned device,unsigned scenario) {
 memset(&bus,0,sizeof bus);status_count=status_index=0;
 bus.words[0]=0x2032;bus.words[1]=0x0311;bus.words[4]=0x4003;bus.words[5]=0xf039;
 bus.words[0x7a]=device?0x4025:0x402b;bus.words[0x78]=device?0xc3fe:0xc01a;
 if(scenario==1) {for(unsigned i=0;i<10;i++)status_words[status_count++]=0;}
 if(scenario==2) {for(unsigned i=0;i<20;i++)status_words[status_count++]=0;}
 if(scenario==3) {for(unsigned i=0;i<11;i++)status_words[status_count++]=0x11;}
 if(scenario==4) {bus.words[1]=0x4311;}
}
static void output(unsigned index,unsigned scenario,int start_ret,int stop_ret,unsigned split) {
 printf("{\"profile\":%u,\"scenario\":%u,\"start_ret\":%d,\"stop_ret\":%d,\"split\":%u,\"ops\":[",index,scenario,start_ret,stop_ret,split);
 for(unsigned n=0;n<bus.count;n++)printf("%s[%u,%u,%u,%u]",n?",":"",bus.ops[n].kind,bus.ops[n].reg,bus.ops[n].value,bus.ops[n].extra);
 printf("],\"words\":[");for(unsigned n=0;n<128;n++)printf("%s%u",n?",":"",bus.words[n]);puts("]}");
}
'''


def replace_bus(text):
    begin = text.index('struct operation {')
    end = text.index('\n#ifndef', begin)
    return text[:begin] + trace_bus + text[end:]


vendor = replace_bus(old_vendor)
current = replace_bus(old_current)
current = '#define READ_ONCE(x) (x)\n' + current
vendor = vendor.replace('#define aw_dev_dbg(...) ((void)0)', '#define aw_dev_dbg(...) ((void)0)\n#define AW_DEV_SYSST_CHECK_MAX 10\n#define AW_1000_US 1000\n#define AW_2000_US 2000\n#define AW_5000_US 5000\n#define AW_DEV_PW_OFF 0\n#define AW_DEV_PW_ON 1\n#define AW_EXT_DSP_WRITE_NONE 0\n#define CALI_RESULT_ERROR 2\nstatic unsigned g_fade_in_time=100,g_fade_out_time=500;\nstatic char ext_dsp_prof_write;')
extra_types = '\n'.join(structure(name) for name in ['aw_sysst_desc', 'aw_cco_mux_desc', 'aw_uls_hmute_desc'])
vendor = replace_once(vendor, 'struct aw_efcheck_desc {', extra_types + '\nstruct aw_efcheck_desc {')
vendor = replace_once(vendor, 'struct aw_cali_desc {int mode;};', 'struct aw_cali_desc {int mode,cali_result;};')
vendor = replace_once(vendor, 'struct aw_device {\n', '''struct aw_device {
 int status,vol_step,monitor_desc;
 struct aw_sysst_desc sysst_desc;struct aw_cco_mux_desc cco_mux_desc;struct aw_uls_hmute_desc uls_hmute_desc;
''')
vendor = replace_once(vendor, ' int (*aw_set_volume)(struct aw_device *,unsigned);', ''' int (*aw_set_volume)(struct aw_device *,unsigned);
 int (*aw_get_reg_num)(void);
 bool (*aw_check_rd_access)(int);
 void (*aw_reg_force_set)(struct aw_device *);''')
# Keep initialization designated so adding unused operation slots is explicit.
vendor = replace_once(vendor, '(struct aw_operations){read_bus,write_bus,aw_pid_2032_get_volume,aw_pid_2032_set_volume}', '(struct aw_operations){.aw_i2c_read=read_bus,.aw_i2c_write=write_bus,.aw_get_volume=aw_pid_2032_get_volume,.aw_set_volume=aw_pid_2032_set_volume,.aw_get_reg_num=aw_pid_2032_get_reg_num,.aw_check_rd_access=aw_pid_2032_check_rd_access}')
vendor = replace_once(vendor, 'static struct aw_sec_data_desc selected;', '''static int write_bits(struct aw_device *d,unsigned char r,unsigned mask,unsigned value);
static struct aw_sec_data_desc selected;''')
vendor = replace_once(vendor, ' int (*aw_i2c_write)(struct aw_device *,unsigned char,unsigned);', ' int (*aw_i2c_write)(struct aw_device *,unsigned char,unsigned);\n int (*aw_i2c_write_bits)(struct aw_device *,unsigned char,unsigned,unsigned);')
vendor = vendor.replace('.aw_i2c_write=write_bus,', '.aw_i2c_write=write_bus,.aw_i2c_write_bits=write_bits,')
vendor = replace_once(vendor, 'static char *aw882xx_dev_get_prof_name', '''static int write_bits(struct aw_device *d,unsigned char r,unsigned mask,unsigned value) {
 unsigned before;int ret=read_bus(d,r,&before);if(ret)return ret;
 return write_bus(d,r,(before&mask)|value);
}
static char *aw882xx_dev_get_prof_name''')
access = '\n'.join(function(vi, n) for n in ['aw_pid_2032_get_reg_num', 'aw_pid_2032_check_rd_access'])
vendor = replace_once(vendor, 'static void setup_vendor(', access + '\nstatic void setup_vendor(')
new_descriptors = []
init = function(vi, 'aw_pid_2032_dev_init')
for match in re.finditer(r'\taw_pa->[^;]+;', init):
    line = match.group()
    if any('aw_pa->' + name in line for name in ['sysst_desc.', 'cco_mux_desc.', 'uls_hmute_desc.reg', 'vol_step']):
        new_descriptors.append(line)
vendor = replace_once(vendor, ' aw_pa->efcheck_desc.reg=AW_REG_NONE;', '\n'.join(new_descriptors) + '\n aw_pa->efcheck_desc.reg=AW_REG_NONE;')

seams = r'''
static void aw882xx_monitor_start(int *d) {assert(*d==0);}
static void aw882xx_monitor_stop(int *d) {assert(*d==0);}
static void aw_dev_cali_re_update(struct aw_device *d) {assert(d->cali_desc.mode==0);}
'''
vendor += seams + '\n' + '\n'.join(function(v, n) for n in [
    'aw_dev_reg_dump', 'aw_dev_fade_in', 'aw_dev_fade_out', 'aw_dev_pwd', 'aw_dev_amppd',
    'aw_dev_mute', 'aw_dev_uls_hmute', 'aw882xx_dev_get_int_status',
    'aw882xx_dev_clear_int_status', 'aw882xx_dev_set_intmask', 'aw_dev_mode1_pll_check',
    'aw_dev_mode2_pll_check', 'aw_dev_syspll_check', 'aw_dev_sysst_check',
    'aw_dev_boost_type_set', 'aw_dev_boost_type_recover', 'aw_dev_i2s_enable',
    'aw882xx_device_start', 'aw882xx_device_stop'])
vendor += r'''
int main(void) {
 for(unsigned index=0;index<6;index++)for(unsigned scenario=0;scenario<5;scenario++) {
  struct aw_device d;struct aw882xx chip;
  initial(index>=3,scenario);setup_vendor(&d,&chip);selected=(struct aw_sec_data_desc){profiles[index],sizeof profile_0};
  assert(aw_dev_reg_fw_update(&d)==0);unsigned split=bus.count;
  int start=aw882xx_device_start(&d),stop=aw882xx_device_stop(&d);
  unsigned before=bus.count;assert(aw882xx_device_stop(&d)==0&&bus.count==before);
  output(index,scenario,start,stop,split);
 }
 return 0;
}
'''

# Replace only current loader/volume implementation; keep exact profile arrays.
current = replace_once(current, '#define dev_dbg(...) ((void)0)', '#define dev_dbg(...) ((void)0)\n#define dev_info(...) ((void)0)')
current = replace_once(current, 'int chip_id,prof_index,prof_cur;', 'int chip_id,prof_index,prof_cur,status;')
current = replace_once(current, 'unsigned amppd_st;int efuse_check,frcset_en;', 'unsigned amppd_st,mute_st,v9_interrupt_mask,v9_tx_reserved;int efuse_check,frcset_en;enum aw88263s_power_state power_state;')
for name in ['aw88261_marble_attenuation', 'aw88261_dev_set_volume', 'aw88261_dev_get_icalk',
             'aw88261_dev_get_vcalk', 'aw88263s_dev_set_vcalb', 'aw88261_dev_set_vcalb',
             'aw88261_dev_reg_update']:
    current = replace_once(current, function(current, name), function(c, name))
start = current.index('static unsigned int aw88261_marble_attenuation')
current = current[:start] + '#include "aw88263s-v9-registers.h"\n' + current[start:]
current += r'''
int main(void) {
 const char *names[]={"Music","Receiver","Voice"};struct aw_prof_desc desc[]={{0},{1},{2}};
 for(unsigned index=0;index<6;index++)for(unsigned scenario=0;scenario<5;scenario++) {
  initial(index>=3,scenario);
  struct aw_device d={.regmap=&bus,.chip_id=0x2032,.prof_index=(int)(index%3),.prof_cur=(int)(index%3),.volume_desc={60,0,720},.prof_info={3,names,desc}};
  struct aw88261 chip={.aw_pa=&d,.regmap=&bus,.keep_fw_i2s=true};
  assert(aw88261_dev_reg_update(&chip,(unsigned char *)profiles[index],sizeof profile_0)==0);unsigned split=bus.count;
  int start=aw88263s_v9_start_transaction(&chip),stop=aw88263s_v9_stop_transaction(&chip);
  unsigned before=bus.count;assert(aw88263s_v9_stop_transaction(&chip)==0&&bus.count==before);
  output(index,scenario,start,stop,split);
 }
 return 0;
}
'''

a.output.mkdir(parents=True, exist_ok=True)
results = {}
with tempfile.TemporaryDirectory(prefix='marble-v9-transactions.') as temporary:
    temporary = Path(temporary)
    for name, unit in [('V9', vendor), ('candidate', current)]:
        (a.output / (name + '-literal-transactions.c')).write_text(unit)
        source = temporary / (name + '.c')
        source.write_text(unit)
        binary = temporary / name
        subprocess.run([a.cc, '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror',
                        '-Wno-unused-function', '-fsanitize=address,undefined', '-fno-omit-frame-pointer',
                        '-I', str(a.candidate), str(source), '-o', str(binary)], check=True)
        run = subprocess.run([str(binary)], capture_output=True, text=True, check=True)
        (a.output / (name + '-transactions.jsonl')).write_text(run.stdout)
        results[name] = [json.loads(line) for line in run.stdout.splitlines()]
assert len(results['V9']) == len(results['candidate']) == 30
differences = []
for old, new in zip(results['V9'], results['candidate']):
    assert old['start_ret'] == [0, 0, -1, -22, 0][old['scenario']]
    if old != new:
        mismatch = next((i for i, pair in enumerate(zip(old['ops'], new['ops'])) if pair[0] != pair[1]), None)
        differences.append({'profile': old['profile'], 'scenario': old['scenario'],
                            'old_ret': old['start_ret'], 'new_ret': new['start_ret'],
                            'old_ops': len(old['ops']), 'new_ops': len(new['ops']), 'first_op_difference': mismatch,
                            'old_first': old['ops'][mismatch] if mismatch is not None else None,
                            'new_first': new['ops'][mismatch] if mismatch is not None else None})
(a.output / 'differences.json').write_text(json.dumps(differences, indent=2) + '\n')
assert not differences, differences
report = {'state': 'pass', 'groups': 30, 'profiles': 6,
          'cases_per_profile': ['normal', 'PLL-mode2-recovery', 'PLL-failure-cleanup',
                               'SYSST-failure-cleanup', 'literal-V9-ready-predicate'],
          'compared': 'Every recorded register read, write, delay range, return, final register and duplicate-stop no-op',
          'limits': 'Memory I2C/delay seams; monitor disabled and calibration mode none as supplied profiles/DT. Electrical/acoustic behavior not simulated.',
          'source_pins': {str(path.resolve()): hashlib.sha256(path.read_bytes()).hexdigest() for path in
                          [Path(__file__), a.vendor_reference / 'src/aw882xx_device.c',
                           a.vendor_reference / 'src/aw882xx_init.c', a.candidate / 'aw88261.c',
                           a.candidate / 'aw88263s-v9-registers.h', a.candidate / 'aw88263s-v9-pid2032.h']}}
(a.output / 'result.json').write_text(json.dumps(report, indent=2) + '\n')
print('V9_device_transactions=ready|groups=30|real_profiles=6|literal_reads_writes_delay_returns=equal|phone_access=0')
