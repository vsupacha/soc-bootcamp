# 06_tcap: timer/capture instrument (APB2 slot 6, `0x4000_2900`, ID "TCAP")

**Status:** draft.

## Purpose
This is the tester's **measuring stick**. It measures period, pulse width, edge count and the delay between two signals, all in fabric clock cycles. Use it to:
- check the other blocks (does `02_clkgen` really output 115 200 Hz?)
- measure DUT outputs (e.g. the ADS1115 ALERT/RDY conversion period, the M3 UART0 bit width)
- measure skew between two signals (SCL vs. SDA, SCK vs. MISO).

```
pins 39/40, clkgen clk_k, UART tx, I2C scl/sda, SPI sck/miso ──► SRC_A mux ─┐
                                                       └──► SRC_B mux ─┤► deglitch ► edge detect ► counters
                                                                        └─► RESULT, MIN, MAX, SUM, N
```

## Build-time parameters
| Parameter | Default | Note |
|---|---|---|
| `N_SRC` | 16 | Inputs to each mux |
| `CNT_W` | 32 | 159 s range at 27 MHz |
| Resolution | 1 cycle (37 ns at 27 MHz) | Option for later: sample on both edges (DDR input) for 18.5 ns |

## Register map

| Offset | Name | Access | Reset | Meaning |
|---|---|---|---|---|
| 0x00 | ID | RO | `0x5443_4150` "TCAP" | |
| 0x04 | CTRL | RW | 0 | [0] GO, [1] ABORT, [8] IRQ_EN |
| 0x08 | STATUS | RO/W1C | 0 | [0] BUSY, [1] DONE, [2] PASS (in limits), [3] ERR (timeout) |
| 0x0C | MEAS | RW | 0 | 0 period (A↑→A↑), 1 high time, 2 low time, 3 edge count in WINDOW, 4 delay A-edge → B-edge |
| 0x10 | SRC_A | RW | 0 | [3:0] input select (table below), [4] invert |
| 0x14 | SRC_B | RW | 1 | As SRC_A (used by MEAS 4) |
| 0x18 | EDGE | RW | 0x5 | [1:0] A edge (1 rise, 2 fall, 3 both), [3:2] B edge |
| 0x1C | N_MEAS | RW | 16 | Measurements to accumulate (MIN/MAX/SUM) |
| 0x20 | WINDOW | RW | 27 000 000 | Count window for MEAS 3 (default 1 s) |
| 0x24 | TIMEOUT | RW | 54 000 000 | Give up if no edge arrives (2 s) |
| 0x28 | DEGLITCH | RW | 0 | Ignore pulses shorter than this many cycles |
| 0x2C | LIMIT_LO | RW | 0 | PASS if LIMIT_LO ≤ every result ≤ LIMIT_HI |
| 0x30 | LIMIT_HI | RW | 0xFFFF_FFFF | |
| 0x38 | VERSION | RO | | |
| 0x3C | CLK_HZ | RO | 27 000 000 | |
| 0x40 | RESULT | RO | 0 | Last measurement |
| 0x44 | MIN | RO | | |
| 0x48 | MAX | RO | | MAX − MIN = peak-to-peak jitter |
| 0x4C | SUM | RO | | Mean = SUM / N |
| 0x50 | N | RO | | Measurements done |

Source select (proposed): 0 pin 39, 1 pin 40, 2–5 clkgen clk_0..3, 6 UART-tester TX, 7 UART-tester RX, 8 I2C SCL, 9 I2C SDA, 10 SPI SCK, 11 SPI MISO, 12 M3 UART0 TX, 13 `01_sys` DBG pulse.

## Tunable parameters → test purpose

| Knob | Use |
|---|---|
| MEAS / SRC / EDGE | What to measure |
| N_MEAS | Averaging, and jitter from MAX − MIN |
| DEGLITCH | Reject ringing on long wires |
| LIMIT_LO/HI | Turns a measurement into a **pass/fail test** done in hardware |

## Test recipes
- **M1 self-check:** measure clkgen ch0 set to 1 MHz. Expect 27 ± 1 cycles.
- **M2 jitter:** clkgen JITTER_0 = 0 … 8, MEAS 0, N_MEAS = 1000. Plot MAX − MIN against J.
- **M3 M3 UART0 baud:** SRC 12, MEAS 2 (low time) while the M3 sends 0x55. One bit = 234.4 cycles at 115 200 Bd. Compare with U6 in `03_uart_tester`.
- **M4 ADS1115 data rate:** ALERT/RDY on pin 39 (3.3 V), MEAS 0. Compare the conversion period with the configured SPS and the datasheet tolerance.
- **M5 skew:** MEAS 4, A = I2C SCL fall, B = SDA change. This gives the chip's actual tVD in cycles, a cross-check of `04_i2c_tester` I3.

## C API sketch
```c
t_result tcap_measure(unsigned meas, unsigned src_a, unsigned src_b, unsigned n, tcap_stats_t *out);
uint32_t tcap_freq_hz(unsigned src);   /* MEAS 3 over 1 s, or CLK_HZ / mean period */
```
