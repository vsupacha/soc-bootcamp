/* spit_regs.h - 05_spi_tester register map (draft, matches README.md)
 * No instance macros here: socgen assigns slots and writes them to soc.h. */
#ifndef SPIT_REGS_H
#define SPIT_REGS_H
#include "tester_common.h"   /* components/include */

#define SPIT_ID_VALUE  FOURCC('S','P','I','T')

typedef struct {
    volatile const uint32_t ID;        /* 0x00 */
    volatile uint32_t CTRL;            /* 0x04 [5] MODEL_EN [6] LOOP */
    volatile uint32_t STATUS;          /* 0x08 [4] SETUP_VIOL */
    volatile uint32_t MODE;            /* 0x0C [1:0] cpol/cpha [2] lsb */
    volatile uint32_t NBITS;           /* 0x10 */
    volatile uint32_t T_HALF;          /* 0x14 */
    volatile uint32_t T_CSS;           /* 0x18 */
    volatile uint32_t T_CSH;           /* 0x1C */
    volatile uint32_t T_MOSI;          /* 0x20 */
    volatile uint32_t T_MISO_SMP;      /* 0x24 */
    volatile uint32_t TXDATA;          /* 0x28 */
    volatile const uint32_t RXDATA;    /* 0x2C */
    volatile uint32_t MODEL_TV;        /* 0x30 lab only */
    volatile uint32_t MODEL_TSU;       /* 0x34 lab only */
    volatile const uint32_t INFO;      /* 0x38 */
    volatile const uint32_t CLK_HZ;    /* 0x3C */
    volatile uint32_t EXPECTED;        /* 0x40 */
    volatile uint32_t MASK;            /* 0x44 */
    volatile uint32_t T_CSW;           /* 0x48 */
    volatile uint32_t COUNT;           /* 0x4C */
    volatile const uint32_t ERR_COUNT; /* 0x50 */
} SPIT_TypeDef;

_Static_assert(offsetof(SPIT_TypeDef, CLK_HZ)    == 0x3C, "SPIT map");
_Static_assert(offsetof(SPIT_TypeDef, ERR_COUNT) == 0x50, "SPIT map");

#define SPIT_CTRL_MODEL_EN  (1u << 5)
#define SPIT_CTRL_LOOP      (1u << 6)
#endif
