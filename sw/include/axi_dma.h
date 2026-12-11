/* Xilinx axi_dma in simple (direct register) mode, PG021. */
#ifndef AXI_DMA_H
#define AXI_DMA_H

#include <stdint.h>

#define DMA_MM2S_DMACR  0x00u
#define DMA_MM2S_DMASR  0x04u
#define DMA_MM2S_SA     0x18u
#define DMA_MM2S_SA_MSB 0x1Cu
#define DMA_MM2S_LENGTH 0x28u
#define DMA_S2MM_DMACR  0x30u
#define DMA_S2MM_DMASR  0x34u
#define DMA_S2MM_DA     0x48u
#define DMA_S2MM_DA_MSB 0x4Cu
#define DMA_S2MM_LENGTH 0x58u

#define DMA_CR_RS    (1u << 0)
#define DMA_CR_RESET (1u << 2)

#define DMA_SR_HALTED  (1u << 0)
#define DMA_SR_IDLE    (1u << 1)
#define DMA_SR_ERRORS  (0x7u << 4) /* DMAIntErr, DMASlvErr, DMADecErr */
#define DMA_SR_IOC_IRQ (1u << 12)
#define DMA_SR_ERR_IRQ (1u << 14)

#define DMA_MAX_LENGTH ((1u << 26) - 1u)

enum dma_channel { DMA_MM2S, DMA_S2MM };

void dma_reset(void);
/* Starts one transfer: memory -> stream (MM2S) or stream -> memory (S2MM). */
void dma_start(enum dma_channel ch, uint32_t addr, uint32_t length);
/* Waits until the channel is idle. Returns 0, -1 on timeout or -2 on a DMA error. */
int      dma_wait(enum dma_channel ch, uint64_t timeout_ticks);
uint32_t dma_status(enum dma_channel ch);
/* Bytes written by the last S2MM transfer (up to tlast). */
uint32_t dma_s2mm_received(void);

#endif
