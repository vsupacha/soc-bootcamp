#ifndef PATTERN_H
#define PATTERN_H
#include "pattern_regs.h"
void     pat_load(PATG_TypeDef *p, uint32_t at, const uint8_t *steps, uint32_t n);
void     pat_set_rate(PATG_TypeDef *p, uint32_t steps_per_s);
t_result pat_run(PATG_TypeDef *p, uint32_t at, uint32_t n, uint32_t timeout_spins);
void     pat_capture(PATG_TypeDef *p, uint32_t at, uint8_t *out, uint32_t n);
int      pat_selftest(PATG_TypeDef *p);
#endif
