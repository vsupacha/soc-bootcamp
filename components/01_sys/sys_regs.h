/* sys_regs.h - 01_sys register map (draft, matches README.md)
 * No instance macros here: socgen assigns slots and writes them to soc.h. */
#ifndef SYS_REGS_H
#define SYS_REGS_H
#include "tester_common.h"   /* components/include */

#define SYS_ID_VALUE   FOURCC('S','Y','S','0')

typedef struct {
    volatile const uint32_t ID;          /* 0x00 */
    volatile uint32_t CTRL;              /* 0x04 */
    volatile uint32_t STATUS;            /* 0x08 [4] RESET_SEEN */
    volatile uint32_t SCRATCH;           /* 0x0C reset 0xA5A55A5A */
    volatile uint32_t SCRATCH_B;         /* 0x10 byte-lane test */
    volatile const uint32_t CYCLE;       /* 0x14 */
    volatile const uint32_t CYCLE_LATCH; /* 0x18 */
    volatile uint32_t TRIG;              /* 0x1C WO */
    volatile uint32_t IRQ_PENDING;       /* 0x20 W1C */
    volatile uint32_t IRQ_MASK;          /* 0x24 */
    volatile uint32_t LED;               /* 0x28 */
    volatile uint32_t IRQ_TEST;          /* 0x2C WO */
    uint32_t _rsv[2];                    /* 0x30-0x37 */
    volatile const uint32_t INFO;        /* 0x38 */
    volatile const uint32_t CLK_HZ;      /* 0x3C */
} SYS_TypeDef;

_Static_assert(offsetof(SYS_TypeDef, IRQ_PENDING) == 0x20, "SYS map");
_Static_assert(offsetof(SYS_TypeDef, CLK_HZ) == 0x3C, "SYS map");

#define SYS_ST_RESET_SEEN (1u << 4)
#endif
