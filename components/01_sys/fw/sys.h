#ifndef SYS_H
#define SYS_H
#include "sys_regs.h"
#define SYS_ST_PRST_LEVEL (1u << 5)    /* live master_prst level */
int  sys_selftest(SYS_TypeDef *s);      /* 0 = pass */
int  sys_prst_active_low(SYS_TypeDef *s);
#endif
