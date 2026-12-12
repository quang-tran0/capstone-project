/* Polled output on the PS UART (Cadence UART of the Zynq UltraScale+). */
#ifndef UART_H
#define UART_H

#include <stdint.h>

void uart_init(void);
void uart_putc(char c);
void uart_puts(const char *s);
void uart_putdec(int64_t v);
void uart_puthex(uint64_t v, int digits);
/* Next received byte, or -1 when none is waiting. */
int uart_getc(void);

#endif
