/* uartx_regs.h - 03 generic UART register map (normal UART + tunable clock knobs).
 * Named UARTX so it does not clash with the hard CMSDK UART0/1 (UART_TypeDef).
 * No instance macros here: socgen assigns slots and writes them to soc.h. */
#ifndef UARTX_REGS_H
#define UARTX_REGS_H
#include "tester_common.h"   /* components/include */

#define UARTX_ID_VALUE  FOURCC('U','A','R','T')

typedef struct {
    volatile const uint32_t ID;       /* 0x00 */
    volatile uint32_t CTRL;           /* 0x04 [8] IRQ_EN [10] RXIE [11] TXIE */
    volatile uint32_t STATUS;         /* 0x08 [3] TX_OVR W1C [4] TX_BUSY [5] RX_VALID [6] RX_OVR W1C [7] FRAME_ERR W1C */
    volatile uint32_t FRAME;          /* 0x0C [3:0] data bits (8N1 only in v1.0) */
    volatile uint32_t INC_TX;         /* 0x10 TX baud NCO: baud * 2^32 / CLK_HZ */
    volatile uint32_t INC_RX;         /* 0x14 RX 16x NCO: 16 * baud * 2^32 / CLK_HZ */
    volatile uint32_t RX_CFG;         /* 0x18 [3:0] sample phase (8 = mid-bit) */
    volatile uint32_t TXDATA;         /* 0x1C WO: write = send byte */
    volatile const uint32_t RXDATA;   /* 0x20 RO: read pops RX_VALID */
    volatile uint32_t LOOP;           /* 0x24 [0] internal loopback TX->RX */
    uint32_t _rsv[4];                 /* 0x28-0x37 */
    volatile const uint32_t INFO;     /* 0x38 */
    volatile const uint32_t CLK_HZ;   /* 0x3C */
    /* 0x40+ : tester extension (PATTERN, COUNT, INJECT, error counters) - planned, TESTER=1 */
} UARTX_TypeDef;

_Static_assert(offsetof(UARTX_TypeDef, RXDATA) == 0x20, "UARTX map");
_Static_assert(offsetof(UARTX_TypeDef, CLK_HZ) == 0x3C, "UARTX map");

#define UARTX_ST_TX_OVR    (1u << 3)
#define UARTX_ST_TX_BUSY   (1u << 4)
#define UARTX_ST_RX_VALID  (1u << 5)
#define UARTX_ST_RX_OVR    (1u << 6)
#define UARTX_ST_FRAME_ERR (1u << 7)
#endif
