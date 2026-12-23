/* Tiny AArch64 Linux-protocol entry witness for Marble. No stack or devices. */
#ifndef WITNESS_HOLD_SECONDS
#define WITNESS_HOLD_SECONDS 4
#endif

.section .text
.global witness_image
witness_image:
    b entry
    .long 0
    .quad 0                         /* text_offset */
    .quad image_end - witness_image
    .quad 0xa                       /* little-endian, 4-KiB, relocatable */
    .quad 0, 0, 0
    .long 0x644d5241
    .long 0

entry:
    msr daifset, #15
    mrs x4, CurrentEL
    cmp x4, #0x8
    b.eq 1f
    cmp x4, #0x4
    b.ne halt
    mrs x5, sctlr_el1
    b 2f
1:
    mrs x5, sctlr_el2
2:
    tbnz x5, #0, reset              /* no physical stores with MMU enabled */
    tbnz x5, #25, reset             /* no little-endian layout on BE entry */

    /* Marble simplefb: 0xb8000000, 1080x2400, 4320-byte stride. Rows 0–239. */
    mov x0, #0xb8000000
    mov x1, x0
    adr x5, palette
    mov w6, #3
3:
    ldr w7, [x5], #4
    mov w8, #43200                  /* 80 rows × 1080 pixels ÷ 2 */
4:
    stp w7, w7, [x1], #8
    subs w8, w8, #1
    b.ne 4b
    subs w6, w6, #1
    b.ne 3b
    bl clean_range

#if WITNESS_PMSG
    /* Caller must confirm the installed v9 ramoops zone uses no ECC.
     * Append only when the existing 5.10 persistent_ram buffer is linear.
     */
    mov x12, #0xa7200000
    movz w5, #0x4244
    movk w5, #0x4347, lsl #16
    ldr w6, [x12]
    cmp w6, w5
    b.ne wait_before_reset
    ldr w7, [x12, #4]
    ldr w8, [x12, #8]
    cmp w7, w8
    b.ne wait_before_reset
    movz w9, #0xfff4
    movk w9, #0x001f, lsl #16       /* 2 MiB minus the 12-byte header */
    cmp w8, w9
    b.hs wait_before_reset
    adr x5, record
    adr x6, record_end
    sub x7, x6, x5
    add w13, w8, w7
    cmp w13, w9
    b.hs wait_before_reset
    add x0, x12, #12
    add x0, x0, x8
    mov x1, x0
5:
    ldrb w8, [x5], #1
    strb w8, [x1], #1
    cmp x5, x6
    b.lo 5b
    bl clean_range
    str w13, [x12, #4]
    str w13, [x12, #8]
    mov x0, x12
    add x1, x12, #12
    bl clean_range
#endif

wait_before_reset:
    mrs x4, cntfrq_el0
    cbz x4, reset
    mrs x5, cntpct_el0
#if WITNESS_HOLD_SECONDS == 4
    lsl x4, x4, #2
#else
    mov x7, #WITNESS_HOLD_SECONDS
    mul x4, x4, x7
#endif
6:
    mrs x6, cntpct_el0
    sub x6, x6, x5
    cmp x6, x4
    b.lo 6b

reset:
    movz w0, #0x12
    movk w0, #0xc400, lsl #16       /* PSCI SYSTEM_RESET2, architectural warm */
    mov x1, xzr
    mov x2, xzr
    smc #0
    movz w0, #9
    movk w0, #0x8400, lsl #16       /* PSCI SYSTEM_RESET fallback */
    smc #0
halt:
    wfe
    b halt

/* x0 = first modified byte; x1 = one byte beyond the modified range. */
clean_range:
    mrs x2, ctr_el0
    ubfx x2, x2, #16, #4
    mov x3, #4
    lsl x3, x3, x2
    sub x2, x3, #1
    bic x0, x0, x2
7:
    dc cvac, x0
    add x0, x0, x3
    cmp x0, x1
    b.lo 7b
    dsb sy
    ret

.balign 4
palette:
    .word 0xffff0077, 0xff00eaff, 0xfff4f4f4
#if WITNESS_PMSG
record:
    .ascii "marble_kernel_handoff=entered|stage=bootm-go\n"
record_end:
#endif
.balign 512
image_end:
