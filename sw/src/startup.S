// Entry of the bare-metal runner on A53 core 0 (any exception level), MMU and D-cache off.
// The code is built with -mgeneral-regs-only, so the FP/SIMD unit is not needed.

    .section .text.boot, "ax"
    .global _start
_start:
    msr     daifset, #0xf           // no interrupts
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
