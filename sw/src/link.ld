/* Runner image in DDR at 0x1000_0000 (sw/include/board.h). */
ENTRY(_start)

MEMORY {
    ram (rwx) : ORIGIN = 0x10000000, LENGTH = 8M
}

SECTIONS {
    .text : {
        KEEP(*(.text.boot))
        *(.text .text.*)
    } > ram
    .rodata : ALIGN(16) { *(.rodata .rodata.*) } > ram
    .data   : ALIGN(16) { *(.data .data.*) } > ram
    .bss (NOLOAD) : ALIGN(16) {
        __bss_start = .;
        *(.bss .bss.* COMMON)
        . = ALIGN(16);
        __bss_end = .;
    } > ram
    .stack (NOLOAD) : ALIGN(16) {
        . += 64K;
        __stack_top = .;
    } > ram
}
