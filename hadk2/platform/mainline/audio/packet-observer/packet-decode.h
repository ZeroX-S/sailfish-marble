/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef MARBLE_PACKET_DECODE_H
#define MARBLE_PACKET_DECODE_H
#ifdef __KERNEL__
#include <linux/types.h>
typedef u32 md_u32;
typedef u64 md_u64;
#else
#include <stdint.h>
typedef uint32_t md_u32;
typedef uint64_t md_u64;
#endif

#define MD_TX_OPCODE 0x0400100aU
#define MD_RX_OPCODE 0x05001004U
#define MD_HEADER_BYTES 24U
#define MD_TX_BYTES 44U
#define MD_RX_BYTES 32U

/* Control fields only. The shared PCM address is never dereferenced. */
struct md_decoded {
	md_u32 src, dst, token, map, length, status, md_status, flags;
	md_u32 src_domain, dst_domain;
	md_u64 address;
};

static inline int md_header_matches(const md_u32 header[6], int tx)
{
	unsigned int bytes = tx ? MD_TX_BYTES : MD_RX_BYTES;
	return header[5] == (tx ? MD_TX_OPCODE : MD_RX_OPCODE) &&
		(header[0] & 15) == 0 && ((header[0] >> 4) & 15) == 6 &&
		(header[0] >> 8) == MD_HEADER_BYTES + bytes;
}

/* Input words are native little-endian GPR words on the pinned ARM64 host. */
static inline int md_decode(const md_u32 header[6], const md_u32 *payload,
			    unsigned int payload_bytes, int tx, struct md_decoded *out)
{
	unsigned int expected = tx ? MD_TX_BYTES : MD_RX_BYTES;
	md_u32 opcode = tx ? MD_TX_OPCODE : MD_RX_OPCODE;

	if (header[5] != opcode)
		return 0;
	if (!md_header_matches(header, tx) || payload_bytes != expected)
		return -1;
	out->src_domain = (header[1] >> 8) & 255;
	out->dst_domain = header[1] & 255;
	out->src = header[2]; out->dst = header[3]; out->token = header[4];
	out->address = (md_u64)payload[0] | ((md_u64)payload[1] << 32);
	out->map = payload[2];
	out->length = tx ? payload[3] : header[4] >> 16;
	out->status = tx ? 0 : payload[3];
	out->md_status = tx ? 0 : payload[7];
	out->flags = tx ? payload[6] : 0;
	return 1;
}
#endif
