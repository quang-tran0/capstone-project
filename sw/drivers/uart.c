#include "uart.h"
#include "board.h"

#define UART_CR    0x00u
#define UART_SR    0x2Cu
#define UART_FIFO  0x30u
#define CR_TXEN    (1u << 4)
#define CR_RXEN    (1u << 2)
#define CR_TXDIS   (1u << 5)
#define SR_TXFULL  (1u << 4)
#define SR_TXEMPTY (1u << 3)
#define SR_RXEMPTY (1u << 1)

/* The boot firmware (FSBL/U-Boot) or psu_init already set the baud rate (115200 8N1);
 * only make sure the transmitter is enabled. */
void uart_init(void) {
    *(volatile uint32_t *)LOG_ADDR = 0;
    uint32_t cr                    = reg_read(UART_BASE + UART_CR);
    reg_write(UART_BASE + UART_CR, (cr & ~CR_TXDIS) | CR_TXEN | CR_RXEN);
}

/* Every character is also appended to the log in DDR, which the host reads over JTAG. */
static void log_putc(char c) {
    volatile uint32_t *len  = (volatile uint32_t *)LOG_ADDR;
    volatile char     *text = (volatile char *)(LOG_ADDR + 4);
    uint32_t           n    = *len;
    if (n < LOG_SIZE - 4) {
        text[n] = c;
        *len    = n + 1;
    }
}

void uart_putc(char c) {
    if (c == '\n') {
        uart_putc('\r');
    }
    else if (c != '\r') {
        log_putc(c);
    }
    if (c == '\r') {
        log_putc('\n');
    }
    uint64_t end = timer_ticks() + timer_freq() / 100;
    while ((reg_read(UART_BASE + UART_SR) & SR_TXFULL) && timer_ticks() < end) {
    }
    reg_write(UART_BASE + UART_FIFO, (uint32_t)(uint8_t)c);
}

void uart_puts(const char *s) {
    while (*s) {
        uart_putc(*s++);
    }
}

void uart_putdec(int64_t v) {
    char     buf[24];
    int      n = 0;
    uint64_t u = v < 0 ? (uint64_t)(-(v + 1)) + 1u : (uint64_t)v;
    do {
        buf[n++] = (char)('0' + u % 10u);
        u /= 10u;
    } while (u);
    if (v < 0) {
        uart_putc('-');
    }
    while (n) {
        uart_putc(buf[--n]);
    }
}

void uart_puthex(uint64_t v, int digits) {
    static const char hex[] = "0123456789abcdef";
    uart_puts("0x");
    for (int i = digits - 1; i >= 0; i--) {
        uart_putc(hex[(v >> (4 * i)) & 0xFu]);
    }
}

int uart_getc(void) {
    if (reg_read(UART_BASE + UART_SR) & SR_RXEMPTY) {
        return -1;
    }
    return (int)(reg_read(UART_BASE + UART_FIFO) & 0xFFu);
}
