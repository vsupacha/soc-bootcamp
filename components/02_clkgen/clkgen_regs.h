/* clkgen_regs.h - 02_clkgen register map (draft, matches README.md)
 * No instance macros here: socgen assigns slots and writes them to soc.h. */
#ifndef CLKGEN_REGS_H
#define CLKGEN_REGS_H
#include "tester_common.h"   /* components/include */

#define CLKG_ID_VALUE  FOURCC('C','L','K','G')
#define CLKG_NCH       4

typedef struct {
    volatile uint32_t INC;      /* +0x0 */
    volatile uint32_t PHASE;    /* +0x4 */
    volatile int32_t  DRIFT;    /* +0x8 */
    volatile uint32_t JITTER;   /* +0xC [4:0] */
} CLKG_Ch;

typedef struct {
    volatile const uint32_t ID;      /* 0x00 */
    volatile uint32_t CTRL;          /* 0x04 [0] SYNC [2] DRIFT_RUN */
    volatile uint32_t STATUS;        /* 0x08 */
    volatile uint32_t EN;            /* 0x0C */
    volatile uint32_t DRIFT_PERIOD;  /* 0x10 */
    volatile uint32_t DBG_SEL;       /* 0x14 */
    volatile uint32_t LFSR_SEED;     /* 0x18 */
    uint32_t _rsv[7];                /* 0x1C-0x37 */
    volatile const uint32_t INFO;    /* 0x38 */
    volatile const uint32_t CLK_HZ;  /* 0x3C */
    CLKG_Ch CH[CLKG_NCH];            /* 0x40 + 0x10*k */
} CLKG_TypeDef;

_Static_assert(offsetof(CLKG_TypeDef, CLK_HZ) == 0x3C, "CLKG map");
_Static_assert(offsetof(CLKG_TypeDef, CH)     == 0x40, "CLKG map");

#define CLKG_CTRL_SYNC       (1u << 0)
#define CLKG_CTRL_DRIFT_RUN  (1u << 2)
#endif
