// Userspace harness for literal driver functions. No I/O besides stdout.
#include <assert.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdbool.h>
#include <string.h>

typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
#define GPR_HDR_SIZE 24
#define __packed __attribute__((packed))
#define ALIGN(n, a) (((n)+(a)-1)&~((a)-1))
#define struct_size(p,f,n) (sizeof(*(p)) + sizeof((p)->f[0])*(n))
#define BIT(n) (1U << (n))
#define GENMASK(h,l) ((~0U << (l)) & (~0U >> (31 - (h))))
#define IS_ERR(x) ((uintptr_t)(x)>=(uintptr_t)-4095)
#define PTR_ERR(x) ((intptr_t)(x))
#define __free(x) __attribute__((cleanup(release_pkt)))
#define TERTIARY_TDM_RX_0 56
#define PCM_CHANNEL_FL 1
#define PCM_CHANNEL_FR 2
#define PCM_CHANNEL_LS 4
#define PCM_CHANNEL_RS 5
#define SND_SOC_DAIFMT_FORMAT_MASK 0xf
#define SND_SOC_DAIFMT_BP_FP 0x1000
#define SND_SOC_DAIFMT_BC_FC 0x4000
#define SND_SOC_DAIFMT_CLOCK_PROVIDER_MASK 0xf000
#define SND_SOC_DAIFMT_INV_MASK 0x0f00
#define SND_SOC_DAIFMT_NB_NF 0
#define SND_SOC_DAIFMT_NB_IF 0x200
#define SND_SOC_DAIFMT_IB_IF 0x400
#define SND_SOC_DAIFMT_I2S 1
#define SND_SOC_DAIFMT_DSP_A 4
#define SND_SOC_DAIFMT_DSP_B 5
#define dev_info(...) ((void)0)
#define READ_ONCE(x) (x)
struct snd_codec { int unused; };
#define AR_PCM_MAX_NUM_CHANNEL 16
struct gpr_pkt { u8 hdr[GPR_HDR_SIZE]; u8 payload[]; };
struct q6apm_graph { u32 id; void *apm, *dev; };
struct audioreach_module { u32 instance_id, module_id, sd_line_idx, hw_interface_type,
                                  hw_interface_idx, data_format; };
static int oom, tx_count, tx_error, live, change_mode;
static size_t len;
static u8 packet[160];
static void release_pkt(struct gpr_pkt **p)
{
    if (!IS_ERR(*p)) {
        free(*p);
        --live;
    }
}
#include "types.h"
static struct gpr_pkt *audioreach_alloc_apm_cmd_pkt(int n, unsigned op, unsigned token)
{
    assert(op == APM_CMD_SET_CFG && token == 0 && n >= 0 && (size_t)n <= sizeof(packet));
    if (oom)
        return (void *)(intptr_t)-ENOMEM;
    struct gpr_pkt *p = calloc(1, GPR_HDR_SIZE + APM_CMD_HDR_SIZE + n);
    assert(p);
    ++live;
    if (change_mode)
        marble_tdm_endpoint = 0;
    len = n;
    ((struct apm_cmd_header *)p->payload)->payload_size = len;
    return p;
}
static int q6apm_send_cmd_sync(void *apm, const struct gpr_pkt *p, unsigned flags)
{
    assert(!flags && apm && live == 1);
    assert(((struct apm_cmd_header *)p->payload)->payload_size == len);
    memcpy(packet, p->payload + APM_CMD_HDR_SIZE, len);
    ++tx_count;
    return tx_error;
}
#include "functions.h"

static void show(const char *name)
{
    printf("%s ", name);
    for (size_t i = 0; i < len; ++i)
        printf("%02x", packet[i]);
    putchar('\n');
}
static void send_one(struct q6apm_graph *g, struct audioreach_module *m,
                     struct audioreach_module_config *c, int current)
{
    tx_count = 0;
    int rc = current ? audioreach_tdm_set_media_format(g, m, c) :
        old_tdm_set_media_format(g, m, c);
    assert(!live && tx_count == !oom && rc == (oom ? -ENOMEM : tx_error));
}
static void unchanged(struct q6apm_graph g, struct audioreach_module m,
                      struct audioreach_module_config c)
{
    u8 saved[sizeof(packet)];
    assert(!marble_music_sink(&g, &m, &c));
    send_one(&g, &m, &c, 0);
    size_t n = len;
    memcpy(saved, packet, n);
    for (unsigned int mode = 0; mode <= 2; ++mode) {
        marble_tdm_endpoint = mode;
        send_one(&g, &m, &c, 1);
        assert(len == n && !memcmp(saved, packet, n));
    }
}

int main(void)
{
    struct q6apm_graph g = {.id=56, .apm=&g};
    struct audioreach_module m = {.module_id=MODULE_ID_TDM_SINK, .instance_id=0x6061,
        .hw_interface_idx=2, .data_format=1};
    struct audioreach_module_config c = {.sample_rate=96000, .num_channels=2, .bit_width=32,
        .fmt=0x1004, .tdm_slot_mask=3, .tdm_nslots=4, .tdm_slot_width=32};
    audioreach_set_default_channel_mapping(c.channel_map, 2);
    assert(marble_tdm_endpoint == 2 && marble_music_sink(&g, &m, &c));
    struct audioreach_module mf = {.instance_id=0x6060};
    assert(!audioreach_mfc_set_media_format(&g, &mf, &c) && !live);
    show("mfc");
    send_one(&g,&m,&c,0);
    show("native9");
    for (unsigned mode=0; mode <= 2; ++mode) {
        marble_tdm_endpoint=mode;
        send_one(&g,&m,&c,1);
        show((const char *[]){"mode0","mode1","mode2"}[mode]);
        oom=1;
        send_one(&g,&m,&c,1);
        oom=0;
        tx_error=-ETIMEDOUT;
        send_one(&g,&m,&c,1);
        tx_error=0;
    }
    change_mode=1;
    send_one(&g,&m,&c,1);
    show("inflight");
    change_mode=0;
    send_one(&g,&m,&c,1);
    show("next");
    int cases=0;
#define OTHER(expr) do { struct q6apm_graph x=g; struct audioreach_module y=m; \
    struct audioreach_module_config z=c; expr; unchanged(x,y,z); ++cases; } while (0)
    OTHER(x.id=57); OTHER(y.module_id=MODULE_ID_TDM_SOURCE); OTHER(y.instance_id=0x428f);
    OTHER(y.sd_line_idx=1); OTHER(y.sd_line_idx=2); OTHER(y.sd_line_idx=3);
    OTHER(y.hw_interface_type=1); OTHER(y.hw_interface_idx=1); OTHER(y.data_format=0);
    OTHER(z.tdm_nslots=8); OTHER(z.tdm_slot_width=16); OTHER(z.tdm_slot_mask=7);
    OTHER(z.tdm_slot_mask=0); OTHER(z.sample_rate=48000); OTHER(z.bit_width=24);
    OTHER(z.channel_map[0]=2); OTHER(z.channel_map[1]=1); OTHER(z.num_channels=1);
    OTHER(z.num_channels=3); OTHER(z.num_channels=4); OTHER(z.fmt=0x4004);
    OTHER(z.fmt=0x1005); OTHER(z.fmt=0x1001); OTHER(z.fmt=0x1204); OTHER(z.fmt=0x1404);
    printf("untouched %d\n", cases * 3);
    return 0;
}
