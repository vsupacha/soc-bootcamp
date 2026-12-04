# 05_spi_tester: SPI master tester with sample offset (APB2 slot 5, `0x4000_2800`, ID "SPIT")

**Status:** draft. The target chip is still an **open decision** (see handoff). Until it's chosen, the golden model is a generic "echo" slave.

## Purpose
SPI has one shared clock (SCK), so "clock uncertainty" here means **offset**: the delay between the SCK edge and the moment data is valid or sampled. This block drives SCK/MOSI/CS with adjustable timing and samples MISO at an **adjustable offset**. That measures the slave's clock-to-output delay (tV) and its setup and hold needs.

```
             T_HALF, T_CSS, T_CSH, T_CSW
C regs ──► SCK/CS generator ──┬──► SCK, CS ──► pins 39 / 46 ──► DUT
           T_MOSI (launch skew)└──► MOSI ─────► pin 40 ──────────► DUT
           T_MISO_SMP (sample offset) ◄── MISO ◄── pin 41 ◄──────── DUT
                                   └──(MODEL_EN)── spi_model (MODEL_TV, MODEL_TSU)
                                   └──(LOOP)────── MOSI → MISO internally
```

## Build-time parameters
| Parameter | Default | Note |
|---|---|---|
| `MAX_BITS` | 32 | Longest transfer |
| `SYNC_STAGES` | 2 | MISO synchronizer (fixed offset, calibrated like I2C) |
| `SCK_SRC` | counter | Option: take SCK from `02_clkgen` ch2 for fractional rates |

## Register map

| Offset | Name | Access | Reset | Meaning |
|---|---|---|---|---|
| 0x00 | ID | RO | `0x5350_4954` "SPIT" | |
| 0x04 | CTRL | RW | 0 | [0] GO, [1] ABORT, [5] MODEL_EN, [6] LOOP (MOSI→MISO internal), [8] IRQ_EN |
| 0x08 | STATUS | RO/W1C | 0 | [0] BUSY, [1] DONE, [2] PASS, [3] ERR (mismatch), [4] SETUP_VIOL (model) |
| 0x0C | MODE | RW | 0 | [1:0] SPI mode (CPOL, CPHA), [2] LSB first |
| 0x10 | NBITS | RW | 8 | 1 … 32 |
| 0x14 | T_HALF | RW | 14 | SCK half period, cycles (14 → 964 kHz at 27 MHz) |
| 0x18 | T_CSS | RW | 14 | CS falling → first SCK edge |
| 0x1C | T_CSH | RW | 14 | Last SCK edge → CS rising |
| 0x20 | T_MOSI | RW | 0 | Extra MOSI launch delay after the launch edge (models skew) |
| 0x24 | T_MISO_SMP | RW | 14 | MISO sample point, in cycles **after the slave's launch edge** (default = T_HALF, the normal sample edge) |
| 0x28 | TXDATA | RW | 0x9F | Word to send |
| 0x2C | RXDATA | RO | 0 | Word received |
| 0x30 | MODEL_TV | RW | 0 | **Lab only:** model's MISO valid delay after its launch edge |
| 0x34 | MODEL_TSU | RW | 0 | **Lab only:** model's MOSI setup requirement |
| 0x38 | VERSION | RO | | |
| 0x3C | CLK_HZ | RO | 27 000 000 | |
| 0x40 | EXPECTED | RW | 0 | Expected RXDATA |
| 0x44 | MASK | RW | 0xFFFF_FFFF | Bits that count in the compare |
| 0x48 | T_CSW | RW | 27 | CS high time between repeated transfers |
| 0x4C | COUNT | RW | 1 | Repeat the transfer COUNT times (statistics) |
| 0x50 | ERR_COUNT | RO | 0 | Transfers that mismatched |

## Tunable parameters → test purpose

| Knob | Sweep | Measures |
|---|---|---|
| T_MISO_SMP | 0 … 2·T_HALF | **tV** (clock-to-MISO valid) and MISO hold: the passing window's left and right edges |
| T_HALF | down to 2 | Maximum SCK rate (the window closes when tV > T_HALF) |
| T_MOSI | 0 … T_HALF | Slave setup/hold on MOSI |
| T_CSS, T_CSH, T_CSW | spec min ± 50 % | CS timing margins |
| MODE | 0…3 | Wrong-mode detection (a classic participant bug) |
| COUNT | 1 … 10⁴ | Marginal points pass only sometimes: report the error **rate** |

## Test recipes
- **S1 loop:** LOOP = 1, all four modes, PRBS words. Expect PASS.
- **S2 calibrate:** MODEL_EN = 1, MODEL_TV = 0, 4, 8 …; the first passing T_MISO_SMP minus MODEL_TV = the fixed offset.
- **S3 shmoo:** rows = T_HALF (14 … 2), columns = T_MISO_SMP (0 … 2·T_HALF), COUNT = 100. Print the error rate as `.`, `+` or `#`.
- **S4 real chip** (once chosen): read its ID or status register and report tV in ns.

## C API sketch
```c
void     spit_config(unsigned mode, unsigned nbits, uint32_t sck_hz);
t_result spit_xfer(uint32_t tx, uint32_t expect, uint32_t mask, uint32_t *rx);
int      spit_window(unsigned *left, unsigned *right);    /* passing T_MISO_SMP range */
```
