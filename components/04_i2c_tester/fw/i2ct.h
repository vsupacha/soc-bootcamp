#ifndef I2CT_H
#define I2CT_H
#include "i2ct_regs.h"
t_result i2ct_read_reg(I2CT_TypeDef *t, uint8_t addr, uint8_t ptr, uint16_t expect, uint16_t *out);
int      i2ct_find_tvd(I2CT_TypeDef *t);   /* smallest passing T_SMP (cycles), -1 if none */
int      i2ct_selftest(I2CT_TypeDef *t);
#endif
