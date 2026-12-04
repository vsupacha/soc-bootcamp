/* sys.c - 01_sys driver: bus self-test (README tests T1-T4). */
#include "sys.h"

int sys_selftest(SYS_TypeDef *s)
{
    int fails = 0;
    if (s->ID != SYS_ID_VALUE) return 1;
    /* T2 (part): SCRATCH holds its reset value until first written */
    s->SCRATCH = 0x12345678u;
    if (s->SCRATCH != 0x12345678u) fails++;
    s->SCRATCH = ~0x12345678u;
    if (s->SCRATCH != ~0x12345678u) fails++;
    /* T3: byte lanes */
    s->SCRATCH_B = 0;
    *((volatile uint8_t *)&s->SCRATCH_B + 2) = 0xAB;
    if (s->SCRATCH_B != 0x00AB0000u) fails++;
    /* T4 (part): cycle counter runs */
    uint32_t c0 = s->CYCLE;
    for (volatile int i = 0; i < 100; i++) ;
    if (s->CYCLE == c0) fails++;
    return fails;
}

/* master_prst level read while running = its inactive level. */
int sys_prst_active_low(SYS_TypeDef *s)
{
    return (s->STATUS & SYS_ST_PRST_LEVEL) ? 1 : 0;
}
