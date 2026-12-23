"""Compare the real SCM watchdog discovery function before and after tracing.
Stub the discovery result and platform registration in memory. No SMC, HVC,
MMIO, watchdog or DSME operation is executed by the tests.
"""
from pathlib import Path
import json,re,subprocess,tempfile,sys
def body(src):
    s=src.read_text().split('static void qcom_scm_gunyah_wdt_init(',1)[1]
    return 'static void inspect('+s.split('\n}',1)[0]+'\n}\n'
head=r'''
#include <string.h>
#include <stdbool.h>
#include <stdio.h>
#include <assert.h>
typedef int uuid_t;
struct qcom_scm{int dev;};
struct platform_device{int init;};
struct device_node{int yes;};
static struct platform_device p;
static struct device_node nodes[2];
static int mask,registered,queries,checked,cleanup,why;
#define UUID_INIT(a,...) ((int)a)
#define IS_ENABLED(x) ((mask & 1)!=0)
#define ARRAY_SIZE(a) ((int)(sizeof(a)/sizeof(a[0])))
#define IS_ERR(a) ((mask & 16)!=0)
#define PTR_ERR(a) (-1L)
#define dev_err(...) (why=4)
#define dev_info(dev,s,...) do { (void)dev;why=strstr(s,"no SMCCC")?1:strstr(s,"UUID")?2:3; } while (0)
static int arm_smccc_hypervisor_has_uuid(const int *id) {
    assert(*id == (int)0xc1d58fcd);++queries;return mask & 2;
}
static struct device_node *of_find_compatible_node(void *a,void *b,const char *s){
    assert(!a&&!b);
    int i=!!strcmp(s,"qcom,kpss-wdt");
    assert(!i||!strcmp(s,"arm,sbsa-gwdt"));checked++;
    nodes[i].yes=!!(mask & (4<<i));
    return &nodes[i];
}
static int of_device_is_available(struct device_node *n){return n->yes;}
static void of_node_put(struct device_node *n){assert(n);}
static struct platform_device *platform_device_register_simple(const char *name,int id,void *r,int nr){
    assert(!strcmp(name,"gunyah-wdt")&&id==-1&&!r&&!nr);
    registered++;return &p;
}
static void qcom_scm_gunyah_wdt_free(void *data){(void)data;}
static void devm_add_action_or_reset(int dev,void (*fn)(void*),void *data){
    (void)dev;assert(data==&p && fn==qcom_scm_gunyah_wdt_free);cleanup++;
}
'''
tail=r'''
int main(void) {
    struct qcom_scm scm={0};
    for (mask=0;mask<32;mask++){
        registered=queries=checked=cleanup=why=0;
        inspect(&scm);
        assert(queries==!!(mask&1));
        assert(registered==((mask&15)==3));
        assert(cleanup==((mask&31)==3));
        printf("%d %d %d %d %d %d\n",mask,queries,checked,registered,cleanup,why);
    }
    return 0;
}
'''
def run(p,d):
    c=d/'test.c'
    c.write_text(head+body(p)+tail)
    subprocess.run(['cc','-std=c11','-Wall','-Werror','-O2',str(c),'-o',str(d/'test')],check=True)
    return [list(map(int,l.split())) for l in subprocess.check_output([str(d/'test')],text=True).splitlines()]

if __name__=='__main__':
    if not __debug__: sys.exit('Use regular Python mode')
    work=Path(sys.argv[1])
    with tempfile.TemporaryDirectory() as temp:
        baseline=run(work/'original.c',Path(temp))
        trial=run(work/'patched/drivers/firmware/qcom/qcom_scm.c',Path(temp))
    assert len(trial)==32 and [v[:-1] for v in trial]==[v[:-1] for v in baseline]
    assert set(v[-1] for v in trial)==set(range(5))
    fw=(work/'gunyah_wdt.c').read_text()
    assert 'wdd->max_timeout = 32;' in fw and 'wdd->min_timeout = 1;' in fw
    assert 'watchdog_set_nowayout' not in fw and 'WATCHDOG_NOWAYOUT_INIT_STATUS' not in fw
    assert 'gunyah_wdt_stop(wdd);' in fw.split('static int gunyah_wdt_probe(',1)[1].split('\n}',1)[0]
    vendor=(work/'vendor/drivers/virt/gunyah/gh_virt_wdt.c').read_text()
    assert '.compatible = "qcom,gh-watchdog"' in vendor
    phone=(work/'phone.log').read_text()
    assert 'absent=/sys/bus/platform/devices/gunyah-wdt' in phone and 'dsme_watchdogs=0' in phone
    assert 'present=/sys/bus/platform/drivers/qcom_scm' in phone
    print(json.dumps(dict(scenarios=len(trial),behavior_identical=True,diagnostics=['missing-discovery','unknown-uuid','uses-dt','platform-registration-error'],
                          platform_device=False,watchdog_armed=False,dsme_watchdogs=0,driver_calls_stop_on_probe=True,
                          gunyah_nowayout_set_by_driver=False,device_watchdog_validated=False),indent=2))
