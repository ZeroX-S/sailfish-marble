ENTRY(fastboot_shim_start)
SECTIONS {
    . = 0;
    .text : { KEEP(*(.text.entry)) *(.text*) }
    .rodata : { *(.rodata*) }
    .shim_parameters : ALIGN(8) { KEEP(*(.shim_parameters)) }
    .data : { *(.data*) }
    .got : { *(.got*) }
    .bss (NOLOAD) : { *(.bss*) *(COMMON) }
    . = ALIGN(16);
    . += 0x4000;
    fastboot_shim_end = .;
    /DISCARD/ : { *(.comment) *(.note.*) *(.eh_frame*) }
}
ASSERT(SIZEOF(.got) == 0, "Fastboot shim cannot reference a load-address-dependent GOT")
