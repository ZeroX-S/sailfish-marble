#!/usr/bin/env python3
"""Fault-inject both kgsl_open implementations. All device functions are memory stubs."""
import json, os, subprocess, sys, tempfile
from pathlib import Path

target = Path(sys.argv[1])
def extract(which):
    s = (target / (which + '.c')).read_text()
    i = s.index('static int kgsl_open(struct inode')
    return s[i:s.index('\n}', i) + 2].replace('kgsl_open(', which + '_open(')

harness = r'''
#include <stdint.h>
#include <stdbool.h>
#include <errno.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <assert.h>
struct file { void *private_data; };
struct inode { int minor; };
struct platform { struct { void *of_node; } dev; };
struct kgsl_device_private { struct kgsl_device *device; void *process_priv; };
struct ops { struct kgsl_device_private *(*device_private_create)(void); };
struct kgsl_device { struct platform *pdev; struct ops *ftbl; };
enum gate { good, missing, alloc, open_device, process, resume };
static int adreno, usage, gate, opened;
static const char *stage_logged;
#define iminor(p) ((p)->minor)
#define dev_err(...) ((void)0)
#define dev_err_ratelimited(dev,fmt,stage,rc) (stage_logged=(stage))
#define pr_err(...) ((void)0)
#define PTR_ERR(p) ((int)(intptr_t)(p))
#define IS_ERR(p) ((uintptr_t)(p) >= (uintptr_t)-4095)
#define kfree free
#define of_device_is_compatible(node,name) (adreno && !strcmp(name,"qcom,adreno"))
static struct kgsl_device_private *create(void) {
    return gate==alloc ? NULL : calloc(1,sizeof(struct kgsl_device_private));
}
static struct ops ops={create};
static struct platform platform;
static struct kgsl_device device={&platform,&ops};
static struct kgsl_device *kgsl_get_minor(unsigned minor) {
    assert(!minor);
    return gate==missing ? NULL : &device;
}
static int pm_runtime_get_sync(void *dev) {
    assert(dev);
    ++usage;
    return gate==resume ? -EIO : 1;
}
static int pm_runtime_resume_and_get(void *dev) {
    int rc=pm_runtime_get_sync(dev);
    if (rc<0) --usage;
    return rc<0 ? rc : 0;
}
static void pm_runtime_put(void *dev) { assert(dev); --usage; }
static int kgsl_open_device(struct kgsl_device *d) {
    assert(d==&device);
    if (gate==open_device) return -EAGAIN;
    ++opened;return 0;
}
static void kgsl_close_device(struct kgsl_device *d) { assert(d==&device); --opened; }
static void *kgsl_process_private_open(struct kgsl_device *d) {
    assert(d==&device);
    return gate==process ? (void *)(intptr_t)-EFAULT : (void *)d;
}
'''
main = r'''
int main(void) {
    int total=0,old_underflow=0,old_leak=0;
    for(int candidate=0;candidate<=1;++candidate) {
        for(adreno=0;adreno<=1;++adreno) for(gate=0;gate<=resume;++gate) {
            struct inode i={0};struct file f={0};
            stage_logged=NULL;opened=usage=0;
            int expected[]={0,-ENODEV,-ENOMEM,-EAGAIN,-EFAULT,adreno?0:-EIO};
            int rc=candidate ? candidate_open(&i,&f) : reference_open(&i,&f);
            assert(rc==expected[gate]);++total;
            if (rc) {
                assert(!f.private_data && !opened);
                if (candidate) {
                    assert(usage==0);
                    const char *stages[]={NULL,NULL,"alloc","open_device","process",NULL};
                    if (stages[gate]) assert(stage_logged && !strcmp(stages[gate],stage_logged));
                    else assert(!stage_logged);
                } else {
                    if (adreno && gate>=alloc && gate<=process) {assert(usage==-1);++old_underflow;}
                    else if(!adreno && gate==resume) {assert(usage==1);++old_leak;}
                    else assert(!usage);
                }
            } else {
                assert(usage==!adreno && opened==1 && f.private_data && !stage_logged);
                free(f.private_data);
            }
        }
    }
    assert(total==24 && old_leak==1 && old_underflow==3);
    printf("%d %d %d\n",total,old_underflow,old_leak);
}
'''
with tempfile.TemporaryDirectory() as tmp:
    inp, exe = Path(tmp)/'test.c', Path(tmp)/'test'
    inp.write_text('\n'.join([harness, extract('reference'), extract('candidate'), main]))
    subprocess.run([os.environ.get('CC','cc'),'-O1','-std=gnu11','-Wall','-Wextra','-Werror',
                    '-fsanitize=address,undefined','-fno-sanitize-recover=all',inp,'-o',exe],check=True)
    count, underflow, leak = map(int,subprocess.check_output([exe]).split())
    print(json.dumps(dict(cases=count, original_adreno_underflows=underflow,
                          original_other_resume_leak=leak, candidate_imbalances=0,
                          return_codes_preserved=True, actual_gpu_access=False),indent=2))
