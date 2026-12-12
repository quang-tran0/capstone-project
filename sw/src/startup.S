// Entry of the bare-metal runner on A53 core 0 (any exception level), MMU and D-cache off.
// Most code is built with -mgeneral-regs-only; the tokenizer uses doubles, so the FP/SIMD
// unit is enabled (no trap at EL3, full access at EL1/EL0).

    .section .text.boot, "ax"
    .global _start
_start:
    msr     daifset, #0xf           // no interrupts
    mrs     x0, CurrentEL
    cmp     x0, #0xC
    b.ne    4f
    msr     cptr_el3, xzr           // EL3: do not trap FP/SIMD
4:  mov     x0, #(3 << 20)
    msr     cpacr_el1, x0           // FPEN = 0b11
    isb
    ldr     x0, =__stack_top
    mov     sp, x0
    ldr     x0, =__bss_start
    ldr     x1, =__bss_end
1:  cmp     x0, x1
    b.hs    2f
    str     xzr, [x0], #8
    b       1b
2:  bl      main
3:  wfe
    b       3b
