# 03_uart_tester: generic UART with dual-clock test knobs (ID "UART", slot assigned by socgen)

**Status:** v1.0 RTL simulated (8N1, normal UART + dual NCO + sample phase + loopback). Tester extension still a draft.

## Purpose
This block sends frames with one clock and receives them with **another**. It counts every kind of error, so C code can map how much baud mismatch, sample-point shift, drift and jitter a UART link tolerates. This is the "two clock sources + loopback" lab.

```
INC_TX NCO (1× baud)    ──► TX engine ──► tx_o ──┬─(LOOP=0 internal)──┐
                               ▲ PATTERN/INJECT    └─► pin 39 (LOOP=1) ─ wire ─ pin 40 ─┐
INC_RX NCO (16× baud)   ──► RX engine ◄── rx_i ◄──────────────────────────────────────┘
                               │ SAMPLE_PHASE, MAJORITY
                               └─► checker (compares with the TX pattern) ──► counters, DONE/PASS
```

The TX and RX baud rates are the block's own INC_TX / INC_RX registers (no `02_clkgen` needed), so a ppm offset is just a different INC value.

## Build-time parameters
| Parameter | Default | Note |
|---|---|---|
| `OVS` | 16 | RX oversampling factor (fixed in v1.0) |
| `BAUD` | 115 200 | Reset baud rate (per instance, from the manifest) |
| `MAX_BITS` | 9 | Data bits supported |
| `PINS` | TX 39, RX 40 | External loopback pins, 3.3 V bank. Proposed, check against the schematic. |

## Register map (v1.0, generic: a normal MCU UART + clock-uncertainty knobs)

The block works as a **plain UART** that any SoC can include (`type = "uart"` in a socgen manifest, as many instances as there are slots and pins). It also has **separate TX and RX baud NCOs**, so one instance in internal loopback is already a dual-clock test. The pattern/counter tester extension (0x40+) is planned as a build-time option `TESTER = 1`.

RTL: `rtl/uart_apb.v`. C: `uartx_regs.h`, `fw/uartx.c/.h` (driver functions take the instance pointer). Status: simulated (`components/sim/tb_apb.v`: loopback shmoo, ppm × sample phase).

| Offset | Name | Access | Reset | Meaning |
|---|---|---|---|---|
| 0x00 | ID | RO | `0x5541_5254` "UART" | |
| 0x04 | CTRL | RW | 0 | [8] IRQ_EN, [10] RXIE (IRQ while RX_VALID), [11] TXIE (IRQ while TX idle) |
| 0x08 | STATUS | RO/W1C | 0 | [3] TX_OVR (W1C, write while TX holding full), [4] TX_BUSY, [5] RX_VALID, [6] RX_OVR (W1C), [7] FRAME_ERR (W1C) |
| 0x0C | FRAME | RW | 8 | Reserved for data bits/parity/stop (v1.0 is 8N1 only) |
| 0x10 | INC_TX | RW | BAUD·2³²/CLK_HZ | TX baud NCO |
| 0x14 | INC_RX | RW | 16·BAUD·2³²/CLK_HZ | RX 16× oversampling NCO, **set independently of TX** |
| 0x18 | RX_CFG | RW | 8 | [3:0] sample phase (which of the 16 sub-bit ticks samples; 8 = mid-bit) |
| 0x1C | TXDATA | WO | | Write = send byte (double-buffered) |
| 0x20 | RXDATA | RO | | Last byte; reading clears RX_VALID |
| 0x24 | LOOP | RW | 0 | [0] internal loopback TX → RX |
| 0x38 | INFO | RO | | [31:24] major, [23:16] minor, [15:8] instance, [7:0] slot |
| 0x3C | CLK_HZ | RO | | |
| 0x40+ | (tester) | | | PATTERN, COUNT, GAP, INJECT, TX_SENT, RX_OK, ERR_FRAME, ERR_PARITY, ERR_DATA, ERR_LOST, FIRST_ERR — planned for `TESTER = 1` |

Simulated loopback shmoo (rows = RX ppm, columns = sample phase 0..15, `#` = 4/4 bytes OK):
```
  -60000 ppm  #######.........
  -30000 ppm  ############....
       0 ppm  .##############.
  +30000 ppm  .....###########
  +60000 ppm  .........#######
```
A slower RX needs an earlier sample point and a faster one a later point, as theory predicts. At mid-bit (phase 8) the link holds to about ±5 %.

## Tunable parameters → test purpose

| Knob | Where | Sweep | What it shows |
|---|---|---|---|
| RX baud offset | INC_RX | −6 % … +6 % | Tolerance window (theory for 8N1 with mid-bit sampling: about ±4.7 %) |
| SAMPLE_PHASE | RX_CFG | 0 … 15 | Window shrinks as the sample point leaves mid-bit |
| FRAME bits/parity | FRAME | 5N1 … 9E2 | Longer frames accumulate more error and need tighter clocks |
| GAP | GAP | 0 … 2 | Back-to-back frames give no chance to resync |
| DRIFT / JITTER | clkgen | as in 02 | Margin loss |
| INJECT | INJECT | on/off | **Tests the tester:** the checker must catch the injected errors |

## Test recipes
- **U1 sanity:** internal loop, 0 ppm, COUNT = 10 000. Expect PASS.
- **U2 tester self-test:** INJECT flips bit 3 every 10th frame. Expect ERR_DATA = COUNT/10 exactly. If not, the checker is wrong, not the link.
- **U3 shmoo:** ppm (−60 000 … +60 000, step 2 500) × SAMPLE_PHASE (0..15). Print a `.`/`#` map over UART0, like `i2c_tester`. Compare the measured edges with theory.
- **U4 dual clock:** TX at the nominal rate, RX at +2 % with DRIFT +1 ppm/ms over COUNT = 100 000. Find the frame where errors start.
- **U5 external:** LOOP = 1 with a wire from pin 39 to pin 40. The result should match U3; any difference is from the pins and synchronizer.
- **U6 DUT = the M3's own UART0:** wire UART0 TX (pin 44) to the tester RX (pin 40), LOOP = 2, and have the firmware send the PRBS. Sweep the RX ppm to **measure UART0's real baud error**.

## C API sketch
```c
void     uartt_config(unsigned bits, unsigned parity, unsigned stop2, unsigned pattern);
t_result uartt_run(uint32_t count, uint32_t timeout_spins);
void     uartt_counts(uartt_counts_t *out);
int      uartt_shmoo(int32_t ppm_lo, int32_t ppm_hi, int32_t step, uint8_t map[][16]);
```
