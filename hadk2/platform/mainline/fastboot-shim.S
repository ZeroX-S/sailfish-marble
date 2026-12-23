.section .text.entry, "ax"
.global fastboot_shim_start
fastboot_shim_start:
    msr daifset, #15
    adr x1, fastboot_shim_start
    adrp x2, fastboot_shim_end
    add x2, x2, :lo12:fastboot_shim_end
    mov sp, x2
    sub x2, x2, x1
    bl shim_prepare
    cbz x0, 1f
    mov x4, x0
    mov x0, x1
    mov x1, xzr
    mov x2, xzr
    mov x3, xzr
    br x4
1:
    /* A malformed handoff must never start Linux on guessed memory. */
    movz x0, #9
    movk x0, #0x8400, lsl #16
    smc #0
2:
    wfe
    b 2b

.section .rodata.board_fdt, "a"
.balign 8
.global shim_board_fdt
shim_board_fdt:
    .incbin "board.dtb"
