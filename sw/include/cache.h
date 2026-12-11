/* MMU and data cache of A53 core 0 at EL3 (sw/src/mmu.c).
 *
 * Identity map, 32-bit physical space:
 *   0x0000_0000 - 0x7FFF_FFFF  DDR, normal write-back cached, except
 *   0x1080_0000 - 0x10FF_FFFF  mailbox, commands, results, log, db: normal non-cacheable,
 *                              shared with the host over JTAG
 *   0x8000_0000 - 0xFFFF_FFFF  PL and PS peripherals, device memory
 * The HP0 port of the DMA is not coherent: job_run cleans and invalidates its buffers.
 */
#ifndef CACHE_H
#define CACHE_H

#include <stdint.h>

/* Enables the MMU, the data and the instruction cache. Returns the exception level, and
 * leaves the MMU off (returns a negative value) when not at EL3. */
int  mmu_init(void);
int  mmu_enabled(void);
void dcache_clean_range(const void *p, uint32_t len);
void dcache_inval_range(const void *p, uint32_t len);
void dcache_flush_range(const void *p, uint32_t len); /* clean and invalidate */
void dcache_flush_all(void);                          /* clean and invalidate, set/way */

#endif
