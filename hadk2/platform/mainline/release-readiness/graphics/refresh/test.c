// SPDX-License-Identifier: GPL-2.0-only
/* Hardware and DRM object storage are fake. The tested callbacks are extracted
 * from the pinned, patched tree, including the vendor LP table and delays. */
#include <assert.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdio.h>
#include <stddef.h>
#include <string.h>
#include <stdbool.h>
#include <sys/types.h>
#include <errno.h>

#define ARRAY_SIZE(x) (sizeof(x)/sizeof((x)[0]))
#define container_of(ptr,type,field) ((type *)((char *)(ptr)-offsetof(type,field)))
#define container_of_const container_of
#define check_mul_overflow __builtin_mul_overflow
#define DIV_ROUND_CLOSEST_ULL(a,b) (((a)+(b)/2)/(b))
#define mul_u32_u32(a,b) ((uint64_t)(a)*(b))
#define KHZ2PICOS(k) (1000000000UL/(k))
#define DRM_MODE_TYPE_DRIVER (1U<<6)
#define DRM_MODE_TYPE_PREFERRED (1U<<3)
#define DRM_MODE_FLAG_INTERLACE (1U<<4)
#define DRM_MODE_FLAG_DBLSCAN (1U<<5)
#define DRM_MODE_FLAG_3D_MASK (31U<<14)
typedef uint8_t u8;
struct list_head {struct list_head *next,*prev;};
struct drm_display_mode {
    char name[32];
    int clock,hdisplay,hsync_start,hsync_end,htotal,hskew;
    int vdisplay,vsync_start,vsync_end,vtotal,vscan,width_mm,height_mm,picture_aspect_ratio;
    unsigned int flags,type;
    struct list_head head;
};
struct device_node {int panel,enabled,length;};
static int board;
static bool of_machine_is_compatible(const char *name)
{
    assert(!strcmp(name,"xiaomi,marble"));
    return board;
}
static bool of_device_is_compatible(const struct device_node *n,const char *name)
{
    assert(!strcmp(name,"xiaomi,marble-m16t-36-0d-0b"));
    return n->panel;
}
static bool of_find_property(const struct device_node *n,const char *key,int *len)
{
    assert(!strcmp(key,"xiaomi,marble-full-modeset-rates"));
    *len=n->length;
    return n->enabled;
}
#include "modes.inc"

struct device {int dummy;};
struct drm_crtc {int dummy;};
struct drm_encoder {int dummy;};
struct drm_bridge {struct drm_encoder *encoder;};
struct drm_bridge_state {int dummy;};
struct drm_connector_state {int dummy;};
struct drm_crtc_state {struct drm_display_mode mode,adjusted_mode;bool self_refresh_active;};
struct drm_atomic_commit {struct drm_crtc *crtc;struct drm_crtc_state *state;};
struct drm_panel {struct device *dev;bool enabled,prepared;};
struct drm_display_info {int width_mm,height_mm;};
struct drm_connector {struct device *dev;struct drm_display_info display_info;struct list_head modes;};
enum drm_mode_status {MODE_OK,MODE_BAD};
static struct drm_crtc *drm_atomic_get_new_crtc_for_encoder(struct drm_atomic_commit *c,struct drm_encoder *e)
{
    return c->crtc;
}
static struct drm_crtc_state *drm_atomic_get_new_crtc_state(struct drm_atomic_commit *c,struct drm_crtc *crtc)
{
    assert(crtc && crtc==c->crtc);
    return c->state;
}
#define list_for_each_entry(pos,l,m) \
    for (struct list_head *item=(l)->next;item!=(l) && ((pos)=container_of(item,struct drm_display_mode,m),1);item=item->next)
static void init_list(struct list_head *l){l->prev=l->next=l;}
static void drm_mode_probed_add(struct drm_connector *c,struct drm_display_mode *m)
{
    struct list_head *l=&c->modes;
    m->head.next=l;m->head.prev=l->prev;l->prev->next=&m->head;l->prev=&m->head;
}
static int alloc_index,oom_at,live;
static struct drm_display_mode pool[2];
static struct drm_display_mode *drm_mode_duplicate(struct device *d,const struct drm_display_mode *m)
{
    assert(alloc_index<2);
    if (++alloc_index==oom_at) return NULL;
    live++;
    pool[alloc_index-1]=*m;
    return &pool[alloc_index-1];
}
static void drm_mode_destroy(struct device *d,struct drm_display_mode *m)
{
    assert(live>0 && m==pool);
    live--;
}
#include "sde.inc"

struct regulator_bulk_data {int consumer;};
struct drm_dsc_config {int dummy;};
struct gpio_desc {int dummy;};
struct drm_dsc_picture_parameter_set {int valid;};
struct mipi_dsi_msg {int channel,type,flags;size_t tx_len;const void *tx_buf;};
struct mipi_dsi_host;
struct fake_ops {ssize_t (*transfer)(struct mipi_dsi_host *,const struct mipi_dsi_msg *);};
struct mipi_dsi_host {struct fake_ops *ops;};
struct mipi_dsi_device {struct device dev;struct mipi_dsi_host *host;int channel;};
#define MIPI_DSI_DCS_LONG_WRITE 0x39
#define MIPI_DSI_MSG_USE_LPM 2
static int fail_at,cut_at,tx,lp,hs,pps,delay,reset,rails,shutdowns,errors,rc;
static void msleep(int ms){delay+=ms;}
static void usleep_range(int lo,int hi){assert(lo>=1000 && lo<=hi);}
#define dev_err(dev,...) do { (void)(dev);errors++; } while (0)
static void gpiod_set_value_cansleep(struct gpio_desc *pin,int level){reset=level;}
static int regulator_enable(int n)
{
    assert(rails==n);
    if (fail_at==-(n+1))return -EIO;
    rails++;
    return 0;
}
static void regulator_disable(int n){assert(rails==n+1);rails--;}
static void regulator_bulk_disable(size_t n,struct regulator_bulk_data *arr)
{
    assert(rails==3 && n==3 && reset);
    rails=0;
}
static void drm_dsc_pps_payload_pack(struct drm_dsc_picture_parameter_set *msg,struct drm_dsc_config *cfg)
{
    assert(lp==26 && !hs && !pps);msg->valid=1;
}
static int mipi_dsi_picture_parameter_set(struct mipi_dsi_device *d,struct drm_dsc_picture_parameter_set *msg)
{
    assert(msg->valid==1 && !reset && rails==3 && delay==140);
    pps++;
    return fail_at==-4 ? -EIO : 0;
}
static ssize_t simulated(struct mipi_dsi_host *h,const struct mipi_dsi_msg *m)
{
    assert(m->channel==0 && m->type==0x39 && m->tx_len>=2 && !reset && rails==3);
    const u8 *b=m->tx_buf;
    tx++;
    if(m->flags==MIPI_DSI_MSG_USE_LPM){
        assert(!hs && !pps && ++lp<=26);
        if(lp==9) assert(m->tx_len==2 && b[0]==0x6c && b[1]==2);
        if(lp==26)assert(b[0]==0x29);
    }else{
        assert(!m->flags && lp==26 && pps==1 && delay==168 && ++hs==1 && m->tx_len==2);
        assert(b[0]==0x6c && b[1]==0);
    }
    if(tx==fail_at)return -EIO;
    if(tx==cut_at)return m->tx_len-1;
    return (m->tx_len+7)&~3U;
}
#define xiaomi_m16t_on(x) (abort(),0)
#define xiaomi_m16t_off(x) (shutdowns++,0)
#define mipi_dsi_compression_mode(d,on) (abort(),0)
#include "prepare.inc"
static void drm_panel_prepare(struct drm_panel *p)
{
    assert(!p->prepared && !p->enabled);
    rc=xiaomi_m16t_prepare(p);
    p->prepared=rc==0;
}
static void drm_panel_enable(struct drm_panel *p)
{
    assert(p->prepared && !p->enabled && rails==3 && !reset);
    p->enabled=true;
}
static void drm_panel_disable(struct drm_panel *p)
{
    assert(p->enabled);p->enabled=false;
}
static void drm_panel_unprepare(struct drm_panel *p)
{
    assert(!p->enabled && p->prepared && xiaomi_m16t_unprepare(p)==0);
    p->prepared=false;
}
#include "callbacks.inc"

static void check_modes(void)
{
    struct device_node n;
    int matched=0;
    assert(!marble_m16t_dual(NULL));
    for(int i=0;i<16;i++){
        board=i&1;n.panel=i&2;n.enabled=i&4;n.length=i&8;
        bool v=marble_m16t_dual(&n);
        assert(v==(i==7)); matched+=v;
    }
    assert(matched==1);
    for(int i=0;i<2;i++){
        const struct drm_display_mode *ref=&marble_m16t_modes[i];
        assert(drm_mode_vrefresh(ref)==(i?60:120));
        assert(marble_m16t_index(ref)==i && m16t_mode_valid(NULL,NULL,ref)==MODE_OK);
        assert(ref->vtotal==(2432<<i) && ref->vsync_start-ref->vdisplay==(i?2448:16));
        assert(ref->htotal==1196 && ref->clock==349040 && ref->vtotal-ref->vsync_start==16);
        assert(!strcmp(ref->name,i?"1080x2400x60vid":"1080x2400x120vid"));
        struct drm_display_mode m;
        struct drm_crtc_state state={.mode=*ref,.adjusted_mode=*ref};
        assert(!m16t_atomic_check(NULL,NULL,&state,NULL));
#define MUTATE(field) do { \
        m=*ref; m.field++; assert(m16t_mode_valid(NULL,NULL,&m)==MODE_BAD); \
        state.adjusted_mode=m;assert(m16t_atomic_check(NULL,NULL,&state,NULL)==-EINVAL); \
        state.adjusted_mode=*ref;state.mode=m;assert(m16t_target(&state)<0);state.mode=*ref; \
    } while(0)
        MUTATE(clock);MUTATE(hdisplay);MUTATE(hsync_start);MUTATE(hsync_end);MUTATE(htotal);
        MUTATE(hskew);MUTATE(vdisplay);MUTATE(vsync_start);MUTATE(vsync_end);MUTATE(vtotal);
        MUTATE(vscan);MUTATE(flags);MUTATE(picture_aspect_ratio);
        state.adjusted_mode=marble_m16t_modes[1-i];
        assert(m16t_target(&state)==-EINVAL);
        state.adjusted_mode=*ref;state.self_refresh_active=true;assert(m16t_target(&state)<0);
    }
    assert(marble_m16t_index(&xiaomi_m16t_0b_mode)==0 && marble_m16t_index(&xiaomi_m16t_mode)<0);
    assert(!tx && !rails && !pps);
    puts("timings=120,60|board_combinations=16|enabled=1|field_mutations=26|side_effects=0");
}
static void check_sde(void)
{
    struct drm_connector c={0};
    char buf[512]={0},tiny[512];
    init_list(&c.modes);
    for(int i=1;i<=2;i++){
        alloc_index=0;oom_at=i;
        assert(!m16t_get_modes(NULL,&c) && !live && c.modes.next==&c.modes);
    }
    assert(dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,true,true)<0);
    alloc_index=0;oom_at=0;
    assert(m16t_get_modes(NULL,&c)==2 && live==2);
    assert(c.display_info.width_mm==70 && c.display_info.height_mm==154);
    int n=dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,true,true);
    assert(n>0 && n==(int)strlen(buf));
    printf("sde_bytes=%d\n%s",n,buf);
    for(int k=0;k<=n;k++){
        memset(tiny,'!',sizeof(tiny));
        assert(dpu_sde_format_modes(tiny,k,&c.modes,false,true,true)==-ENOSPC);
        assert(tiny[k]=='!');
    }
    assert(dpu_sde_format_modes(tiny,n+1,&c.modes,false,true,true)==n && !strcmp(buf,tiny));
    assert(dpu_sde_format_modes(buf,sizeof(buf),&c.modes,true,true,true)<0);
    assert(dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,false,true)<0);
    assert(dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,true,false)<0);
    for(int i=0;i<2;i++){
        struct drm_display_mode saved=pool[i];
        pool[i].name[0]='X';assert(dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,true,true)<0);
        pool[i]=saved;pool[i].type^=DRM_MODE_TYPE_PREFERRED;
        assert(dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,true,true)<0);
        pool[i]=saved;
    }
    init_list(&c.modes);drm_mode_probed_add(&c,&pool[1]);drm_mode_probed_add(&c,&pool[0]);
    assert(dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,true,true)<0);
    init_list(&c.modes);drm_mode_probed_add(&c,&pool[0]);
    assert(dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,true,true)<0);
    struct drm_display_mode third=pool[0];
    drm_mode_probed_add(&c,&third);assert(dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,true,true)<0);
    init_list(&c.modes);drm_mode_probed_add(&c,&pool[0]);drm_mode_probed_add(&c,&pool[1]);drm_mode_probed_add(&c,&third);
    assert(dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,true,true)<0);
    init_list(&c.modes);strcpy(pool[0].name,"1080x2400");drm_mode_probed_add(&c,&pool[0]);
    int legacy=dpu_sde_format_modes(buf,sizeof(buf),&c.modes,false,true,false);
    assert(legacy>0);
    printf("legacy_bytes=%d\n%s",legacy,buf);
    printf("short_buffers=%d|partial_lists=0|allocation_failures=2\n",n+1);
}

static struct fake_ops ops={.transfer=simulated};
static struct mipi_dsi_host host={.ops=&ops};
static struct mipi_dsi_device dsi={.host=&host};
static struct xiaomi_m16t x={
    .panel={.dev=&dsi.dev},.dsi=&dsi,.panel_0b=true,.dual=true,.target=-EINVAL,
    .supplies={{0},{1},{2}}
};
static struct xiaomi_m16t_bridge b={.ctx=&x};
static struct drm_crtc crtc;
static struct drm_crtc_state s;
static struct drm_atomic_commit c={.crtc=&crtc,.state=&s};

static void cycle(int index,int fail,int cut)
{
    assert(!rails && !x.panel.enabled && !x.panel.prepared && x.target==-EINVAL);
    lp=hs=tx=pps=delay=shutdowns=errors=0;
    reset=1;rc=1234;fail_at=fail;cut_at=cut;
    s.mode=s.adjusted_mode=marble_m16t_modes[index];
    assert(m16t_atomic_check(&b.bridge,NULL,&s,NULL)==0 && x.target<0 && !tx);
    m16t_atomic_pre_enable(&b.bridge,&c);
    m16t_atomic_enable(&b.bridge,&c);
    if(fail || cut){
        assert(rc==-EIO && !x.panel.prepared && !x.panel.enabled && !rails && reset);
        if(fail>0 || cut)assert(tx==(cut?cut:fail) && errors==1);
        if(fail==-4)assert(pps==1 && hs==0 && errors==1);
    }else{
        assert(rc==0 && !errors && x.panel.enabled && x.panel.prepared && rails==3);
        assert(tx==26+index && hs==index && pps==1 && lp==26);
        assert(x.target==index);
    }
    m16t_atomic_disable(&b.bridge,&c);
    m16t_atomic_post_disable(&b.bridge,&c);
    assert(shutdowns==!(fail || cut));
    assert(!rails && !x.panel.enabled && !x.panel.prepared && x.target<0 && reset);
}
int main(void)
{
    check_modes();check_sde();
    s.mode=s.adjusted_mode=marble_m16t_modes[0];
    s.adjusted_mode.clock++;
    m16t_atomic_pre_enable(&b.bridge,&c);m16t_atomic_enable(&b.bridge,&c);
    assert(!tx && !x.panel.prepared && !x.panel.enabled && !rails && x.target<0 && errors==1);
    c.crtc=NULL;m16t_atomic_pre_enable(&b.bridge,&c);assert(x.target<0 && !tx && !rails);c.crtc=&crtc;
    for(int i=0;i<64;i++){cycle(0,0,0);cycle(1,0,0);cycle(0,0,0);}
    int faults=0;
    for(int i=0;i<2;i++){
        for(int k=1;k<=26+i;k++){
            cycle(i,k,0);cycle(1-i,0,0);
            cycle(i,0,k);cycle(i,0,0);faults+=2;
        }
        for(int k=1;k<=4;k++){cycle(i,-k,0);cycle(1-i,0,0);faults++;}
    }
    assert(faults==114);
    x.dual=false;tx=lp=hs=pps=delay=0;
    assert(xiaomi_m16t_prepare(&x.panel)==0 && lp==26 && !hs && tx==26 && pps==1);
    assert(xiaomi_m16t_unprepare(&x.panel)==0 && !rails && reset);
    puts("round_trips=64|mode_prepares=192|injected_errors=114|recovered=114|default_extra_hs=0");
    puts("model=pass|hardware_calls=0");
    return 0;
}
