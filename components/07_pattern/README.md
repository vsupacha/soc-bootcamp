# 07_pattern: vector engine (bit-pattern stimulus + record + compare), ID "PATG"

**Status:** `sim`. The testbench passes, and the generated SoC `socs/pattern_i2c.toml` builds to a bitstream. Not yet run on the board.

## Idea
Any serial bus is a sequence of pin states. The engine plays a **vector** (one word per *step*) on up to 4 open-drain channels. At the end of each step it **records** the pins and **compares** them with what the vector expects. The step rate comes from an NCO register, so one step can be one *sampling point* inside a bit. Example: 4 or 16 steps per I2C bit, and the phase where the slave's bit is checked can be moved.

This is how ATE (chip testers) work. The protocol lives in software (Python makes the vectors, C loads them), not in RTL. A new bus, or a deliberately broken one, needs no new hardware.

```
 tools/i2c_vectors.py ──► vector (2 bits/channel/step) ──► STIM memory (1024 steps)
                                                              │  step tick = NCO(INC)
               pins ch0..ch3 (open-drain) ◄── drive D0 / release ┘
               pins ──► sync ──► CAP memory (recorded waveform)
                         └────► compare with E0/E1 ──► FAIL_COUNT, FIRST_FAIL, FAIL_CH
```

## Step encoding (2 bits per channel, ch0 = bits [1:0])
| Code | Name | Drive | Compare at end of step |
|---|---|---|---|
| 0 | D0 | pull low | no |
| 1 | D1 | release (high through the pull-up) | no (don't care) |
| 2 | E0 | release | expect 0 |
| 3 | E1 | release | expect 1 |

`PAT_STEP(c0, c1, c2, c3)` in `pattern_regs.h` packs a step. For I2C: ch0 = SCL, ch1 = SDA. A master bit drives SDA with D0/D1. A slave bit releases SDA and checks it with E0/E1 at one chosen phase (D1 everywhere else).

## Build-time parameters
| Parameter | Default | Note |
|---|---|---|
| `AW` | 10 | 2^AW steps (1024). Uses 2 BSRAM (stimulus 8 bit + capture 4 bit). |

**BSRAM budget:** the device has 10. The M3 SRAM uses `sram_kb/2` (8 at 16 KB). One engine fits at 16 KB. Two engines need `sram_kb = 8`. socgen checks this (`socs/fail/bsram_overflow.toml`).

## Register map
| Offset | Name | Access | Meaning |
|---|---|---|---|
| 0x00 | ID | RO | `0x5041_5447` "PATG" |
| 0x04 | CTRL | RW | [0] GO, [1] ABORT, [2] LOOP (ch0↔ch1, ch2↔ch3 crossed inside: self-test, no wiring), [8] IRQ_EN, [9] STOP_ON_FAIL |
| 0x08 | STATUS | RO/W1C | [0] BUSY, [1] DONE (W1C), [2] PASS, [3] FAIL |
| 0x0C | INC | RW | Step-rate NCO: `f_step · 2^32 / CLK_HZ`. Default 400 k steps/s (= 100 kHz I2C at 4 steps/bit) |
| 0x10 | START | RW | First step |
| 0x14 | LEN | RW | Number of steps |
| 0x18 | MEM_ADDR | RW | Index for the two data ports |
| 0x1C | STIM_DATA | WO | Write one step, MEM_ADDR++ |
| 0x20 | CAP_DATA | RO | Recorded pins [3:0] of a step, MEM_ADDR++ |
| 0x24 | FAIL_COUNT | RO | Mismatching steps |
| 0x28 | FIRST_FAIL | RO | Step index of the first mismatch |
| 0x2C | FAIL_CH | RO | Channel mask of the first mismatch |
| 0x30 | IDLE | RW | [3:0] channel held low while idle |
| 0x38 | INFO | RO | {major, minor, instance, slot} |
| 0x3C | CLK_HZ | RO | |
| 0x40 | DEPTH | RO | 1024 |
| 0x44 | PINS | RO | Live pin levels |

## Tunable parameters → test purpose
| Knob | Sweep | Checks |
|---|---|---|
| INC (step rate) | 100 kHz … 1 MHz bit rate × steps/bit | Max bus rate the device accepts |
| sample phase (in the vector) | 0 … P−1 of each slave bit | **tVD**: when the slave's data becomes valid after SCL falls |
| master SDA change phase | 0 … P/2 | **tSU;DAT** margin |
| corrupted vectors | flip one expected bit, drop an ACK, glitch SCL | The tester catches faults (testing the tester) |

## Simulation results (`components/sim/run_pattern.ps1`)
- **A loopback:** 4 steps with one deliberate mismatch → `FAIL_COUNT 1`, first fail at step 2.
- **B I2C read** of the ADS1115 model (address 0x48, pointer 1, expect 0x8583): 200 steps at 4 phases/bit → PASS. The recorded SCL/SDA is printed from the capture memory.
- **C corrupted expectation** (one E1 → E0 after step 120) → caught at step 125.
- **D tVD sweep**, 16 phases/bit at 100 kHz (1 phase = 16.9 cycles at 27 MHz):

| model tVD (cycles) | phase 0 … 15 (`#` pass) | first passing phase |
|---|---|---|
| 0 | `################` | 0 (≤ 16 cycles) |
| 40 | `..##############` | 2 (≤ 50) |
| 80 | `.....###########` | 5 (≤ 101) |
| 120 | `.......#########` | 7 (≤ 135) |
| 160 | `................` | never: slower than SCL low time |

The resolution is one phase. Use more phases per bit (with a shorter transaction) for finer steps, or the 04_i2c_tester `T_SMP` knob for cycle resolution.

## Firmware
`fw/pattern.c`: `pat_load`, `pat_set_rate`, `pat_run`, `pat_capture`, `pat_selftest` (LOOP mode, expects exactly one failure at step 3 on ch1).
Vectors: `python tools/i2c_vectors.py --phases 16 --sample 7 --c i2c_vec.h` writes a C array for the firmware.

## Limits
- Open-drain only: the high level relies on the pull-up. Push-pull buses (UART, SPI) work at low rates. A per-channel push-pull option is a candidate.
- Records only at the end of each step, so edges between steps are not seen. Use more steps/bit or 06_tcap for edge timing.
- 1024 steps: one 3-byte I2C read is 200 steps at 4 phases/bit, or 800 at 16.
