/* memset/memcpy for the freestanding build; GCC may emit calls to them for struct copies
 * and zero-initialization. Byte loops: with the MMU off every access must be aligned. */
#include <stddef.h>

void *memset(void *dst, int c, size_t n) {
    volatile unsigned char *d = dst;
    while (n--) {
        *d++ = (unsigned char)c;
    }
    return dst;
}

void *memcpy(void *dst, const void *src, size_t n) {
    volatile unsigned char *d = dst;
    const unsigned char    *s = src;
    while (n--) {
        *d++ = *s++;
    }
    return dst;
}
