/* pattern_regs.h - 07_pattern vector engine register map (matches README.md).
 * No instance macros here: socgen assigns slots and writes them to soc.h. */
#ifndef PATTERN_REGS_H
#define PATTERN_REGS_H
#include "tester_common.h"   /* components/include */

#define PATG_ID_VALUE  FOURCC('P','A','T','G')

/* 2-bit code per channel per step */
#define PAT_D0  0u   /* drive low */
#define PAT_D1  1u   /* release (high via pull-up), not compared = don't care */
#define PAT_E0  2u   /* release, expect 0 at end of step */
#define PAT_E1  3u   /* release, expect 1 at end of step */
#define PAT_STEP(c0, c1, c2, c3) ((uint8_t)((c0) | ((c1) << 2) | ((c2) << 4) | ((c3) << 6)))

typedef struct {
    volatile const uint32_t ID;          /* 0x00 */
    volatile uint32_t CTRL;              /* 0x04 [0] GO [1] ABORT [2] LOOP (ch0<->ch1, ch2<->ch3) [8] IRQ_EN [9] STOP_ON_FAIL */
    volatile uint32_t STATUS;            /* 0x08 [0] BUSY [1] DONE W1C [2] PASS [3] FAIL */
    volatile uint32_t INC;               /* 0x0C step-rate NCO: f_step * 2^32 / CLK_HZ (steps >= 2 clocks) */
    volatile uint32_t START;             /* 0x10 first step */
    volatile uint32_t LEN;               /* 0x14 number of steps */
    volatile uint32_t MEM_ADDR;          /* 0x18 index for STIM_DATA / CAP_DATA */
    volatile uint32_t STIM_DATA;         /* 0x1C WO: write step word, MEM_ADDR++ */
    volatile const uint32_t CAP_DATA;    /* 0x20 RO: recorded pins [3:0] of step MEM_ADDR, MEM_ADDR++ */
    volatile const uint32_t FAIL_COUNT;  /* 0x24 */
    volatile const uint32_t FIRST_FAIL;  /* 0x28 step index of the first mismatch */
    volatile const uint32_t FAIL_CH;     /* 0x2C channel mask of the first mismatch */
    volatile uint32_t IDLE;              /* 0x30 [3:0] pull channel low while idle */
    uint32_t _rsv;                       /* 0x34 */
    volatile const uint32_t INFO;        /* 0x38 */
    volatile const uint32_t CLK_HZ;      /* 0x3C */
    volatile const uint32_t DEPTH;       /* 0x40 steps in memory */
    volatile const uint32_t PINS;        /* 0x44 live pin levels [3:0] */
} PATG_TypeDef;

_Static_assert(offsetof(PATG_TypeDef, CAP_DATA) == 0x20, "PATG map");
_Static_assert(offsetof(PATG_TypeDef, PINS)     == 0x44, "PATG map");

#define PATG_CTRL_LOOP          (1u << 2)
#define PATG_CTRL_STOP_ON_FAIL  (1u << 9)
#endif
