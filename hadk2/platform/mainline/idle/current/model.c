// SPDX-License-Identifier: BSD-3-Clause-Clear
// Execute the extracted callback with a clock, two status rings and no real device.
#include <assert.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
typedef unsigned char u8;
enum { ATH11K_HW_WCN6855_HW20=4, ATH11K_HW_WCN6855_HW21=5,
       ATH11K_FLAG_RECOVERY=0, ATH11K_FLAG_CRASH_FLUSH, ATH11K_FLAG_UNREGISTERING };
struct timer_list {unsigned long next;};
struct napi_struct;
struct ath11k_base {
    unsigned hw_rev;
    struct { bool rxdma1_enable, supports_monitor, full_monitor_mode; int num_rxdma_per_pdev; } hw_params;
    bool marble_mon_idle;
    u8 mon_empty_polls;
    unsigned long dev_flags;
    struct timer_list mon_reap_timer;
};
static bool ath11k_ftm_mode, debugfs, marble_mon_idle, correct_board;
static unsigned long jiffies;
static int visits, legacy, deferred[2];
static int workload[2];
#define timer_container_of(p,t,m) ((struct ath11k_base *)((char *)(t)-offsetof(struct ath11k_base,m)))
#define IS_ENABLED(x) (debugfs)
#define READ_ONCE(x) (x)
#define WRITE_ONCE(x,v) ((x)=(v))
#define test_bit(b,p) ((*(p))&(1UL<<(b)))
#define msecs_to_jiffies(ms) (((ms)+3)/4)
#define mod_timer(t,x) ((t)->next=(x))
static bool of_machine_is_compatible(const char *s){return correct_board&&!strcmp(s,"xiaomi,marble");}
static int ath11k_dp_rx_process_mon_rings(struct ath11k_base *ab, int i,struct napi_struct *n,int budget){
    assert(!ab->marble_mon_idle && i==visits && !n && budget==128);
    visits++;legacy++;return 0;
}
#include "timer.inc"
static int ath11k_dp_rx_poll_mon_status(struct ath11k_base *ab,int i,struct napi_struct *n,int budget,bool *busy) {
    assert(ab->marble_mon_idle && i==visits && i<2 && !n && budget==128 && busy);
    visits++;
    int num_buffs_reaped=workload[i];
    budget=deferred[i]?0:(num_buffs_reaped>=128?0:127-num_buffs_reaped);
#include "status.inc"
    return num_buffs_reaped;
}
static int step(struct ath11k_base *ab, int a,int b){
    workload[0]=a; workload[1]=b;
    visits=0;legacy=0;
    ath11k_dp_service_mon_ring(&ab->mon_reap_timer);
    assert(visits==ab->hw_params.num_rxdma_per_pdev);
    assert(legacy==(ab->marble_mon_idle?0:visits));
    int dt=ab->mon_reap_timer.next-jiffies;
    jiffies=ab->mon_reap_timer.next;
    assert(dt==3||dt==5);return dt;
}
static void replay(const unsigned char (*samples)[2], unsigned nr) {
    unsigned fast=0,slow=0,streak=0,attempts=0;
    struct ath11k_base ab={.hw_rev=5,.hw_params={0,0,0,2}};
    ab.marble_mon_idle=ath11k_dp_marble_enabled(&ab);assert(ab.marble_mon_idle);
    for(unsigned i=0;i<nr;i++){
        unsigned a=samples[i][0],b=samples[i][1];
        attempts+=a+b;
        streak=a||b?0:streak+1;
        int dt=step(&ab,a,b);
        assert(dt==(streak>=4?5:3));
        if(dt==3)fast++;else slow++;
    }
    printf("rounds=%u|visits=%u|refills=%u|request10=%u|request20=%u\n",nr,2*nr,attempts,fast,slow);
}
#include "records.inc"
int main(void){
    unsigned eligible=0;
    for(unsigned k=0;k<512;k++){
        struct ath11k_base ab={.hw_rev=4,.hw_params={0,0,0,2}};
        marble_mon_idle=k&1;correct_board=k&2;debugfs=k&4;ath11k_ftm_mode=k&8;
        if(k&16)ab.hw_rev=1;
        if(k&32)ab.hw_params.rxdma1_enable=true;
        if(k&64)ab.hw_params.supports_monitor=true;
        if(k&128)ab.hw_params.full_monitor_mode=true;
        if(k&256)ab.hw_params.num_rxdma_per_pdev=1;
        ab.marble_mon_idle=ath11k_dp_marble_enabled(&ab);
        assert(ab.marble_mon_idle==(k==3));eligible+=ab.marble_mon_idle;
        for(int t=0;t<8;t++)assert(step(&ab,0,0)==(k==3&&t>=3?5:3));
    }
    correct_board=marble_mon_idle=true;debugfs=ath11k_ftm_mode=false;
    struct ath11k_base ab={.hw_rev=5,.hw_params={0,0,0,2}};
    ab.marble_mon_idle=ath11k_dp_marble_enabled(&ab);assert(ab.marble_mon_idle);
    for(int event=0;event<8;event++){
        for(int i=0;i<260;i++)assert(step(&ab,0,0)==(i<3?3:5));
        if(event<3)ab.dev_flags=1UL<<event;
        if(event==3||event==4)deferred[event-3]=1;
        assert(step(&ab,(event==5||event==7)?128:0,(event==6||event==7)?1:0)==3);
        assert(!ab.mon_empty_polls);
        deferred[0]=deferred[1]=0;ab.dev_flags=0;
    }
    jiffies=~0UL-1;
    for(int i=0;i<5;i++)assert(step(&ab,0,0)==(i<3?3:5));
    assert(ath11k_dp_rx_pktlog_start(&ab)==0 && !ab.mon_empty_polls && ab.mon_reap_timer.next-jiffies==3);
    printf("selection=512|allowed=%u|reset=8|wrap=1|resume=1|hz=250\n",eligible);
    replay(first,sizeof first/sizeof first[0]);replay(second,sizeof second/sizeof second[0]);
    return 0;
}
