# Tester components (draft)

**Status:** 2026-12-04. Components are **generic**: any number of instances, slot chosen at build time by `tools/socgen.py` (see *Building a custom MCU* below). RTL + driver + self-test exist and pass simulation for `01_sys`, `03_uart_tester` (generic UART), `04_i2c_tester` and `07_pattern` (vector engine); `02`, `05`, `06` are still specs.

Each subfolder is one block of the "FPGA tester MCU": a hard Cortex-M3 plus custom APB2 peripherals. **Every timing value is a register**, so C code can sweep it (shmoo) without rebuilding the bitstream. This is how we model clock uncertainty.

| Folder | Block | Example slot (socgen assigns the real one) | Example base | ID |
|---|---|---|---|---|
| `00_empu_core/` | Cortex-M3 IP configuration (build-time only) | – | – | – |
| `01_sys/` | System: ID, scratch, cycle counter, IRQ collector, debug LEDs | 1 | `0x4000_2400` | `"SYS0"` |
| `02_clkgen/` | NCO clock/tick generator: frequency, phase, drift, jitter | 2 | `0x4000_2500` | `"CLKG"` |
| `03_uart_tester/` | UART with separate TX/RX clocks, loopback, error counting | 3 | `0x4000_2600` | `"UART"` |
| `04_i2c_tester/` | I2C master tester + ADS1115 golden model | 4 | `0x4000_2700` | `"I2CT"` |
| `05_spi_tester/` | SPI master tester with MISO sample offset + golden model | 5 | `0x4000_2800` | `"SPIT"` |
| `06_tcap/` | Timer/capture instrument: period, pulse width, edge count | 6 | `0x4000_2900` | `"TCAP"` |
| `07_pattern/` | Vector engine: plays/records/compares bit patterns on 4 open-drain pins (any serial protocol as data) | 7 | `0x4000_2A00` | `"PATG"` |
| `include/` | Shared C header (`tester_common.h`) | | | |

The slot base is `0x4000_2400 + 0x100 × (n − 1)`, per Gowin `gw1ns4c.h`. It hasn't been tested on hardware yet; `01_sys` exists to settle that.

## Common register conventions (every peripheral)

| Offset | Name | Access | Meaning |
|---|---|---|---|
| 0x00 | ID | RO | Four ASCII characters. The driver checks it first. |
| 0x04 | CTRL | RW | [0] GO (self-clearing), [1] ABORT (self-clearing), [8] IRQ_EN, other bits per block |
| 0x08 | STATUS | RO/W1C | [0] BUSY (RO), [1] DONE (W1C), [2] PASS (RO), [3] ERR (W1C) |
| 0x0C–0x37 | block-specific | | Tunable parameters, in **clock cycles** or **NCO increments** |
| 0x40–0xFF | block-specific | | Per-channel registers and result counters (each slot has 256 bytes) |
| 0x38 | INFO | RO | `[31:24]` major, `[23:16]` minor, `[15:8]` instance number, `[7:0]` slot. Firmware checks the slot to catch a wrong address map. |
| 0x3C | CLK_HZ | RO | Fabric clock in Hz, so C can convert ns to cycles |

Rules (from `course/custom_peripherals.md` §5):
- One parameter per register.
- The reset value is a safe, in-spec default.
- Parameters may change only while BUSY = 0.
- Sticky flags are W1C.
- "Lab only" golden-model knobs live in a separate, clearly marked range (0x30–0x37).

## Parameter classes (use these words in specs and prompts)

| Class | Where it lives | Changed by | Example |
|---|---|---|---|
| **Build-time** | Verilog `parameter` / IP `config.v` | Rebuild (minutes) | FIFO depth, number of NCO channels, SRAM size |
| **Run-time tunable** | APB register | C code (µs) | `T_LOW`, `INC_TX`, `MISO_SMP` |
| **Fault injection** | APB register, lab-only | C code | Bit flip every k frames, jitter amplitude |
| **Golden-model knob** | APB register, lab-only | C code | `MODEL_TVD`, `MODEL_TSU` |
| **Result / measurement** | APB register, RO | Hardware | Error counts, `RDATA`, measured period |

## Pin budget (3.3 V bank 0/1 only: pins 10, 39–44, 46)

There are only eight 3.3 V pins, so the **external** pins are assigned per lab, and each lab's top level connects only the tester it uses. Internal loopback modes need no pins at all.

| Pin | Fixed use | UART lab | I2C lab | SPI lab | Timer/capture lab |
|---|---|---|---|---|---|
| 10 | LED | | | | |
| 44 | UART0 TX (console) | console | console | console | console |
| 46 | UART0 RX | (U6: free) | console | **SPI CS** | console |
| 39 | | loop TX | | SCK | CAP_IN0 |
| 40 | | loop RX | | MOSI | CAP_IN1 |
| 41 | | | | MISO | DBG / clkgen out |
| 42 | | | SCL | | |
| 43 | | | SDA | | |

All of these are proposals: check them against the Sipeed schematic (header access) before wiring. Pins in the 2.5 V (27–34) and 1.8 V (13–23) banks need level shifters for 3.3 V parts. One open question: hi631 drives 29/31–33 as LVCMOS33, but chatelao lists bank 2 as 2.5 V. Check VCCIO on the schematic.

## Per-component folder layout

```
NN_name/
  README.md     purpose, block diagram, parameters, register map, test recipes, C API, status
  name_regs.h   register struct + IDs + bit masks (draft, matches the README table)
  rtl/          (later) core + APB wrapper
  sim/          (later) testbench + golden model
  fw/           (later) driver name.c + example sweep
```

How to grow a component from draft to working is described in `skills.md` §11 (HW/SW co-design).

## Building a custom MCU from components (`tools/socgen.py`)

Pick components in a manifest, e.g. `socs/i2c2_uart.toml` (2 I2C testers + 1 UART) or `socs/uart3.toml` (3 UARTs):

```toml
[soc]
name = "i2c2_uart"
[console]                      # hard UART0
tx = 44
[[periph]]
type = "i2ct"
name = "i2c_a"
pins = { scl = 42, sda = 43 }
[[periph]]
type = "uart"
name = "uart_a"
pins = { tx = 41, rx = 46 }
params = { BAUD = 9600 }       # optional Verilog parameter override
```

Run from `fpga-bootcamp\`:
```powershell
python tools\socgen.py socs\i2c2_uart.toml --check
```
```powershell
python tools\socgen.py socs\i2c2_uart.toml
```
```powershell
.\soc_builds\i2c2_uart\run.ps1
```
The first command only checks and prints the address map. The second generates `soc_builds\i2c2_uart\`. The third runs IP → gw_sh → GCC → flash (add `-NoProgram` to stop before flashing).

What a component must provide to be "generic" (`component.toml` in its folder):

| Item | Rule |
|---|---|
| RTL module | Standard APB slave ports (`pclk, rst_n, psel, penable, pwrite, paddr[7:0], pwdata, pstrb, prdata, pready, pslverr`) + `irq` + its pins. Parameters `INST`, `SLOT`, `CLK_HZ` (socgen sets them). No global names, no fixed addresses. |
| Pins | Declared in `[[pins]]` with `dir` and `kind` (`pp` or `od`). For `od`, the module has `<pin>_low` (out) and `<pin>_in` (in); socgen builds the tri-state. An unconnected input reads 1. |
| C header | `*_regs.h`: struct + `_Static_assert`s, **no base address**. |
| Driver | Functions take the instance pointer (`uartx_putc(UART_A, c)`), never a global. |
| Self-test | `int <x>_selftest(<T> *p)` returns 0 on pass; must work with no external wiring (loopback or golden model). |
| Resources | Measured LUT/FF from `yowasp-yosys synth_gowin`, used for the budget check. Add `bsram = n` if the block infers block RAM: socgen adds it to the M3 SRAM (`sram_kb/2`) and refuses more than 10. |

The evaluation (what works, limits, measured numbers) is in [GENERIC_SOC.md](GENERIC_SOC.md).
