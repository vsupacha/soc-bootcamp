# 01_sys: system block (APB2 slot 1, `0x4000_2400`, ID "SYS0")

**Status:** draft. This should be the **first** peripheral built (lab P0). It settles the open bus questions before any tester logic exists.

## Purpose
- Prove the APB2 path works: base address, read/write, byte strobes, reset polarity.
- Provide shared services: a free-running cycle counter for timestamps, an interrupt collector, and debug LEDs/pins.

```
APB2 slot1 ──► regs ──► LED/DBG pins
                │
cycle counter ──┤ (32-bit, free-running)
IRQ[6:2] from other blocks ──► PENDING (W1C) & MASK ──► USER_INT0
```

## Build-time parameters
| Parameter | Default | Note |
|---|---|---|
| `CLK_HZ` | 27_000_000 | Reported in register 0x3C |
| `N_IRQ` | 8 | One pending bit per slot |
| `N_DBG` | 4 | Debug output pins (3.3 V bank) |

## Register map (tunable and test registers)

| Offset | Name | Access | Reset | Meaning / test use |
|---|---|---|---|---|
| 0x00 | ID | RO | `0x5359_5330` "SYS0" | Wrong value = wrong base or bitstream |
| 0x04 | CTRL | RW | 0 | [8] IRQ_EN (global enable to USER_INT0) |
| 0x08 | STATUS | RO | 0 | [4] RESET_SEEN: set by APB reset. Tells us the reset polarity worked. |
| 0x0C | SCRATCH | RW | `0xA5A5_5A5A` | Write/readback test. After reset it must read back as the reset value (T2). |
| 0x10 | SCRATCH_B | RW (byte strobes) | 0 | Write with `pstrb` = 0001/0010/… to check byte lanes (T3) |
| 0x14 | CYCLE | RO | 0 | Free-running counter at fabric clock |
| 0x18 | CYCLE_LATCH | RO | 0 | Copy of CYCLE taken when TRIG is written |
| 0x1C | TRIG | WO | – | Write any value: latch CYCLE, pulse DBG[0] for 1 cycle (scope trigger) |
| 0x20 | IRQ_PENDING | RO/W1C | 0 | [n] = slot n requested an interrupt |
| 0x24 | IRQ_MASK | RW | 0 | [n] = forward slot n to USER_INT0 |
| 0x28 | LED | RW | 0 | [0] board LED (pin 10, if not owned by GPIO0), [7:4] DBG pins |
| 0x2C | IRQ_TEST | WO | – | Write bit n: set PENDING[n] by software (tests the ISR path) |
| 0x38 | VERSION | RO | 0x0100_0000 | |
| 0x3C | CLK_HZ | RO | 27 000 000 | |

## Test recipes (firmware `fw/sys_selftest.c`)
- **T1 base:** read ID at slots 1–12. Expect "SYS0" only in slot 1, and 0 or a bus fault elsewhere. This confirms the `APB2_SLOT()` formula.
- **T2 reset polarity:** write SCRATCH = 0, pulse reset (button S2 / `reset_n`), read SCRATCH. If it reads `0xA5A55A5A`, then `master_prst` reset the block and the polarity in the wrapper is right. If it still reads 0, the polarity is wrong or the reset is not connected. Also check STATUS.RESET_SEEN. Simulate both polarities first.
- **T3 byte lanes:** byte and halfword stores (`*(volatile uint8_t*)`) to SCRATCH_B must change only the targeted lanes.
- **T4 clock:** CYCLE delta over a 1000 ms SysTick window ≈ CLK_HZ.
- **T5 interrupt:** IRQ_MASK = 1<<1, IRQ_TEST = 1<<1. The `USER_INT0_Handler` (IRQn 1) must run, then clear PENDING by W1C.
- **T6 bus latency:** time 1000 APB reads with CYCLE, which gives the cycles per access the drivers must budget for.

## C API sketch
```c
t_result sys_probe(void);                 /* T1 */
uint32_t sys_cycles(void);                /* timestamp */
void     sys_irq_route(unsigned slot, int on);
void     sys_dbg_pulse(void);             /* scope trigger */
```
