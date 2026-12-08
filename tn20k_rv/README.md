# tn20k_rv: PicoRV32 RISC-V SoC on the Tang Nano 20K

A small RV32IM system for the Tang Nano 20K (GW2AR-LV18QN88C8/I7) at the board's 27 MHz clock, so the MS5351 clock chip needs no setup.

It has the fundamental SoC components:
- CPU and 32 KB of RAM;
- LED, button and UART registers;
- a **timer**;
- a small **interrupt controller**.

The firmware is built into the bitstream. This is the SoC used in "5 ขั้นสู่ชิปทดสอบ (Tang Nano 20K)" and in `skills.md` §15.

## Verified on the board, 2026-12-08 (SRAM load)
- The UART banner appears on COM7 at 115200, `INFO = 0x52560002`.
- **Timer interrupt:** the LEDs count in binary at 4 Hz. Pressing `t` changes the rate to 16 Hz and then 1 Hz; the `i` counts match the rate.
- **UART receive interrupt:** back-to-back characters are echoed as `[c]`, with no losses thanks to the 16-byte receive FIFO.
- **S1 button interrupt:** counted correctly in simulation, but S1 has not been pressed on the board yet.
- **Resources:** 17% of the logic, 17/46 block RAMs, no DSP blocks. Fmax is 93.4 MHz against 27 MHz.

## Layout
| Path | What |
|---|---|
| `hw/soc_top.v` | SoC top: reset, PicoRV32, 32 KB RAM (4 byte lanes, preloaded), LED/BTN/UART/timer/IRQ registers; `uart` with a 16-byte RX FIFO |
| `hw/vendor/picorv32.v` | YosysHQ PicoRV32, unmodified (ISC licence in `LICENSE_picorv32`) |
| `hw/soc_top.cst`, `.sdc`, `build.tcl` | Pins, 27 MHz constraint, Gowin `gw_sh` batch build |
| `hw/tb_soc.v` | Whole SoC with the real firmware: UART decode, timer, UART RX and S1 interrupts |
| `fw/start.S` | Reset at 0x0; PicoRV32 interrupt entry at 0x10 (saves registers, calls `irq_handler`, `retirq`) |
| `fw/picorv32_ops.h` | PicoRV32's non-standard interrupt instructions (`getq`, `retirq`, `maskirq`) |
| `fw/soc.h` | Register map |
| `fw/main.c` | Interrupt handler, console, commands |
| `fw/mkhex.py`, `link.ld` | Firmware → `hw/fw_b0..3.hex`; single-RAM linker script |
| `run.ps1` | One command: firmware → (simulation or bitstream) → program → read UART |

## Memory map
| Address | Name | Access | Meaning |
|---|---|---|---|
| `0x0000_0000` | RAM | RWX | 32 KB code, data and stack; reset vector 0; interrupt entry `0x10` |
| `0x8000_0000` | LED | R/W | bits[5:0], 1 = LED on (pins are active-low; inverted in hardware) |
| `0x8000_0004` | BTN | R | bit0 = S1 (pin 88) level |
| `0x8000_0008` | UART_DATA | W / R | Write: send. Read: oldest received byte, removes it (16-byte FIFO) |
| `0x8000_000C` | UART_STAT | R | bit0 TX_BUSY, bit1 RX_VALID |
| `0x8000_0010` | INFO | R | `0x52560002` |
| `0x8000_0020` | IRQ_PEND | R / W1C | bit0 TIMER, bit1 UART_RX (level), bit2 BTN, bit3 free |
| `0x8000_0024` | IRQ_EN | R/W | same layout. CPU IRQ line 3 = OR of (pending AND enabled) |
| `0x8000_0030` | TIMER_LOAD | R/W | period − 1, in clock cycles |
| `0x8000_0034` | TIMER_COUNT | R | counts down to 0, then reloads and sets IRQ_PEND.TIMER |
| `0x8000_0038` | TIMER_CTRL | R/W | bit0 enable; a write also reloads the count |
| `0x8000_1000..3FFF` | — | | free pages for new peripherals |

PicoRV32 IRQ lines 1 and 2 belong to the CPU itself: illegal instruction / EBREAK, and misaligned access. The handler reports which one and halts with `101010` on the LEDs.

## Interrupt controller and timer
- **Event or level:**
  - TIMER and BTN are *events*: a one-cycle pulse sets a latch, and firmware clears it by writing 1 to the same bit of IRQ_PEND.
  - UART_RX is a *level*: it stays pending while the FIFO holds a byte, so the handler must drain the FIFO.
- **To the CPU:** the controller ORs `IRQ_PEND & IRQ_EN` onto PicoRV32 IRQ line 3, which is set as level-sensitive (`LATCHED_IRQ = 32'hFFFF_FFF7`). The CPU jumps to `0x10` while the line stays high and the CPU has not masked it.
- **Firmware order in `main()`:** set the timer, clear stale events, set IRQ_EN, then `maskirq(0)`. PicoRV32 starts with all lines masked.
- **Adding a source:** bit 3 is free.
  - In `soc_top.v`, set `irq_latch[3]` from the new block's done pulse. Bit 3 is already in the write-1-to-clear mask (`4'b1101`).
  - In `soc.h` and `irq_handler`, add the bit.

## Use
```powershell
.\run.ps1 -Step sim    # firmware + whole-SoC simulation, no board
.\run.ps1              # firmware + bitstream + load SRAM + read COM7 for 3 s
```
- Console commands on COM7 at 115200:
  - `i`: interrupt counts, and how many cycles printing took (`rdcycle`);
  - `t`: next timer rate (4, 16, 1 Hz);
  - `h`: help.
- Other characters are echoed as `[c]`.
- Close any terminal on COM7 before running `run.ps1`, which reads the port after loading.
- The default load goes to SRAM; a power cycle brings back the factory LiteX demo from flash.
- A firmware change needs a full Gowin rebuild, about 2 minutes.

### Tools
- Gowin EDA 1.9.11.03 Education (`GOWIN_HOME`).
- xPack `riscv-none-elf-gcc` 15.2.0-1 (`RV_GCC_BIN`).
- Python 3 (`py`).
- OSS CAD Suite, for `iverilog` and `vvp` (`OSS_CAD`).

## Not done yet
- **S1:** the button interrupt hasn't been checked on the board.
- **Flash:** `-Flash` (programmer op 9, external flash) hasn't been tried.
- There is no UART bootloader, so every firmware change rebuilds the bitstream.
