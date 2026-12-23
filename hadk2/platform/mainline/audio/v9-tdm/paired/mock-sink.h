/* Host-only model of graph traversal and APM send. Use actual driver's encoder. */
#undef static_assert
#define static_assert(expr) _Static_assert(expr, #expr)
#define WRITE_ONCE(p,v) ((p)=(v))
#define EXPORT_SYMBOL_GPL(x)
#define MODULE_ID_TDM_SINK 0x0700100e
#define APM_CMD_SET_CFG 0x01001006
#define list_for_each_entry(it,head,member) for ((it)=*(head); (it); (it)=(it)->next)
typedef uint32_t u32;
struct audioreach_module { u32 module_id, instance_id, hw_interface_idx; struct audioreach_module *next; };
struct audioreach_container { struct audioreach_module *modules_list; struct audioreach_container *next; };
struct audioreach_sub_graph { struct audioreach_container *container_list; struct audioreach_sub_graph *next; };
struct audioreach_graph_info { struct audioreach_sub_graph *sg_list; };
struct q6apm { struct { struct device dev; } *gdev; int result, lock, wait; };
struct q6apm_graph { struct audioreach_graph_info *info; struct q6apm *apm; };
struct audioreach_module_config { unsigned sample_rate, bit_width, tdm_slot_width, tdm_nslots; };
static bool oom;
static int send_error, calls;
static unsigned char msg[48];
static void *audioreach_alloc_apm_cmd_pkt(int size, uint32_t opcode, uint32_t token) {
    assert(size==32 && opcode==APM_CMD_SET_CFG && !token);
    if (oom) return ERR_PTR(-ENOMEM);
    return __audioreach_alloc_pkt(size, opcode, token, 1, 1, true);
}
static int send_cfg(struct gpr_pkt *pkt) {
    assert(pkt->hdr.pkt_size==GPR_HDR_SIZE+sizeof(msg));
    memcpy(msg,pkt->payload,sizeof(msg));
    calls++;
    return send_error;
}
#define audioreach_send_cmd_sync(d,g,res,lock,port,wait,pkt,op) ((void)(g),send_cfg(pkt))
