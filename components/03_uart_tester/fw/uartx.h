#ifndef UARTX_H
#define UARTX_H
#include "uartx_regs.h"
void uartx_init(UARTX_TypeDef *u, uint32_t baud);
void uartx_set_rx_ppm(UARTX_TypeDef *u, uint32_t baud, int32_t ppm);
int  uartx_putc(UARTX_TypeDef *u, uint8_t c, uint32_t spins);
int  uartx_puts(UARTX_TypeDef *u, const char *s);
int  uartx_getc(UARTX_TypeDef *u, uint32_t spins);
int  uartx_selftest(UARTX_TypeDef *u);
#endif
