/* uartx.c - driver for the generic APB2 UART (any instance: pass its pointer). */
#include "uartx.h"

void uartx_init(UARTX_TypeDef *u, uint32_t baud)
{
    uint32_t clk = u->CLK_HZ;
    u->INC_TX = nco_inc(baud, clk);
    u->INC_RX = nco_inc(baud * 16u, clk);
    u->RX_CFG = 8;                                   /* mid-bit */
    u->STATUS = UARTX_ST_TX_OVR | UARTX_ST_RX_OVR | UARTX_ST_FRAME_ERR;
}

/* Clock-uncertainty knob: RX runs `ppm` off the TX rate. */
void uartx_set_rx_ppm(UARTX_TypeDef *u, uint32_t baud, int32_t ppm)
{
    u->INC_RX = nco_inc_ppm(nco_inc(baud * 16u, u->CLK_HZ), ppm);
}

int uartx_putc(UARTX_TypeDef *u, uint8_t c, uint32_t spins)
{
    while (u->STATUS & UARTX_ST_TX_BUSY) if (spins-- == 0) return -1;
    u->TXDATA = c;
    return 0;
}

/* Send a C string; returns the number of characters that timed out (0 = all sent). */
int uartx_puts(UARTX_TypeDef *u, const char *s)
{
    int lost = 0;
    while (*s) if (uartx_putc(u, (uint8_t)*s++, 200000)) lost++;
    return lost;
}

int uartx_getc(UARTX_TypeDef *u, uint32_t spins)
{
    while (!(u->STATUS & UARTX_ST_RX_VALID)) if (spins-- == 0) return -1;
    return (int)(u->RXDATA & 0xFFu);
}

/* Self-test: internal loopback, 4 bytes at 115200, then restore pins. 0 = pass. */
int uartx_selftest(UARTX_TypeDef *u)
{
    static const uint8_t pat[4] = { 0x55, 0xA5, 0x00, 0xFF };
    int fails = 0;
    if (u->ID != UARTX_ID_VALUE) return 1;
    uartx_init(u, 115200);
    u->LOOP = 1;
    (void)uartx_getc(u, 10);                         /* flush */
    for (unsigned i = 0; i < 4; i++) {
        if (uartx_putc(u, pat[i], 200000)) { fails++; continue; }
        if (uartx_getc(u, 200000) != pat[i]) fails++;
    }
    if (u->STATUS & (UARTX_ST_FRAME_ERR | UARTX_ST_RX_OVR)) fails++;
    u->LOOP = 0;
    return fails;
}
