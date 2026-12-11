/* KV260 bare-metal memory map of the TPU runner (sw/src/main.c).
 *
 * The runner is loaded over JTAG by sw/scripts/run_jtag.tcl. It runs on A53 core 0 with the
 * MMU and the data cache off, so every DDR access is uncached: the DMA and the host (xsdb
 * over JTAG) see the same bytes as the CPU without any cache maintenance.
 */
#ifndef BOARD_H
#define BOARD_H

#include <stdint.h>

/* PL peripherals (hw/bd/build_system.tcl, spec section "Block Design"). */
#define TPU_BASE 0xA0000000u
#define DMA_BASE 0xA0010000u

/* PS UART1 = USB-UART port 1 of the KV260 carrier (/dev/ttyUSB1 on the host). */
#define UART_BASE 0xFF010000u

/* DDR layout. The runner code and stack live in [0x1000_0000, 0x1080_0000) (sw/src/link.ld). */
#define MAILBOX_ADDR 0x10800000u /* struct mailbox, written by the host */
#define JOBS_ADDR    0x10810000u /* default job table, up to MAX_JOBS descriptors */
#define MAX_JOBS     1024u
#define LOG_ADDR     0x10C00000u /* copy of the UART output: u32 length, then the text */
#define LOG_SIZE     0x00100000u
#define SCRATCH_ADDR 0x18000000u /* self-test buffers */
#define DATA_ADDR    0x20000000u /* host data: streams and results, up to 1 GiB */

static inline void reg_write(uintptr_t addr, uint32_t value) {
    *(volatile uint32_t *)addr = value;
}

static inline uint32_t reg_read(uintptr_t addr) {
    return *(volatile uint32_t *)addr;
}

/* PS system counter (IOU_SCNTRS). Without FSBL nobody starts it, so the runner does. Its
 * clock is TIMESTAMP_REF = IOPLL / 15 = 99.999 MHz (PS reference 33.333 MHz). */
#define SCNTRS_BASE        0xFF260000u
#define SCNTRS_CNTCR       0x00u
#define SCNTRS_FREQ        0x20u
#define TIMESTAMP_CLOCK_HZ 99999001u

/* Starts the system counter and sets CNTFRQ_EL0 (writable at EL3 only). */
void timer_init(void);

/* Generic timer counter, used for timeouts and timing. */
static inline uint64_t timer_ticks(void) {
    uint64_t v;
    __asm__ volatile("isb; mrs %0, cntpct_el0" : "=r"(v));
    return v;
}

static inline uint64_t timer_freq(void) {
    uint64_t v;
    __asm__ volatile("mrs %0, cntfrq_el0" : "=r"(v));
    return v;
}

#endif
