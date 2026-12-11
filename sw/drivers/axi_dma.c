#include "axi_dma.h"
#include "board.h"

static uintptr_t base(enum dma_channel ch) {
    return DMA_BASE + (ch == DMA_MM2S ? DMA_MM2S_DMACR : DMA_S2MM_DMACR);
}

void dma_reset(void) {
    /* One reset bit resets both channels. */
    reg_write(DMA_BASE + DMA_MM2S_DMACR, DMA_CR_RESET);
    uint64_t end = timer_ticks() + timer_freq() / 100;
    while ((reg_read(DMA_BASE + DMA_MM2S_DMACR) & DMA_CR_RESET) && timer_ticks() < end) {
    }
}

void dma_start(enum dma_channel ch, uint32_t addr, uint32_t length) {
    uintptr_t b = base(ch);
    reg_write(b + 0x04, DMA_SR_IOC_IRQ | DMA_SR_ERR_IRQ); /* clear old interrupt flags */
    reg_write(b + 0x00, DMA_CR_RS);
    /* SA/DA at +0x18, MSB at +0x1C, LENGTH at +0x28 relative to each channel's DMACR. */
    reg_write(b + 0x18, addr);
    reg_write(b + 0x1C, 0);
    reg_write(b + 0x28, length); /* writing LENGTH starts the transfer */
}

uint32_t dma_status(enum dma_channel ch) {
    return reg_read(base(ch) + 0x04);
}

int dma_wait(enum dma_channel ch, uint64_t timeout_ticks) {
    uint64_t end = timer_ticks() + timeout_ticks;
    for (;;) {
        uint32_t sr = dma_status(ch);
        if (sr & DMA_SR_ERRORS) {
            return -2;
        }
        if (sr & (DMA_SR_IDLE | DMA_SR_HALTED)) {
            return 0;
        }
        if (timer_ticks() > end) {
            return -1;
        }
    }
}

uint32_t dma_s2mm_received(void) {
    return reg_read(DMA_BASE + DMA_S2MM_LENGTH);
}
