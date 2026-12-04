/* i2ct.c - driver for the APB2 I2C tester (any instance: pass its pointer). */
#include "i2ct.h"

t_result i2ct_read_reg(I2CT_TypeDef *t, uint8_t addr, uint8_t ptr, uint16_t expect, uint16_t *out)
{
    t->TARGET   = ((uint32_t)(ptr & 3u) << 8) | (addr & 0x7Fu);
    t->EXPECTED = expect;
    t->CTRL    &= ~I2CT_CTRL_MODE;
    t_result r  = tester_run((TESTER_Hdr *)t, 2000000);
    if (out) *out = (uint16_t)t->RDATA;
    if (r == T_FAIL && (t->STATUS & I2CT_ST_NACK)) return T_FAIL;
    return r;
}

int i2ct_find_tvd(I2CT_TypeDef *t)
{
    uint32_t keep = t->T_SMP;
    int found = -1;
    for (uint32_t s = 0; s < t->T_LOW; s++) {
        t->T_SMP = s;
        if (i2ct_read_reg(t, 0x48, 1, 0x8583, 0) == T_OK) { found = (int)s; break; }
    }
    t->T_SMP = keep;
    return found;
}

/* Self-test against the internal golden model. 0 = pass. */
int i2ct_selftest(I2CT_TypeDef *t)
{
    int fails = 0;
    if (t->ID != I2CT_ID_VALUE) return 1;
    t->CTRL = I2CT_CTRL_MODEL_EN;
    t->MODEL_TVD = 0;
    if (i2ct_read_reg(t, 0x48, 1, 0x8583, 0) != T_OK) fails++;   /* config register */
    if (i2ct_read_reg(t, 0x49, 1, 0x8583, 0) == T_OK) fails++;   /* wrong address must NACK */
    t->MODEL_TVD = 40;                                            /* slower chip, still inside T_SMP = 100 */
    if (i2ct_read_reg(t, 0x48, 1, 0x8583, 0) != T_OK) fails++;
    t->CTRL = 0;
    return fails;
}
