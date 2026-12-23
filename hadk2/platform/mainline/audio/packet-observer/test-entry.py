#!/usr/bin/env python3
"""Exercise the literal observer callback and detach bodies under explicit OS seams."""
from pathlib import Path
import argparse
import subprocess
import tempfile

p = argparse.ArgumentParser()
p.add_argument('--cc', default='cc')
a = p.parse_args()
here = Path(__file__).resolve().parent
source = (here / 'marble_audio_packet_diag.c').read_text()
event = source[source.index('struct md_event {'):source.index('static struct md_event *records;')]
callback = source[source.index('static void notrace note_entry'):source.index('static int events_show')]
detach = source[source.index('static void detach(void)'):source.index('static int __init packet_diag_init')]
stop = source[source.index('static void stop_hooks(void)'):source.index('static ssize_t stop_write')]
assert 'ftrace_regs_set_' not in source and 'regmap_' not in source

model = r'''
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <pthread.h>
#include "packet-decode.h"
typedef uint32_t u32;
typedef uint64_t u64;
#define MD_RECORDS 16U
#define notrace
#define READ_ONCE(value) __atomic_load_n(&(value), __ATOMIC_RELAXED)
#define WRITE_ONCE(value, data) __atomic_store_n(&(value), (data), __ATOMIC_RELAXED)
struct ftrace_ops {int unused;};
struct ftrace_regs {unsigned long args[8];};
struct gpr_hdr {u32 word[6];};
struct gpr_resp_pkt {struct gpr_hdr hdr; void *payload; int payload_size;};
static struct ftrace_ops tx_ops, rx_ops;
static bool enabled, expired, args_present = true;
static u64 now = 10, deadline_ns = 100, salt = 19;
static u32 used, dropped, decode_errors, seen_tx, seen_rx;
static pthread_mutex_t record_lock = PTHREAD_MUTEX_INITIALIZER;
#define raw_spin_lock_irqsave(lock, flags) do {(flags)=0;assert(!pthread_mutex_lock(lock));} while (0)
#define raw_spin_unlock_irqrestore(lock, flags) do {(void)(flags);assert(!pthread_mutex_unlock(lock));} while (0)
static u64 ktime_get_mono_fast_ns(void) {return now;}
static bool ftrace_regs_has_args(struct ftrace_regs *r) {(void)r;return args_present;}
static unsigned long ftrace_regs_get_argument(struct ftrace_regs *r, unsigned n) {assert(n<8);return r->args[n];}
static u32 hash_64(u64 input, unsigned bits) {assert(bits==32);return (u32)(input^(input>>32));}
struct region {const void *start;size_t size;};
static struct region regions[4];
static int copy_from_kernel_nofault(void *out, const void *input, size_t bytes)
{
 unsigned i;
 for(i=0;i<4;i++) {
  uintptr_t begin=(uintptr_t)regions[i].start, at=(uintptr_t)input;
  if(begin && at>=begin && at-begin<=regions[i].size && bytes<=regions[i].size-(at-begin)) {
   memcpy(out,input,bytes);return 0;
  }
 }
 return -1;
}
EVENT_STRUCT
static struct md_event storage[MD_RECORDS], *records=storage;
CALLBACK_BODY

static bool tx_registered, rx_registered, tx_filter_initialized, rx_filter_initialized;
static void *directory, *tx_owner_pin, *rx_owner_pin;
static unsigned unregistered, filters_freed, pins_released, frees;
static int unregister_ftrace_function(struct ftrace_ops *ops) {(void)ops;unregistered++;return 0;}
static void ftrace_free_filter(struct ftrace_ops *ops) {(void)ops;filters_freed++;}
static void debugfs_remove(void *d) {(void)d;}
static void symbol_put_addr(void *pin) {assert(pin);pins_released++;}
static void kvfree(void *data) {if(data)frees++;}
static pthread_mutex_t control_lock = PTHREAD_MUTEX_INITIALIZER;
#define mutex_lock(lock) assert(!pthread_mutex_lock(lock))
#define mutex_unlock(lock) assert(!pthread_mutex_unlock(lock))
STOP_BODY
DETACH_BODY

static struct {u32 h[6],data[11];} tx;
static u32 rx_data[8];
static struct gpr_resp_pkt rx;
static struct ftrace_regs tx_regs, rx_regs;
static unsigned groups;
static void reset(void)
{
 memset(&tx,0,sizeof tx);memset(&rx,0,sizeof rx);memset(rx_data,0,sizeof rx_data);
 memset(storage,0,sizeof storage);used=dropped=decode_errors=seen_tx=seen_rx=0;
 enabled=true;expired=false;args_present=true;now=10;deadline_ns=100;
 tx.h[0]=(68U<<8)|96;tx.h[1]=0x204;tx.h[2]=17;tx.h[3]=31;tx.h[4]=0x25800001;tx.h[5]=MD_TX_OPCODE;
 tx.data[0]=0xdeadbeef;tx.data[1]=0xfffffff0;tx.data[2]=44;tx.data[3]=9600;
 memcpy(rx.hdr.word,tx.h,sizeof tx.h);rx.hdr.word[0]=(56U<<8)|96;rx.hdr.word[2]=31;rx.hdr.word[3]=17;rx.hdr.word[5]=MD_RX_OPCODE;
 memcpy(rx_data,tx.data,3*sizeof(u32));rx.payload=rx_data;rx.payload_size=32;
 tx_regs=(struct ftrace_regs){.args={[1]=(unsigned long)&tx}};
 rx_regs=(struct ftrace_regs){.args={[0]=(unsigned long)&rx}};
 regions[0]=(struct region){&tx,sizeof tx};regions[1]=(struct region){&rx,sizeof rx};regions[2]=(struct region){rx_data,sizeof rx_data};
 groups++;
}
static void send_tx(void) {packet_entry(0,0,&tx_ops,&tx_regs);}
static void send_rx(void) {packet_entry(0,0,&rx_ops,&rx_regs);}
static void *thread(void *unused) {unsigned i;(void)unused;for(i=0;i<1000;i++)send_tx();return NULL;}
int main(void)
{
 unsigned i;pthread_t threads[4];
 reset();enabled=false;send_tx();assert(used==0&&decode_errors==0&&seen_tx==0);
 reset();now=100;send_tx();assert(expired&&!enabled&&used==0);
 reset();packet_entry(0,0,&tx_ops,NULL);assert(decode_errors==1&&used==0);
 reset();args_present=false;send_tx();assert(decode_errors==1&&used==0);
 reset();tx_regs.args[1]=1;send_tx();assert(decode_errors==1&&used==0);
 reset();tx.h[5]=0;send_tx();assert(decode_errors==0&&used==0&&seen_tx==1);
 reset();tx.h[0]=(1U<<8)|96;send_tx();assert(decode_errors==1&&used==0);
 reset();send_tx();assert(used==1&&decode_errors==0&&seen_tx==1&&seen_rx==0);
 assert(records[0].kind==1&&records[0].src==17&&records[0].dst==31&&records[0].token==0x25800001&&records[0].length==9600);
 assert(records[0].address_id==hash_64(UINT64_C(0xfffffff0deadbeef)^salt,32));
 reset();rx_data[3]=0x80000002;rx_data[7]=9;send_rx();assert(used==1&&decode_errors==0&&seen_rx==1&&seen_tx==0);
 assert(records[0].kind==2&&records[0].status==0x80000002&&records[0].md_status==9&&records[0].length==9600);
 reset();rx.payload_size=31;send_rx();assert(used==0&&decode_errors==1);
 reset();rx.payload=(void *)1;send_rx();assert(used==0&&decode_errors==1);
 reset();regions[1].size=24;send_rx();assert(used==0&&decode_errors==1);
 reset();for(i=0;i<MD_RECORDS+4;i++)send_tx();assert(used==MD_RECORDS&&dropped==1&&!enabled);
 reset();for(i=0;i<4;i++)assert(!pthread_create(&threads[i],NULL,thread,NULL));
 for(i=0;i<4;i++)assert(!pthread_join(threads[i],NULL));
 assert(used==MD_RECORDS&&!enabled&&dropped>=1&&dropped<=4);
 for(i=0;i<used;i++)assert(records[i].length==9600&&records[i].token==0x25800001);
 /* Failure unwind must never free an uninitialized ftrace filter. */
 enabled=true;detach();groups++;assert(!enabled&&unregistered==0&&filters_freed==0);
 tx_filter_initialized=true;detach();groups++;assert(filters_freed==1&&unregistered==0);
 rx_filter_initialized=true;tx_registered=true;rx_registered=true;
 tx_owner_pin=&tx;rx_owner_pin=&rx;detach();groups++;
 assert(unregistered==2&&filters_freed==3&&pins_released==2);
 printf("packet_entry_fixture=ready|groups=%u|literal_callback_and_detach=1|nofault_seams=explicit|bounded_concurrent_writers=pass|PCM_dereference=forbidden|IPMODIFY=absent\n",groups);
 return 0;
}
'''
model = model.replace('EVENT_STRUCT', event).replace('CALLBACK_BODY', callback).replace('DETACH_BODY', detach).replace('STOP_BODY', stop)
with tempfile.TemporaryDirectory(prefix='marble-packet-entry.') as temporary:
    out = Path(temporary)
    (out / 'test.c').write_text(model)
    subprocess.run([a.cc, '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror',
                    '-fsanitize=address,undefined', '-fno-omit-frame-pointer', '-pthread',
                    '-I', str(here), str(out / 'test.c'), '-o', str(out / 'test')], check=True)
    subprocess.run([str(out / 'test')], check=True)
