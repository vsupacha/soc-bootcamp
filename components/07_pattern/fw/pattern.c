/* pattern.c - driver for the 07_pattern vector engine (any instance: pass its pointer). */
#include "pattern.h"

void pat_load(PATG_TypeDef *p, uint32_t at, const uint8_t *steps, uint32_t n)
{
    p->MEM_ADDR = at;
    for (uint32_t i = 0; i < n; i++) p->STIM_DATA = steps[i];
}

void pat_set_rate(PATG_TypeDef *p, uint32_t steps_per_s)
{
    p->INC = nco_inc(steps_per_s, p->CLK_HZ);
}

t_result pat_run(PATG_TypeDef *p, uint32_t at, uint32_t n, uint32_t timeout_spins)
{
    p->START = at;
    p->LEN = n;
    p->STATUS = ST_DONE;                                 /* W1C */
    p->CTRL |= CTRL_GO;
    while (!(p->STATUS & ST_DONE))
        if (timeout_spins-- == 0) { p->CTRL |= CTRL_ABORT; return T_TIMEOUT; }
    return (p->STATUS & ST_PASS) ? T_OK : T_FAIL;
}

void pat_capture(PATG_TypeDef *p, uint32_t at, uint8_t *out, uint32_t n)
{
    p->MEM_ADDR = at;
    for (uint32_t i = 0; i < n; i++) out[i] = (uint8_t)p->CAP_DATA;
}

/* Self-test in LOOP mode (ch0<->ch1 crossed): 3 good steps + 1 deliberate mismatch.
 * Pass = exactly one failure, reported at step 3 on ch1. Needs no wiring. 0 = pass. */
int pat_selftest(PATG_TypeDef *p)
{
    static const uint8_t v[4] = {
        PAT_STEP(PAT_D0, PAT_E0, PAT_D1, PAT_D1),
        PAT_STEP(PAT_D1, PAT_E1, PAT_D1, PAT_D1),
        PAT_STEP(PAT_E0, PAT_D0, PAT_D1, PAT_D1),       /* ch1 drives, ch0 checks */
        PAT_STEP(PAT_D0, PAT_E1, PAT_D1, PAT_D1),       /* deliberate mismatch */
    };
    int fails = 0;
    if (p->ID != PATG_ID_VALUE) return 1;
    p->CTRL = PATG_CTRL_LOOP;
    pat_set_rate(p, 1000000);
    pat_load(p, 0, v, 4);
    if (pat_run(p, 0, 4, 1000000) != T_FAIL) fails++;
    if (p->FAIL_COUNT != 1 || p->FIRST_FAIL != 3 || p->FAIL_CH != 2u) fails++;
    p->CTRL = 0;
    return fails;
}
