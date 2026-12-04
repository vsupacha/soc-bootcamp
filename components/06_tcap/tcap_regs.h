/* tcap_regs.h - 06_tcap register map (draft, matches README.md)
 * No instance macros here: socgen assigns slots and writes them to soc.h. */
#ifndef TCAP_REGS_H
#define TCAP_REGS_H
#include "tester_common.h"   /* components/include */

#define TCAP_ID_VALUE  FOURCC('T','C','A','P')

enum { TCAP_PERIOD = 0, TCAP_HIGH, TCAP_LOW, TCAP_COUNT, TCAP_DELAY_AB };

typedef struct {
    volatile const uint32_t ID;       /* 0x00 */
    volatile uint32_t CTRL;           /* 0x04 */
    volatile uint32_t STATUS;         /* 0x08 */
    volatile uint32_t MEAS;           /* 0x0C */
    volatile uint32_t SRC_A;          /* 0x10 */
    volatile uint32_t SRC_B;          /* 0x14 */
    volatile uint32_t EDGE;           /* 0x18 */
    volatile uint32_t N_MEAS;         /* 0x1C */
    volatile uint32_t WINDOW;         /* 0x20 */
    volatile uint32_t TIMEOUT;        /* 0x24 */
    volatile uint32_t DEGLITCH;       /* 0x28 */
    volatile uint32_t LIMIT_LO;       /* 0x2C */
    volatile uint32_t LIMIT_HI;       /* 0x30 */
    uint32_t _rsv;                    /* 0x34 */
    volatile const uint32_t INFO;     /* 0x38 */
    volatile const uint32_t CLK_HZ;   /* 0x3C */
    volatile const uint32_t RESULT;   /* 0x40 */
    volatile const uint32_t MIN;      /* 0x44 */
    volatile const uint32_t MAX;      /* 0x48 */
    volatile const uint32_t SUM;      /* 0x4C */
    volatile const uint32_t N;        /* 0x50 */
} TCAP_TypeDef;

_Static_assert(offsetof(TCAP_TypeDef, CLK_HZ) == 0x3C, "TCAP map");
_Static_assert(offsetof(TCAP_TypeDef, N)      == 0x50, "TCAP map");

#endif
