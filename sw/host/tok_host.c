/* Host build of sw/src/tokenizer.c for sw/host/test_tokenizer.py.
 *
 *   tok_host <image.bin> <image base>
 * stdin: records of a little-endian uint32 length and that many UTF-8 bytes;
 * stdout: one line of token ids per record.
 */
#include <stdio.h>
#include <stdlib.h>

#include "tokenizer.h"

static uint8_t *mem;
static uint32_t base, size;

void *plat_ptr(uint32_t addr) {
    if (addr < base || addr - base >= size) {
        fprintf(stderr, "address 0x%08x outside the image\n", addr);
        exit(2);
    }
    return mem + (addr - base);
}

int main(int argc, char **argv) {
    if (argc != 3) {
        return 1;
    }
    FILE *f = fopen(argv[1], "rb");
    if (!f) {
        perror(argv[1]);
        return 1;
    }
    fseek(f, 0, SEEK_END);
    size = (uint32_t)ftell(f);
    fseek(f, 0, SEEK_SET);
    base = (uint32_t)strtoul(argv[2], NULL, 0);
    mem  = malloc(size);
    if (fread(mem, 1, size, f) != size || tok_init(plat_ptr(TOK_DESC_ADDR))) {
        fprintf(stderr, "bad image\n");
        fclose(f);
        return 1;
    }
    fclose(f);
    static char     text[1 << 16];
    static uint32_t ids[4096];
    uint32_t        len;
    while (fread(&len, 4, 1, stdin) == 1) {
        if (len >= sizeof text || fread(text, 1, len, stdin) != len) {
            return 1;
        }
        int n = tok_encode(text, (int)len, ids, 4096);
        for (int i = 0; i < n; i++) {
            printf("%u ", ids[i]);
        }
        printf("\n");
    }
    return 0;
}
