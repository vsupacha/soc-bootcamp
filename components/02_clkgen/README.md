# 02_clkgen: NCO clock/tick generator (APB2 slot 2, `0x4000_2500`, ID "CLKG")

**Status:** draft. The NCO itself already works inside `tn4k_hello` and `i2c_tester/rtl/uart_tx.v` (INC = 18 325 193 gives 115 200 Bd at 27 MHz).

## Purpose
This block is "clock uncertainty is a register". It generates the timing references for the other testers, and lets C code make each one **wrong on purpose**:
- **frequency offset** (ppm): models a crystal that is off
- **phase offset**: models clock skew between master and slave
- **drift**: models a slow temperature or aging change
- **jitter**: models a noisy clock

```
           ┌────── channel k (k = 0..3) ──────┐
INC_k ──►(+)──► ACC_k (32-bit) ──► carry ──► tick_k   (1-cycle strobe = baud/bit tick)
  ▲       ▲          └─ MSB ──────────────► clk_k    (≈50 % square wave)
DRIFT_k  JITTER_k(LFSR)  └─ ACC[31:28] ───► phase_k  (16-step position, for sample phase)
PHASE_k loaded into ACC_k on SYNC
```

Outputs `tick_k`, `clk_k` and `phase_k` go to `03_uart_tester` (channel 0 = TX, channel 1 = RX), `05_spi_tester` (channel 2) and to debug pins, where `06_tcap` can measure them.

## Build-time parameters
| Parameter | Default | Note |
|---|---|---|
| `N_CH` | 4 | Channels |
| `ACC_W` | 32 | Resolution = CLK_HZ / 2^32 ≈ 6.3 mHz at 27 MHz |
| `LFSR_W` | 16 | Jitter source |

## Register map

| Offset | Name | Access | Reset | Meaning |
|---|---|---|---|---|
| 0x00 | ID | RO | `0x434C_4B47` "CLKG" | |
| 0x04 | CTRL | RW | 0 | [0] SYNC (self-clearing): load PHASE_k into every ACC_k in the **same** cycle. [2] DRIFT_RUN |
| 0x08 | STATUS | RO | 0 | [0] BUSY (unused, 0) |
| 0x0C | EN | RW | 0x1 | [k] channel k runs |
| 0x10 | DRIFT_PERIOD | RW | 27 000 | Cycles between drift steps (default 1 ms) |
| 0x14 | DBG_SEL | RW | 0 | [1:0] channel to DBG pin A, [5:4] to DBG pin B |
| 0x18 | LFSR_SEED | RW | 0xACE1 | Repeatable jitter sequence |
| 0x38 | VERSION | RO | | |
| 0x3C | CLK_HZ | RO | 27 000 000 | |
| 0x40 + 0x10·k | INC_k | RW | 18 325 193 (115 200 Hz) | f_out = INC × CLK_HZ / 2^32. (`nco_inc()` rounds to 18 325 194; the 0.05 ppm difference doesn't matter.) |
| 0x44 + 0x10·k | PHASE_k | RW | 0 | Start phase, 2^32 = one full period. Applied on SYNC. |
| 0x48 + 0x10·k | DRIFT_k | RW (signed) | 0 | Added to INC_k every DRIFT_PERIOD while DRIFT_RUN = 1 |
| 0x4C + 0x10·k | JITTER_k | RW | 0 | [4:0] J: each cycle add a random value in [0, 2^J) to ACC_k. 0 = off. |

(Per-channel registers sit above 0x40, outside the common 0x0C–0x37 range. Each slot has 256 bytes.)

## Tunable parameters → test purpose

| Knob | Typical sweep | Models | Used by |
|---|---|---|---|
| INC_k ± ppm | −50 000 … +50 000 ppm (±5 %) | Baud-rate mismatch | UART tester shmoo |
| PHASE_k | 0 … 2^32 in 16 or 32 steps | Clock skew / sample point | SPI, I2C offset tests |
| DRIFT_k | ±(INC/10⁶) per ms | Drift during a long frame | UART long-packet test |
| JITTER_k | J = 0 … 20 | Cycle-to-cycle jitter | Margin loss vs. jitter |

## Test recipes
- **C1 accuracy:** route channel 0 to DBG pin A, measure with `06_tcap` (period over 1000 cycles), and compare with the requested frequency. The error should be under 1 cycle per period.
- **C2 ppm sweep:** `INC = nco_inc_ppm(nco_inc(115200, CLK_HZ), ppm)` for ppm in −50 000 … +50 000, step 2 500. Feeds the UART tester.
- **C3 phase step:** set PHASE_1 = k × 2^28 (k = 0..15) and pulse SYNC. Channel 1 now lags channel 0 by k/16 of a period.
- **C4 drift:** DRIFT_0 = +INC/10⁶ (1 ppm per ms). After 100 ms the rate is 100 ppm fast. Watch the UART RX error count rise.
- **C5 jitter:** raise J until the UART tester's errors start, at a fixed ppm. This gives the jitter margin.

## C API sketch
```c
void clkgen_set_hz (unsigned ch, uint32_t hz);          /* uses nco_inc() */
void clkgen_set_ppm(unsigned ch, uint32_t hz, int32_t ppm);
void clkgen_set_phase(unsigned ch, uint32_t frac32);    /* call clkgen_sync() after */
void clkgen_sync(void);
void clkgen_drift(unsigned ch, int32_t inc_per_step, uint32_t period_cycles);
void clkgen_jitter(unsigned ch, unsigned j);
```
