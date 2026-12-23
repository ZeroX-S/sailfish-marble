#!/usr/bin/env python3
"""Run both real PCM encoders with a local packet sink. No device or GPR transport."""
from pathlib import Path
import difflib, hashlib, json, os, re, struct, subprocess as sp, sys, tempfile

d=Path(sys.argv[1])
old=(d/'reference/audioreach.c').read_text()
new=(d/'candidate/audioreach.c').read_text()
h=(d/'reference/audioreach.h').read_text()

def require(v,msg):
    if not v: raise ValueError(msg)
def sha(t):return hashlib.sha256(t.encode()).hexdigest()
def extract(t,a,b):
    i=t.index(a)
    return t[i:t.index(b,i)]
def func(t,a):
    return extract(t,a,'\n}')+'\n}\n'
def definition(name):
    return re.search(r'^#define '+name+r'\s+[^\n]+',h,re.M)[0]
require(sha(old)=='54f9793df2647af7ea954c3b3e530d2a1f2441a46950b286ad502047b57e6a7e','reference source')
require(sha(new)=='62770111afafddc313c841d8672d0b4d132a907de3e588225c8cadb52a524683','candidate source')
require(sha(h)=='b8f05122ceb6d4da3c9f1e906beb522e4d773fd7561f924260d6bf87e6249743','reference headers')
prefix=r'''
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <assert.h>
#include <errno.h>
#define __packed __attribute__((packed))
#define ALIGN(n,a) (((n)+(a)-1)&~((a)-1))
#define struct_size(p,f,n) (sizeof(*(p))+sizeof((p)->f[0])*(n))
#define GPR_HDR_SIZE 24
#define SND_AUDIOCODEC_PCM 1
#define __free(x) __attribute__((cleanup(release_pkt)))
#define dev_err(...) ((void)0)
#define IS_ERR(x) ((uintptr_t)(x)>=(uintptr_t)-4095)
#define PTR_ERR(x) ((intptr_t)(x))
struct gpr_pkt { uint32_t envelope[6]; uint8_t payload[]; };
struct port {unsigned id;};
struct q6apm_graph {struct port *port;};
struct audioreach_module {unsigned instance_id;};
struct audioreach_module_config {unsigned num_channels,fmt,sample_rate,bit_width;uint8_t channel_map[8];};
static int oom, tx_error, tx_count;
static size_t packet_size;
static uint8_t saved[128];
static void release_pkt(struct gpr_pkt **p) {if(!IS_ERR(*p))free(*p);}
'''
parts=[prefix,*(definition(n) for n in ['APM_CMD_SET_CFG','PARAM_ID_MEDIA_FORMAT','DATA_FORMAT_FIXED_POINT','MEDIA_FMT_ID_PCM','PCM_LSB_ALIGNED','PCM_LITTLE_ENDIAN']),
       extract(h,'struct apm_cmd_header {','struct apm_module_param_shared_data'),
       extract(h,'struct media_format {','#define PARAM_ID_MODULE_ENABLE'),
       extract(old,'struct apm_sh_module_media_fmt_cmd {','/* num of channels as argument */'),r'''
static struct gpr_pkt *audioreach_alloc_cmd_pkt(int len, unsigned op, unsigned token, unsigned port, unsigned iid) {
    assert(op==APM_CMD_SET_CFG && token==0 && port==23 && iid==0x6001);
    if (oom) return (void *)(intptr_t)-ENOMEM;
    struct gpr_pkt *p=calloc(1,GPR_HDR_SIZE+APM_CMD_HDR_SIZE+len);
    assert(p);
    packet_size=APM_CMD_HDR_SIZE+len;
    ((struct apm_cmd_header *)p->payload)->payload_size=len;
    return p;
}
static int audioreach_graph_send_cmd_sync(struct q6apm_graph *g,const struct gpr_pkt *p,unsigned op){
    assert(g->port->id==23 && op==0 && packet_size<=sizeof(saved));
    memcpy(saved,p->payload,packet_size); tx_count++;return tx_error;
}
#define audioreach_set_compr_media_format(h,p,c) (-ENOTSUP)
''']
for name,t in [('original',old),('fixed',new)]:
    parts.append(func(t,'static int audioreach_shmem_set_media_format(').replace('audioreach_shmem_set_media_format(',name+'('))
parts += [r'''
int main(void) {
    struct port port={23};struct q6apm_graph graph={&port};struct audioreach_module mod={0x6001};
    struct audioreach_module_config cfg={2,SND_AUDIOCODEC_PCM,48000,16,{1,2,3,4}};
    for (int version=0;version<=1;version++) {
        int (*encoder)(struct q6apm_graph*,const struct audioreach_module*,const struct audioreach_module_config*)= version?fixed:original;
        for(int channels=1;channels<=4;channels++) for(int width=16;width<=32;width+=8) for(int rate=48000;rate<=96000;rate+=48000) {
            cfg.num_channels=channels;cfg.bit_width=width;cfg.sample_rate=rate;
            assert(encoder(&graph,&mod,&cfg)==0);
            printf("%d %u %u %d ",version,cfg.num_channels,cfg.bit_width,rate);
            for(size_t i=0;i<packet_size;i++)printf("%02x",saved[i]);
            puts("");
        }
        int before=tx_count;
        cfg.num_channels=5;
        assert(encoder(&graph,&mod,&cfg)==-EINVAL);
        cfg.num_channels=2;oom=1;
        assert(encoder(&graph,&mod,&cfg)==-ENOMEM);
        oom=0;cfg.fmt=99;
        assert(encoder(&graph,&mod,&cfg)==-ENOTSUP);
        assert(tx_count==before);
        cfg.fmt=SND_AUDIOCODEC_PCM;tx_error=-ETIMEDOUT;
        assert(encoder(&graph,&mod,&cfg)==-ETIMEDOUT);tx_error=0;
        assert(tx_count==before+1);
    }
    return 0;
}
''']
with tempfile.TemporaryDirectory() as tmp:
    t=Path(tmp); src=t/'replay.c'; exe=t/'replay'
    src.write_text('\n'.join(parts))
    sp.run([os.environ.get('CC','clang'),'-std=gnu11','-O1','-Wall','-Werror','-fsanitize=undefined,address','-fno-sanitize-recover=all',src,'-o',exe],check=True)
    lines=sp.check_output([exe],text=True).splitlines()
oldmap={};cases=[]
for r in lines:
    ver,n,width,rate,raw=r.split()
    n,width,rate=map(int,(n,width,rate));key=(n,width,rate)
    blob=bytes.fromhex(raw)
    param=struct.unpack_from('<4I',blob,16); media=struct.unpack_from('<3I',blob,32)
    require(param==(0x6001,0x0800100c,32,0) and media[:2]==(1,0x09001000),'APM envelope')
    require(len(blob)==64 and struct.unpack_from('<I',blob,12)[0]==48,'outer size')
    require(struct.unpack_from('<I6H',blob,44)==(rate,width,1,width,width-1,1,n),'fields')
    require(blob[60:60+n]==bytes(range(1,n+1)) and not any(blob[60+n:]),'map or padding')
    if ver=='0':
        require(media[2]==36 and media[2]+12>param[2],'old defect absent')
        oldmap[key]=blob
    else:
        require(media[2]==16+n and media[2]+12<=param[2],'new length')
        different=[i for i,(a,b) in enumerate(zip(oldmap[key],blob,strict=True)) if a!=b]
        require(different==[40],'unexpected byte changes')
        cases.append(dict(channels=n,sample_rate=rate,width=width,old=36,new=media[2],
                         diff=different,reference=oldmap[key].hex(),candidate=raw))
require(len(cases)==len(oldmap)==24,'bad coverage')
print(json.dumps(dict(variants=24,additional_error_tests=8,old_exceeds_parent=True,new_fits=True,
    transport='offline stub only',cases=cases),indent=2))
