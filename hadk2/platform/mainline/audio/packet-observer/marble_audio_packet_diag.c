// SPDX-License-Identifier: GPL-2.0-only
/* Temporary read-only APM control-packet observer; never dereference PCM. */
#include <linux/module.h>
#include <linux/ftrace.h>
#include <linux/debugfs.h>
#include <linux/seq_file.h>
#include <linux/slab.h>
#include <linux/uaccess.h>
#include <linux/of.h>
#include <linux/random.h>
#include <linux/hash.h>
#include <linux/timekeeping.h>
#include <linux/soc/qcom/apr.h>
#include "audioreach.h"
#include "packet-decode.h"

#if !defined(CONFIG_ARM64) || !defined(CONFIG_DYNAMIC_FTRACE_WITH_ARGS)
#error This diagnostic is only qualified for the pinned ARM64 ftrace-args ABI
#endif

#define MD_RECORDS 32768U
struct md_event {
	u64 ns;
	u32 kind, src, dst, token, address_id, map, length, status, md_status, flags;
	u32 src_domain, dst_domain;
};
static struct md_event *records;
static DEFINE_RAW_SPINLOCK(record_lock);
static DEFINE_MUTEX(control_lock);
static u32 used, dropped, decode_errors;
static u32 seen_tx, seen_rx;
static bool enabled, expired;
static u64 deadline_ns, salt;
static unsigned int duration_ms = 180000;
module_param(duration_ms, uint, 0400);
MODULE_PARM_DESC(duration_ms, "Hard collection deadline, 1000..600000 ms from load");
static struct dentry *directory;
static struct ftrace_ops tx_ops, rx_ops;
static void *tx_owner_pin, *rx_owner_pin;
static bool tx_registered, rx_registered;
static bool tx_filter_initialized, rx_filter_initialized;
/* Standalone ftrace ops have no trace_array private pointer and cannot use
 * :mod: commands. Deployment requires each exact name to be uniquely present
 * in available_filter_functions with its pinned apr/snd_q6apm owner. */
static char tx_filter[] = "gpr_send_port_pkt";
static char rx_filter[] = "graph_callback";

static void notrace note_entry(int tx)
{
	unsigned long irqflags;
	raw_spin_lock_irqsave(&record_lock, irqflags);
	if (tx)
		seen_tx++;
	else
		seen_rx++;
	raw_spin_unlock_irqrestore(&record_lock, irqflags);
}

static void notrace decode_failure(void)
{
	unsigned long irqflags;
	raw_spin_lock_irqsave(&record_lock, irqflags);
	decode_errors++;
	raw_spin_unlock_irqrestore(&record_lock, irqflags);
}

static void notrace packet_entry(unsigned long ip, unsigned long parent_ip,
				struct ftrace_ops *ops, struct ftrace_regs *fregs)
{
	u32 header[6], payload[MD_TX_BYTES / 4];
	struct gpr_resp_pkt response;
	struct md_decoded decoded;
	struct md_event event;
	const void *pointer;
	unsigned int bytes;
	unsigned long irqflags;
	int tx = ops == &tx_ops, result;
	u64 now;

	(void)ip; (void)parent_ip;
	if (!READ_ONCE(enabled))
		return;
	now = ktime_get_mono_fast_ns();
	if (now >= deadline_ns) {
		WRITE_ONCE(expired, true);
		WRITE_ONCE(enabled, false);
		return;
	}
	note_entry(tx);
	if (!fregs || !ftrace_regs_has_args(fregs)) {
		decode_failure();
		return;
	}
	pointer = (void *)ftrace_regs_get_argument(fregs, tx ? 1 : 0);
	if (copy_from_kernel_nofault(header, pointer, sizeof(header))) {
		decode_failure();
		return;
	}
	if (header[5] != (tx ? MD_TX_OPCODE : MD_RX_OPCODE))
		return;
	if (!md_header_matches(header, tx)) {
		decode_failure();
		return;
	}
	if (tx) {
		bytes = MD_TX_BYTES;
		pointer = (const char *)pointer + sizeof(header);
	} else {
		if (copy_from_kernel_nofault(&response, pointer, sizeof(response))) {
			decode_failure();
			return;
		}
		if (response.payload_size != MD_RX_BYTES) {
			decode_failure();
			return;
		}
		bytes = MD_RX_BYTES;
		pointer = response.payload;
	}
	if (copy_from_kernel_nofault(payload, pointer, bytes)) {
		decode_failure();
		return;
	}
	result = md_decode(header, payload, bytes, tx, &decoded);
	if (result != 1) {
		decode_failure();
		return;
	}
	event = (struct md_event){
		.ns = now, .kind = tx ? 1 : 2,
		.src = decoded.src, .dst = decoded.dst, .token = decoded.token,
		/* Stable per load, without exposing physical/kernel addresses. */
		.address_id = hash_64(decoded.address ^ salt, 32),
		.map = decoded.map, .length = decoded.length,
		.status = decoded.status, .md_status = decoded.md_status,
		.flags = decoded.flags, .src_domain = decoded.src_domain,
		.dst_domain = decoded.dst_domain,
	};
	raw_spin_lock_irqsave(&record_lock, irqflags);
	if (used < MD_RECORDS)
		records[used++] = event;
	else {
		dropped++;
		WRITE_ONCE(enabled, false);
	}
	raw_spin_unlock_irqrestore(&record_lock, irqflags);
}

static int events_show(struct seq_file *file, void *unused)
{
	unsigned int index, count;
	unsigned long irqflags;
	struct md_event event;
	(void)unused;
	count = READ_ONCE(used);
	seq_printf(file, "packet_diag=metadata-only|version=2|records=%u|capacity=%u|dropped=%u|decode_errors=%u|enabled=%u|expired=%u|seen_tx=%u|seen_rx=%u|clock=mono-fast-ns|PCM_bytes_read=0\n",
		count, MD_RECORDS, READ_ONCE(dropped), READ_ONCE(decode_errors),
		READ_ONCE(enabled), READ_ONCE(expired), READ_ONCE(seen_tx), READ_ONCE(seen_rx));
	for (index = 0; index < count; index++) {
		raw_spin_lock_irqsave(&record_lock, irqflags);
		event = records[index];
		raw_spin_unlock_irqrestore(&record_lock, irqflags);
		seq_printf(file, "seq=%u|ns=%llu|kind=%s|src=%u|dst=%u|token=%08x|address_id=%08x|map=%08x|len=%u|status=%08x|md_status=%08x|flags=%08x|src_domain=%u|dst_domain=%u\n",
			index, event.ns, event.kind == 1 ? "tx-entry" : "rx-entry",
			event.src, event.dst, event.token, event.address_id, event.map,
			event.length, event.status, event.md_status, event.flags,
			event.src_domain, event.dst_domain);
	}
	return 0;
}
DEFINE_SHOW_ATTRIBUTE(events);

/* Unregister drains callbacks before the frozen record file is read. */
static void stop_hooks(void)
{
	mutex_lock(&control_lock);
	WRITE_ONCE(enabled, false);
	if (rx_registered) {
		unregister_ftrace_function(&rx_ops);
		rx_registered = false;
	}
	if (tx_registered) {
		unregister_ftrace_function(&tx_ops);
		tx_registered = false;
	}
	mutex_unlock(&control_lock);
}

static ssize_t stop_write(struct file *file, const char __user *input,
			  size_t count, loff_t *offset)
{
	char command[2];
	(void)file; (void)offset;
	if (count != sizeof(command) || copy_from_user(command, input, sizeof(command)))
		return -EINVAL;
	if (command[0] != '1' || command[1] != '\n')
		return -EINVAL;
	stop_hooks();
	return count;
}
static const struct file_operations stop_fops = {
	.owner = THIS_MODULE,
	.open = nonseekable_open,
	.write = stop_write,
};

static void detach(void)
{
	stop_hooks();
	if (rx_filter_initialized)
		ftrace_free_filter(&rx_ops);
	if (tx_filter_initialized)
		ftrace_free_filter(&tx_ops);
	debugfs_remove(directory);
	if (rx_owner_pin)
		symbol_put_addr(rx_owner_pin);
	if (tx_owner_pin)
		symbol_put_addr(tx_owner_pin);
	kvfree(records);
}

static int __init packet_diag_init(void)
{
	struct gpr_hdr check = {
		.version = 0, .hdr_size = 6, .pkt_size = 68,
		.src_port = 11, .dest_port = 22, .token = 0x25800000,
		.opcode = MD_TX_OPCODE,
	};
	u32 words[6];
	int result;

	static_assert(sizeof(struct gpr_hdr) == MD_HEADER_BYTES);
	static_assert(offsetof(struct gpr_hdr, token) == 16);
	static_assert(offsetof(struct gpr_hdr, opcode) == 20);
	static_assert(sizeof(struct apm_data_cmd_wr_sh_mem_ep_data_buffer_v2) == MD_TX_BYTES);
	static_assert(sizeof(struct data_cmd_rsp_wr_sh_mem_ep_data_buffer_done_v2) == MD_RX_BYTES);
	static_assert(MD_TX_OPCODE == DATA_CMD_WR_SH_MEM_EP_DATA_BUFFER_V2);
	static_assert(MD_RX_OPCODE == DATA_CMD_RSP_WR_SH_MEM_EP_DATA_BUFFER_DONE_V2);
	if (!of_machine_is_compatible("xiaomi,marble") ||
	    duration_ms < 1000 || duration_ms > 600000)
		return -EINVAL;
	memcpy(words, &check, sizeof(words));
	if (words[0] != ((68U << 8) | (6U << 4)) || words[2] != 11 ||
	    words[3] != 22 || words[4] != 0x25800000 || words[5] != MD_TX_OPCODE)
		return -EPROTO;
	records = kvcalloc(MD_RECORDS, sizeof(*records), GFP_KERNEL);
	if (!records)
		return -ENOMEM;
	get_random_bytes(&salt, sizeof(salt));
	tx_owner_pin = __symbol_get("gpr_send_port_pkt");
	rx_owner_pin = __symbol_get("q6apm_write_async");
	if (!tx_owner_pin || !rx_owner_pin) {
		result = -ENODEV;
		goto fail;
	}
	tx_ops.func = rx_ops.func = packet_entry;
	tx_ops.flags = rx_ops.flags = FTRACE_OPS_FL_SAVE_ARGS | FTRACE_OPS_FL_RECURSION;
	result = ftrace_set_filter(&tx_ops, tx_filter, strlen(tx_filter), 1);
	tx_filter_initialized = true;
	if (result)
		goto fail;
	result = ftrace_set_filter(&rx_ops, rx_filter, strlen(rx_filter), 1);
	rx_filter_initialized = true;
	if (result)
		goto fail;
	result = register_ftrace_function(&tx_ops);
	if (result)
		goto fail;
	tx_registered = true;
	result = register_ftrace_function(&rx_ops);
	if (result)
		goto fail;
	rx_registered = true;
	directory = debugfs_create_dir("marble_audio_packet_diag", NULL);
	if (IS_ERR(directory)) {
		result = PTR_ERR(directory);
		directory = NULL;
		goto fail;
	}
	debugfs_create_bool("enabled", 0600, directory, &enabled);
	debugfs_create_file("events", 0400, directory, NULL, &events_fops);
	debugfs_create_file("stop", 0200, directory, NULL, &stop_fops);
	deadline_ns = ktime_get_mono_fast_ns() + (u64)duration_ms * 1000000;
	pr_info("marble_packet_diag=ready|enabled=0|duration_ms=%u|bounded_records=%u|PCM_bytes_read=0|IPMODIFY=0\n",
		duration_ms, MD_RECORDS);
	return 0;
fail:
	detach();
	return result;
}

static void __exit packet_diag_exit(void)
{
	detach();
	pr_info("marble_packet_diag=removed|packet_controls_only=1|PCM_bytes_read=0\n");
}
module_init(packet_diag_init);
module_exit(packet_diag_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Temporary bounded read-only Marble AudioReach control packet observer");
MODULE_VERSION("r56.packet-observe2");
