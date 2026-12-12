#include "cache.h"

#define LINE 64u

/* Translation tables: level 1 (4 x 1 GiB), level 2 for the first GiB (512 x 2 MiB). */
static uint64_t l1[4] __attribute__((aligned(4096)));
static uint64_t l2[512] __attribute__((aligned(4096)));
static int      enabled;

/* MAIR attribute indices */
#define ATTR_DEVICE 0u /* Device-nGnRnE */
#define ATTR_WB     1u /* normal, write-back read/write allocate */
#define ATTR_NC     2u /* normal, non-cacheable */
#define MAIR_VALUE  ((0x00ull << 0) | (0xFFull << 8) | (0x44ull << 16))

#define DESC_BLOCK   1ull
#define DESC_TABLE   3ull
#define DESC_AF      (1ull << 10)
#define DESC_ISH     (3ull << 8)
#define DESC_XN      (1ull << 54)
#define DESC_ATTR(i) ((uint64_t)(i) << 2)

static uint64_t block(uint64_t addr, unsigned attr) {
    uint64_t d = addr | DESC_BLOCK | DESC_AF | DESC_ATTR(attr);
    if (attr == ATTR_DEVICE) {
        d |= DESC_XN;
    }
    else {
        d |= DESC_ISH;
    }
    return d;
}

static void dcache_setway(int clean) {
    uint64_t clidr;
    __asm__ volatile("mrs %0, clidr_el1" : "=r"(clidr));
    unsigned loc = (unsigned)(clidr >> 24) & 7u;
    for (unsigned level = 0; level < loc; level++) {
        unsigned type = (unsigned)(clidr >> (level * 3)) & 7u;
        if (type < 2) {
            continue; /* no data cache at this level */
        }
        uint64_t ccsidr;
        __asm__ volatile("msr csselr_el1, %0\n isb" : : "r"((uint64_t)level << 1) : "memory");
        __asm__ volatile("mrs %0, ccsidr_el1" : "=r"(ccsidr));
        unsigned line_shift = (unsigned)(ccsidr & 7u) + 4u;
        unsigned ways       = (unsigned)((ccsidr >> 3) & 0x3FFu) + 1u;
        unsigned sets       = (unsigned)((ccsidr >> 13) & 0x7FFFu) + 1u;
        unsigned way_shift  = ways > 1 ? (unsigned)__builtin_clz(ways - 1u) : 0u;
        for (unsigned way = 0; way < ways; way++) {
            for (unsigned set = 0; set < sets; set++) {
                uint64_t v =
                    ((uint64_t)way << way_shift) | ((uint64_t)set << line_shift) | (level << 1);
                if (clean) { /* NOLINT(bugprone-branch-clone): the two asm differ */
                    __asm__ volatile("dc cisw, %0" : : "r"(v) : "memory");
                }
                else {
                    __asm__ volatile("dc isw, %0" : : "r"(v) : "memory");
                }
            }
        }
    }
    __asm__ volatile("dsb sy; isb" : : : "memory");
}

int mmu_init(void) {
    uint64_t el;
    __asm__ volatile("mrs %0, CurrentEL" : "=r"(el));
    el = (el >> 2) & 3u;
    if (el != 3) {
        return -(int)el;
    }

    for (unsigned i = 0; i < 512; i++) {
        uint64_t addr = (uint64_t)i << 21;
        int      nc   = addr >= 0x10800000u && addr < 0x11000000u;
        l2[i]         = block(addr, nc ? ATTR_NC : ATTR_WB);
    }
    l1[0] = (uint64_t)(uintptr_t)l2 | DESC_TABLE;
    l1[1] = block(0x40000000ull, ATTR_WB);
    l1[2] = block(0x80000000ull, ATTR_DEVICE);
    l1[3] = block(0xC0000000ull, ATTR_DEVICE);

    /* Clean and invalidate, never only invalidate: after a core reset the shared L2 can still
     * hold dirty lines (data written over JTAG through the core), which must reach DDR. The
     * A53 invalidates its L1 by itself at reset. */
    dcache_setway(1);
    /* T0SZ = 32 (4 GiB), walks inner/outer write-back, inner shareable, 4 KiB granule,
     * 32-bit physical addresses; bits 31 and 23 are RES1. */
    uint64_t tcr = 32u | (1u << 8) | (1u << 10) | (3u << 12) | (1u << 23) | (1u << 31);
    __asm__ volatile("ic iallu\n"
                     "tlbi alle3\n"
                     "dsb sy\n"
                     "msr mair_el3, %0\n"
                     "msr tcr_el3, %1\n"
                     "msr ttbr0_el3, %2\n"
                     "isb\n"
                     :
                     : "r"(MAIR_VALUE), "r"(tcr), "r"((uint64_t)(uintptr_t)l1)
                     : "memory");
    uint64_t sctlr;
    __asm__ volatile("mrs %0, sctlr_el3" : "=r"(sctlr));
    sctlr |= (1u << 0) | (1u << 2) | (1u << 12); /* M, C, I */
    sctlr &= ~(uint64_t)(1u << 1);               /* no alignment faults */
    __asm__ volatile("msr sctlr_el3, %0; isb" : : "r"(sctlr) : "memory");
    enabled = 1;
    return 3;
}

int mmu_enabled(void) {
    return enabled;
}

#define RANGE_OP(name, insn)                                                                       \
    void name(const void *p, uint32_t len) {                                                       \
        if (!enabled || len == 0) {                                                                \
            return;                                                                                \
        }                                                                                          \
        uintptr_t a   = (uintptr_t)p & ~(uintptr_t)(LINE - 1);                                     \
        uintptr_t end = (uintptr_t)p + len;                                                        \
        for (; a < end; a += LINE) {                                                               \
            __asm__ volatile("dc " insn ", %0" : : "r"(a) : "memory");                             \
        }                                                                                          \
        __asm__ volatile("dsb sy" : : : "memory");                                                 \
    }

RANGE_OP(dcache_clean_range, "cvac")
RANGE_OP(dcache_inval_range, "ivac")
RANGE_OP(dcache_flush_range, "civac")

void dcache_flush_all(void) {
    if (enabled) {
        dcache_setway(1);
    }
}
