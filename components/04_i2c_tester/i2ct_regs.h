/* i2ct_regs.h - 04_i2c_tester register map (draft, matches README.md)
 * No instance macros here: socgen assigns slots and writes them to soc.h. */
#ifndef I2CT_REGS_H
#define I2CT_REGS_H
#include "tester_common.h"   /* components/include */

#define I2CT_ID_VALUE  FOURCC('I','2','C','T')

typedef struct {
    volatile const uint32_t ID;        /* 0x00 */
    volatile uint32_t CTRL;            /* 0x04 [4] MODE [5] MODEL_EN */
    volatile uint32_t STATUS;          /* 0x08 [3] NACK [4] SETUP_VIOL */
    volatile uint32_t TARGET;          /* 0x0C [6:0] addr [9:8] ptr */
    volatile uint32_t WDATA;           /* 0x10 */
    volatile uint32_t EXPECTED;        /* 0x14 */
    volatile uint32_t T_LOW;           /* 0x18 */
    volatile uint32_t T_HIGH;          /* 0x1C */
    volatile uint32_t T_SU;            /* 0x20 */
    volatile uint32_t T_SMP;           /* 0x24 */
    volatile uint32_t T_BUF;           /* 0x28 */
    volatile const uint32_t RDATA;     /* 0x2C */
    volatile uint32_t MODEL_TVD;       /* 0x30 lab only */
    volatile uint32_t MODEL_TSU;       /* 0x34 lab only */
    volatile const uint32_t INFO;      /* 0x38 */
    volatile const uint32_t CLK_HZ;    /* 0x3C */
    volatile const uint32_t STRETCH;   /* 0x40 */
    volatile uint32_t T_HD_STA;        /* 0x44 */
    volatile uint32_t T_SU_STO;        /* 0x48 */
} I2CT_TypeDef;

_Static_assert(offsetof(I2CT_TypeDef, T_SMP)    == 0x24, "I2CT map");
_Static_assert(offsetof(I2CT_TypeDef, CLK_HZ)   == 0x3C, "I2CT map");
_Static_assert(offsetof(I2CT_TypeDef, T_SU_STO) == 0x48, "I2CT map");

#define I2CT_CTRL_MODE       (1u << 4)
#define I2CT_CTRL_MODEL_EN   (1u << 5)
#define I2CT_ST_NACK         (1u << 3)
#define I2CT_ST_SETUP_VIOL   (1u << 4)
#endif
