/* SPDX-License-Identifier: GPL-2.0+ */
/* Included only by the Marble RAM-boot diagnostic build. */
#include <cpu_func.h>
#include <linux/libfdt.h>

#define MARBLE_TRACE_FB 0xb8000000UL
#define MARBLE_TRACE_FB_SIZE 0x02b00000UL
#define MARBLE_TRACE_STRIDE 4320
#define MARBLE_TRACE_ROW 2240
#define MARBLE_TRACE_HEIGHT 120
#define MARBLE_TRACE_WIDTH 192
#define MARBLE_TRACE_GAP 56

static bool marble_trace_property(const void *fdt, int node, const char *name,
				 u32 wanted)
{
	int len;
	const fdt32_t *value = fdt_getprop(fdt, node, name, &len);

	return value && len == sizeof(*value) && fdt32_to_cpu(*value) == wanted;
}

static bool marble_trace_fb_present(const void *fdt)
{
	const fdt32_t *reg;
	const char *format;
	int node, len;

	if (!fdt || fdt_check_header(fdt) ||
	    fdt_node_check_compatible(fdt, 0, "xiaomi,marble"))
		return false;
	node = fdt_path_offset(fdt, "/chosen/framebuffer@b8000000");
	if (node < 0 || fdt_node_check_compatible(fdt, node, "simple-framebuffer"))
		return false;
	reg = fdt_getprop(fdt, node, "reg", &len);
	if (!reg || len != 4 * sizeof(*reg) || fdt32_to_cpu(reg[0]) ||
	    fdt32_to_cpu(reg[1]) != MARBLE_TRACE_FB || fdt32_to_cpu(reg[2]) ||
	    fdt32_to_cpu(reg[3]) != MARBLE_TRACE_FB_SIZE)
		return false;
	format = fdt_getprop(fdt, node, "format", &len);
	return format && len == sizeof("a8r8g8b8") &&
		!memcmp(format, "a8r8g8b8", sizeof("a8r8g8b8")) &&
		marble_trace_property(fdt, node, "width", 1080) &&
		marble_trace_property(fdt, node, "height", 2400) &&
		marble_trace_property(fdt, node, "stride", MARBLE_TRACE_STRIDE);
}

static void marble_trace_stage(bool enabled, unsigned int stages)
{
	static const u32 colors[] = {
		0xffffa000, /* amber: reached boot_jump_linux */
		0xff00c9ff, /* cyan: returned from bootm_final */
		0xffd800ff, /* magenta: returned from cleanup_before_linux */
		0xff00ff52, /* green: about to call the ARM64 entry trampoline */
	};
	unsigned int y, box, x;
	unsigned long start = MARBLE_TRACE_FB + MARBLE_TRACE_ROW * MARBLE_TRACE_STRIDE;

	if (!enabled)
		return;
	for (y = 0; y < MARBLE_TRACE_HEIGHT; y++) {
		volatile u32 *row = (volatile u32 *)(start + y * MARBLE_TRACE_STRIDE);

		for (box = 0; box < ARRAY_SIZE(colors); box++) {
			unsigned int left = 72 + box * (MARBLE_TRACE_WIDTH + MARBLE_TRACE_GAP);
			u32 color = box < stages ? colors[box] : 0xff101010;

			for (x = 0; x < MARBLE_TRACE_WIDTH; x++)
				row[left + x] = color;
		}
	}
	if (dcache_status())
		flush_dcache_range(start, start + MARBLE_TRACE_HEIGHT * MARBLE_TRACE_STRIDE);
	asm volatile("dsb sy" : : : "memory");
}
