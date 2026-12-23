/* SPDX-License-Identifier: GPL-2.0+ */
/* Preserve this boot's ABL/firmware additions for the downstream V9 kernel. */
static void marble_preserve_abl_fdt(void)
{
	const void *previous = (const void *)get_prev_bl_fdt_addr();
	phys_addr_t address;
	u32 length;
	void *copy;

	env_set("marble_fw_fdt_addr", NULL);
	env_set("marble_fw_fdt_bytes", NULL);
	if (!previous || fdt_check_header(previous)) {
		printf("marble_abl_fdt=unavailable|reason=header\n");
		return;
	}
	length = fdt_totalsize(previous);
	if (length < sizeof(struct fdt_header) || length > SZ_4M) {
		printf("marble_abl_fdt=unavailable|reason=size\n");
		return;
	}
	if (lmb_alloc_mem(LMB_MEM_ALLOC_ANY, SZ_2M, &address, SZ_4M, LMB_NONE)) {
		printf("marble_abl_fdt=unavailable|reason=reserve\n");
		return;
	}
	copy = (void *)address;
	memmove(copy, previous, length);
	if (fdt_pack(copy) || fdt_totalsize(copy) > SZ_2M - SZ_64K) {
		printf("marble_abl_fdt=unavailable|reason=pack\n");
		return;
	}
	env_set_hex("marble_fw_fdt_addr", address);
	env_set_hex("marble_fw_fdt_bytes", fdt_totalsize(copy));
	printf("marble_abl_fdt=preserved|bytes=%x\n", fdt_totalsize(copy));
}
