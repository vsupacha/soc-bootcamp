# 04_i2c_tester: I2C master tester + ADS1115 golden model (APB2 slot 4, `0x4000_2700`, ID "I2CT")

**Status:** the core works. `i2c_tester/rtl/i2c_tester.v` and `ads1115_model.v` pass simulation, and the hard-wired on-board sweep was confirmed on the board (slow blink). Still to do: the APB wrapper (`course/custom_peripherals.md` §6) and moving the sweep from RTL into C.

## Purpose
This block checks that an I2C chip (TI ADS1115) meets its timing, by driving the bus with **adjustable** timing and sampling the chip's answer at an **adjustable** point. A golden model of the chip, with its own adjustable output delay and setup requirement, stands in for the real chip until one is wired up. It also lets us test the tester.

```
          T_LOW/T_HIGH/T_SU/T_BUF            T_SMP (sample point after SCL falls)
C regs ──► SCL/SDA generator ──► open-drain ──► pins 42/43 ──► real ADS1115
                 │                    └──(MODEL_EN)──► ads1115_model (MODEL_TVD, MODEL_TSU)
                 └──► sampler ◄── SDA ── result: RDATA, PASS, NACK, STRETCH, SETUP_VIOL
```

## Build-time parameters
| Parameter | Default | Note |
|---|---|---|
| `SYNC_STAGES` | 2 | Input synchronizer. It adds a **fixed 5-cycle offset** in the measured tVD, which self-calibration removes. |
| `CNT_W` | 16 | Width of the timing counters (max 65 535 cycles = 2.4 ms) |

## Register map (aligned with the common layout; changed from the course draft, see the note)

| Offset | Name | Access | Reset | Meaning |
|---|---|---|---|---|
| 0x00 | ID | RO | `0x4932_4354` "I2CT" | |
| 0x04 | CTRL | RW | 0 | [0] GO, [1] ABORT, [4] MODE (0 read reg, 1 write + readback), [5] MODEL_EN (1 = use the golden model, 0 = pins), [8] IRQ_EN |
| 0x08 | STATUS | RO/W1C | 0 | [0] BUSY, [1] DONE, [2] PASS, [3] NACK, [4] SETUP_VIOL (model, sticky) |
| 0x0C | TARGET | RW | 0x148 | [6:0] 7-bit address (0x48), [9:8] register pointer |
| 0x10 | WDATA | RW | 0 | Word for MODE 1 |
| 0x14 | EXPECTED | RW | 0x8583 | Expected read value (config register reset value) |
| 0x18 | T_LOW | RW | 135 | SCL low, cycles (5 µs at 27 MHz → 100 kHz) |
| 0x1C | T_HIGH | RW | 135 | SCL high |
| 0x20 | T_SU | RW | 40 | SDA setup before SCL rises (master writes) |
| 0x24 | T_SMP | RW | 100 | Sample point after SCL falls (master reads) |
| 0x28 | T_BUF | RW | 135 | Bus free time between STOP and START |
| 0x2C | RDATA | RO | 0 | Last word read |
| 0x30 | MODEL_TVD | RW | 0 | **Lab only:** model's data-valid delay after SCL falls (cycles) |
| 0x34 | MODEL_TSU | RW | 0 | **Lab only:** model's minimum setup (cycles) |
| 0x38 | VERSION | RO | | |
| 0x3C | CLK_HZ | RO | 27 000 000 | |
| 0x40 | STRETCH | RO | 0 | Clock-stretch cycles seen |
| 0x44 | T_HD_STA | RW | 120 | START hold (proposed new knob) |
| 0x48 | T_SU_STO | RW | 120 | STOP setup (proposed new knob) |

> Note: the course draft's table puts STRETCH at 0x30 and the model knobs at 0x34/0x38. This map moves them so that 0x38 = VERSION, the same in every block. Update `course/custom_peripherals.md` §5 when the wrapper is written.

## Tunable parameters → test purpose (limits in parentheses are from the I2C specification; confirm them in the ADS1115 datasheet)

| Knob | Sweep | Checks |
|---|---|---|
| T_LOW, T_HIGH | down to the spec minimum and below (standard mode 4.7 / 4.0 µs; fast mode 1.3 / 0.6 µs) | Max SCL rate the chip accepts |
| T_SMP | 0 … T_LOW | **tVD**: when the chip's SDA becomes valid after SCL falls (I2C spec max, fast mode: 0.9 µs) |
| T_SU | 0 … T_LOW | **tSU;DAT**: how late the master may change SDA before SCL rises |
| T_BUF, T_HD_STA, T_SU_STO | spec min ± 50 % | START/STOP timing margins |
| MODEL_TVD / MODEL_TSU | known values | **Self-calibration**: measure a model with a known delay and subtract the 5-cycle synchronizer offset |

## Test recipes
- **I1 functional:** MODEL_EN = 1, MODE 0, EXPECTED 0x8583. Expect PASS. Then MODE 1 writes 0x8483 and reads it back.
- **I2 calibrate:** MODEL_TVD = 0, 8, 16 …; for each, find the smallest T_SMP that passes. The slope should be 1 and the intercept is the fixed offset (5 cycles, seen in simulation).
- **I3 tVD shmoo:** rows = MODEL_TVD (or the real chip), columns = T_SMP 0..95. This is the same picture the hard-wired top printed, now driven from C.
- **I4 setup:** MODEL_TSU sweep vs. T_SU; check SETUP_VIOL.
- **I5 real chip:** MODEL_EN = 0, pins 42/43 with 2.2–4.7 kΩ pull-ups to 3.3 V. Run I3 and report the measured tVD in ns minus the calibrated offset.

## C API sketch
```c
t_result i2ct_init(void);                                 /* ID check, defaults */
void     i2ct_set_timing_ns(const i2ct_timing_ns_t *t);  /* ns -> cycles via CLK_HZ */
t_result i2ct_read_reg(uint8_t addr, uint8_t ptr, uint16_t expect, uint16_t *out);
int      i2ct_find_tvd(void);                             /* smallest passing T_SMP, in cycles */
```
