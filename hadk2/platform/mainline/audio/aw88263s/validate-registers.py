#!/usr/bin/env python3
"""Compile and exercise the actual patched driver functions with a register bus.

Expected register words come from the Xiaomi pid-2032 reference driver and the
captured Music profile, rather than a second implementation of the codec.
"""
import argparse
from pathlib import Path
import re
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument('source', type=Path)
parser.add_argument('header', type=Path)
parser.add_argument('--cc', default='cc')
args = parser.parse_args()
source = args.source.read_text()
header = args.header.read_text().split('struct aw88261 {', 1)[0] + '\n#endif\n'
names = [
    'aw88261_marble_attenuation', 'aw88261_dev_set_volume',
    'aw88261_dev_i2s_tx_enable', 'aw88261_dev_mute',
    'aw88261_dev_uls_hmute', 'aw88261_dev_get_icalk',
    'aw88261_dev_get_vcalk', 'aw88263s_dev_set_vcalb',
    'aw88261_dev_set_vcalb', 'aw88261_dev_reg_update',
    'aw88261_frcset_check',
]
functions = []
for name in names:
    start = re.search(r'^static [^\n]*\b' + re.escape(name) + r'\(', source, re.M)
    assert start, name
    end = source.index('\n}', start.start()) + 2
    functions.append(source[start.start():end])
prelude = r'''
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
static int32_t sign_extend32(uint32_t v, unsigned int bit) {
    return (int32_t)(v << (31-bit)) >> (31-bit);
}
static bool of_machine_is_compatible(const char *name) {
    return !strcmp(name,"xiaomi,marble");
}
struct regmap {unsigned int words[128], writes[128]; int fail_write, fail_read;};
static int regmap_read(struct regmap *m,unsigned int r,unsigned int *v) {
    if ((int)r==m->fail_read)return -EIO;
    assert(r<128);*v=m->words[r];return 0;
}
static int regmap_write(struct regmap *m,unsigned int r,unsigned int v) {
    if ((int)r==m->fail_write)return -EIO;
    assert(r<128);m->words[r]=v&0xffff;m->writes[r]++;return 0;
}
static int regmap_update_bits(struct regmap *m,unsigned int r,unsigned int mask,unsigned int v) {
    unsigned int old;int ret=regmap_read(m,r,&old);if(ret)return ret;
    return regmap_write(m,r,(old&~mask)|(v&mask));
}
struct aw_volume_desc {unsigned int ctl_volume,init_volume,mute_volume;};
struct aw_prof_desc {int id;};
struct aw_prof_info {int count;const char **prof_name_list;struct aw_prof_desc *prof_desc;};
struct aw_device {struct regmap *regmap;int chip_id,prof_index,prof_cur;void *dev;struct aw_volume_desc volume_desc;struct aw_prof_info prof_info;};
struct aw88261 {struct aw_device *aw_pa;struct regmap *regmap;bool keep_fw_i2s;unsigned int amppd_st;int efuse_check,frcset_en;};
'''
tests = r'''
int main(void) {
    struct regmap bus={.fail_write=-1,.fail_read=-1};
    const char *names[]={"Music","Receiver"};struct aw_prof_desc profiles[]={{0},{1}};
    struct aw_device d={.regmap=&bus,.chip_id=AW88263S_CHIP_ID,
        .volume_desc={.ctl_volume=60,.mute_volume=720},
        .prof_info={.count=2,.prof_name_list=names,.prof_desc=profiles}};
    struct aw88261 chip={.aw_pa=&d,.regmap=&bus,.keep_fw_i2s=true};
    const unsigned int attenuation[]={0,60,320,360,720};
    const unsigned int words[]={0x0029,0x1329,0x6829,0x7629,0xf029};
    for(unsigned int i=0;i<5;i++) {
        bus.words[5]=0x05a9;aw88261_dev_set_volume(&d,attenuation[i]);
        assert(bus.words[5]==words[i]);
    }
    bus.words[4]=0xb440;bus.words[5]=0x1329;
    aw88261_dev_mute(&d,true);assert(bus.words[5]==0xf039);
    assert(bus.words[4]==0xb440 && bus.writes[4]==0);
    aw88261_dev_mute(&d,false);assert(bus.words[5]==0x1329);
    aw88261_dev_uls_hmute(&d,true);aw88261_dev_uls_hmute(&d,false);
    assert(bus.words[4]==0xb440 && bus.writes[4]==0);
    bus.words[7]=0x117f;bus.words[0x13]=0x001d;
    aw88261_dev_i2s_tx_enable(&d,false);assert(bus.words[7]==0x117e);
    aw88261_dev_i2s_tx_enable(&d,true);assert(bus.words[7]==0x117f);
    assert(bus.words[0x13]==0x001d && bus.writes[0x13]==0);
    bus.words[0x7a]=0;bus.words[0x78]=0;bus.words[0x50]=0xabcd;
    assert(aw88261_dev_set_vcalb(&d)==0);assert(bus.words[0x56]==0x2000);
    assert(bus.words[0x50]==0xabcd && bus.writes[0x50]==0);
    bus.words[0x7a]=0x3f6; /* -10 */ bus.words[0x78]=10;
    assert(aw88261_dev_set_vcalb(&d)==0);assert(bus.words[0x56]==8029);
    bus.fail_read=0x7a;assert(aw88261_dev_set_vcalb(&d)==-EIO);bus.fail_read=-1;
    bus.words[0x7a]=0;bus.words[0x78]=0;bus.words[4]=0xb543;
    u16 fw[]={4,0xb440,5,0x05a9,0x50,0x1234,0x56,0xdead,7,0x117f};
    assert(aw88261_dev_reg_update(&chip,(unsigned char *)fw,sizeof fw)==0);
    assert(bus.words[4]==0xb443); /* gain and INTN come from profile */
    assert(bus.words[5]==0xf039); /* HW muted, DC cancel and IPEAK preserved */
    assert(bus.words[0x50]==0x1234 && bus.words[0x56]==0x2000);
    assert(d.volume_desc.init_volume==22 && d.volume_desc.ctl_volume==60);
    unsigned int calibrations=bus.writes[0x56];bus.fail_write=5;
    assert(aw88261_dev_reg_update(&chip,(unsigned char *)fw,sizeof fw)==-EIO);
    assert(bus.writes[0x56]==calibrations);bus.fail_write=-1;
    assert(aw88261_dev_reg_update(&chip,(unsigned char *)fw,1)==-EINVAL);
    chip.frcset_en=AW88261_FRCSET_ENABLE;assert(aw88261_frcset_check(&chip)==0);
    assert(chip.frcset_en==AW88261_FRCSET_DISABLE);
    d.prof_index=1;aw88261_dev_set_volume(&d,0);assert(bus.words[5]==0x6839);
    d.prof_index=0;d.chip_id=AW88261_CHIP_ID;bus.words[5]=0x05a9;
    aw88261_dev_set_volume(&d,60);assert(bus.words[5]==0x044c);
    aw88261_dev_mute(&d,true);assert((bus.words[4]&0x100)!=0);
    aw88261_dev_mute(&d,false);assert((bus.words[4]&0x100)==0);
    aw88261_dev_uls_hmute(&d,true);assert((bus.words[4]&0x4000)!=0);
    aw88261_dev_uls_hmute(&d,false);assert((bus.words[4]&0x4000)==0);
    puts("aw88263s_register_test=ready|volume=5|mute=hardware|gain=preserved|dc_ipeak=preserved|tx=0x07|vcalb=0x56|i2c_error=propagated|aw88261=unchanged");
}
'''
with tempfile.TemporaryDirectory(prefix='aw88263s-register-test-') as directory:
    folder=Path(directory)
    (folder/'test.c').write_text(prelude+header+'\n'.join(functions)+tests)
    subprocess.run([args.cc,'-std=c11','-Wall','-Wextra','-Werror','-Wno-unused-function',str(folder/'test.c'),'-o',str(folder/'test')],check=True)
    subprocess.run([str(folder/'test')],check=True)
