/* SPDX-License-Identifier: GPL-2.0-only */
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "packet-decode.h"
int main(void)
{
	md_u32 h[6] = {(68U << 8) | 96, 0x204, 17, 31, 0x25800001, MD_TX_OPCODE};
	md_u32 p[11] = {0x12345678, 5, 29, 9600, 0, 0, 0};
	struct md_decoded out;
	unsigned int groups = 0, i;
	assert(md_decode(h, p, 44, 1, &out) == 1); groups++;
	assert(out.src == 17 && out.dst == 31 && out.token == h[4] && out.map == 29);
	assert(out.address == UINT64_C(0x512345678) && out.length == 9600 && out.status == 0);
	assert(out.src_domain == 2 && out.dst_domain == 4);
	h[0] = (56U << 8) | 96; h[2] = 31; h[3] = 17; h[5] = MD_RX_OPCODE;
	p[3] = 0x80000002; p[7] = 3;
	assert(md_decode(h, p, 32, 0, &out) == 1); groups++;
	assert(out.status == 0x80000002 && out.md_status == 3 && out.length == 9600);
	for (i = 0; i < 32; i++) {
		assert(md_decode(h, p, i, 0, &out) == -1); groups++;
	}
	for (i = 1; i < 16; i++) {
		h[0] = (56U << 8) | 96 | i;
		assert(md_decode(h, p, 32, 0, &out) == -1); groups++;
	}
	for (i = 0; i < 16; i++) {
		if (i == 6) continue;
		h[0] = (56U << 8) | i * 16;
		assert(md_decode(h, p, 32, 0, &out) == -1); groups++;
	}
	h[0] = (56U << 8) | 96;
	h[5] = 0x05001005;
	assert(md_decode(h, p, 32, 0, &out) == 0); groups++;
	h[5] = MD_RX_OPCODE; h[0] = (55U << 8) | 96;
	assert(md_decode(h, p, 32, 0, &out) == -1); groups++;
	h[0] = (57U << 8) | 96;
	assert(md_decode(h, p, 32, 0, &out) == -1); groups++;
	h[0] = (68U << 8) | 96; h[5] = MD_TX_OPCODE;
	assert(md_decode(h, p, 43, 1, &out) == -1); groups++;
	assert(md_decode(h, p, 45, 1, &out) == -1); groups++;
	p[3] = 1; p[6] = 0x80000000;
	assert(md_decode(h, p, 44, 1, &out) == 1 && out.length == 1 && out.flags == 0x80000000); groups++;
	printf("packet_decode_tests=ready|groups=%u|malformed_headers=reject|nonzero_status=preserved|address_never_dereferenced=1\n", groups);
	return 0;
}
