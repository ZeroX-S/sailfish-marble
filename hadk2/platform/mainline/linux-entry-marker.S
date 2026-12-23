/* RAM probe placed just beyond the original ARM64 Image span. */
.text
.global marble_linux_entry_marker
marble_linux_entry_marker:
    /* Leave x0–x3, the Linux boot protocol arguments, untouched. */
    mrs x9, CurrentEL
    cmp x9, #0x8
    b.eq read_el2
    cmp x9, #0x4
    b.ne resume
    mrs x10, sctlr_el1
    b check_state
read_el2:
    mrs x10, sctlr_el2
check_state:
    tbnz x10, #0, resume
    tbnz x10, #25, resume

    /* Marble simplefb. A green/white pair on the first 48 scanlines. */
    mov x9, #0xb8000000
    mov x10, x9
    movz w11, #0xff72
    movk w11, #0xff00, lsl #16
    mov w12, #12960
green:
    stp w11, w11, [x10], #8
    subs w12, w12, #1
    b.ne green
    mov w11, #-1
    mov w12, #12960
white:
    stp w11, w11, [x10], #8
    subs w12, w12, #1
    b.ne white
    mrs x11, ctr_el0
    ubfx x11, x11, #16, #4
    mov x12, #4
    lsl x12, x12, x11
clean:
    dc cvac, x9
    add x9, x9, x12
    cmp x9, x10
    b.lo clean
    dsb sy

    /* A short observation interval before the display driver takes over. */
    mrs x9, cntfrq_el0
    cbz x9, resume
    mrs x10, cntpct_el0
    lsl x9, x9, #1
wait:
    mrs x11, cntpct_el0
    sub x11, x11, x10
    cmp x11, x9
    b.lo wait
resume:
    .long 0xd421b740                 /* host replaces the trap with b primary_entry */
