"""Check target capabilities against actual Iris HFI command metadata.

Only the predicate and table selection are replayed. This is not a kernel
boot, an indication of firmware acceptance or a decoder performance test.
"""
from collections import Counter
from pathlib import Path
import hashlib,json,re,shutil,subprocess,sys,tempfile

def checked(path,sha):
    assert hashlib.sha256(path.read_bytes()).hexdigest()==sha,path
    return path.read_text()

def read_commands(s):
    req={}
    bad={}
    buf={}
    for line in s.splitlines():
        if line.startswith('request='):
            i,port,kind=(int(t,16) for t in re.fullmatch(r'request=(\w+)\|port=(\w+)\|type=(\w+)',line).groups())
            assert i not in req
            req[i]=(port,kind)
        if line.startswith('unsupported='):
            i,port=map(int,re.fullmatch(r'unsupported=(\d+), port=(\d+)',line).groups())
            assert i not in bad
            bad[i]=port
        if line.startswith('buffer='):
            i,t=(int(t,16) for t in re.fullmatch(r'buffer=(\w+)\|class=(\w+)',line).groups())
            assert i not in buf
            buf[i]=t
    assert len(req)==115 and list(req)==list(range(min(req),max(req)+1))
    assert all(i in req and req[i][0]==v for i,v in bad.items())
    assert len(bad)==8 and 'total_headers=115|single_packet_headers=115' in s
    return req,bad,buf

def cases(source,root):
    # Verify the actual patched predicate against target and sibling devices.
    func=re.search(r'static bool iris_vpu20_unused_dec_property\(.*?\n}',source,re.S)[0]
    definitions=checked(root/'iris_hfi_gen2_defines.h','4dd5edc29fd0cccd554d7f96b010a38f00b10b919eaa7ff5a3b263d235d100c9')
    h={k:int(v,16) for k,v in re.findall(r'^#define\s+(HFI_(?:CMD|PROP)_\w+)\s+(0x[0-9a-fA-F]+)',definitions,re.M)}
    names={v:k for k,v in h.items()}
    buf_names={int(v,16):k for k,v in re.findall(r'\b(HFI_BUFFER_\w+)\s*=\s*(0x[0-9a-fA-F]+)',definitions)}
    assert buf_names[5]=='HFI_BUFFER_PARTIAL_DATA'
    code='''#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
typedef uint32_t u32;
enum { ENCODER, DECODER };
enum { V4L2_PIX_FMT_H264, V4L2_PIX_FMT_HEVC, V4L2_PIX_FMT_VP9 };
static int iris_hfi_gen2_vpu2_data, other;
struct iris_core { const int *iris_firmware_data; };
struct iris_inst { int domain,codec; struct iris_core *core; };
'''
    code+=''.join(f'#define {k} {v}u\n' for k,v in h.items())
    code+=func+'''
int main(void) {
 unsigned k;
 while(scanf("%u",&k)==1) {
  for(int v=0;v<2;v++) for(int d=0;d<2;d++) for(int c=0;c<3;c++){
   struct iris_core core={v?&iris_hfi_gen2_vpu2_data:&other};
   struct iris_inst inst={d,c,&core};
   printf("%d",iris_vpu20_unused_dec_property(&inst,k));
  }
  puts("");
 }
 return 0;
}
'''
    with tempfile.TemporaryDirectory() as d:
        d=Path(d);(d/'check.c').write_text(code)
        subprocess.run(['cc','-std=c11','-O2','-Wall','-Werror','-Wextra',str(d/'check.c'),'-o',str(d/'check')],check=True)
        lines=subprocess.run([str(d/'check')],input=''.join(f'{k}\n' for k in names),text=True,capture_output=True,check=True).stdout.splitlines()
    assert len(lines)==len(names)
    omitted=set()
    for k,row in zip(names,lines):
        expected='000000000000'
        if k in (0x3000189,0x3000182):expected='000000000111'
        if k==0x3000193:expected='000000000100'
        assert row==expected,(k,row)
        if row[9]=='1':omitted.add(k)
    return omitted,names,buf_names,12*len(lines)

def check(root):
    tree=root/'video/iris'
    data=checked(tree/'iris_hfi_gen2.c','beecca2794cfe6d658c41e565c1b3445a3b15be8f37513f57fe0b67bbb1e5983')
    cmd=checked(tree/'iris_hfi_gen2_command.c','90899eea98fe48afea773b0598df4ac1b04b65d8c4bf4f024ddc878596e437bf')
    v2=checked(tree/'iris_platform_vpu2.c','fde54fb1dfb1ec99943d5f1e182fd61de217a5785b6d9a18d777ba0c8882e98a')
    assert '.no_opb = true' in v2 and 'iris_hfi_gen2_vpu2_data' in v2
    assert 'V4L2_PIX_FMT_AV1' not in re.search(r'iris_fmts_vpu2_dec\[\] = \{.*?};',v2,re.S)[0]
    trace=(root/'video/command-map.log').read_text()
    log=(root/'video/requests.log').read_text()
    assert 'trace_reset=N' in log and 'trace_reset=N' in trace
    assert 'marble_iris_decode=ready|input=H264|capture=NV12|frames=8|checkerboard_phases=4,4' in trace
    assert re.findall(r'^unsupported=.*',trace,re.M)==re.findall(r'^unsupported=.*',log,re.M)
    requests,rejected,buf=read_commands(log)
    with tempfile.TemporaryDirectory() as d:
        p=Path(d)
        target=p/'drivers/media/platform/qcom/iris'
        target.mkdir(parents=True)
        for f in ['iris_hfi_gen2.c','iris_hfi_gen2_command.c']:
            shutil.copy(tree/f,target/f)
        patch=Path(__file__).with_name('0001-iris-vpu20-properties.patch').resolve()
        subprocess.run(['patch','-s','-p1','-F','0','-i',str(patch)],cwd=p,check=True)
        changed=(target/'iris_hfi_gen2.c').read_text()
        props=(target/'iris_hfi_gen2_command.c').read_text()
    assert props.endswith(cmd[cmd.index('static int iris_hfi_gen2_set_raw_resolution'):])
    assert 'if (iris_vpu20_unused_dec_property(inst, packet_type))\n\t\treturn 0;' in props
    omit,names,classes,tests=cases(props,tree)
    assert set(buf)=={i for i,(_,k) in requests.items() if k==0x1000009}
    for key,needle in [('dec_ip_int_buf_tbl','BUF_PARTIAL'),('vdec_output_config_params','HFI_PROP_OPB_ENABLE')]:
        def array(src,name):
            field=re.search('static const u32 '+name+r'\[\] = \{(.*?)\};',src,re.S)[1]
            return [x.strip() for x in field.split(',') if x.strip()]
        old=array(data,'sm8550_'+key)
        assert old==array(changed,'sm8550_'+key)
        assert array(changed,'sm8450_'+key)==[x for x in old if x!=needle]
        tail=changed.split('const struct iris_firmware_data iris_hfi_gen2_vpu2_data = {')[1]
        assert tail.count('sm8450_'+key)==2 and 'sm8550_'+key not in tail
    filtered={i for i,(port,t) in requests.items() if t in omit or t==0x3000184 or buf.get(i)==5}
    assert filtered==set(rejected)
    assert all(i not in filtered for i,t in buf.items() if t in (1,2,6,7,8,10,11,12))
    out=[dict(id=i,port=rejected[i],kind=classes[buf[i]] if i in buf else names[requests[i][1]]) for i in sorted(rejected)]
    return dict(headers=len(requests),declined=out,classes=dict(Counter(x['kind'] for x in out)),selection_tests=tests,
                predicted_removed=len(filtered),predicted_kept=len(requests)-len(filtered),comv_buffer_commands_kept=sum(v==10 for v in buf.values()),
                device_test_of_patch=False)
if __name__=='__main__':
    if not __debug__:sys.exit('Do not disable assertions')
    print(json.dumps(check(Path(sys.argv[1])),indent=2))
