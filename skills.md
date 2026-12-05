---
name: tang-nano-4k-open-flow
description: Set up the open-source FPGA flow (Yosys, nextpnr-himbaechel, Apicula, programmed with Gowin programmer_cli or openFPGALoader) on Windows for the Sipeed Tang Nano 4K, then build, program and check the blink + UART "Hello" test design. Also covers the Cortex-M3 blink (m3_blink), built with Gowin EDA and arm-none-eabi-gcc, the I2C timing tester with a golden ADS1115 model (i2c_tester), the HW/SW co-design workflow for tester peripherals on APB2 (components/: register map, RTL, C driver, test firmware), building a custom MCU from generic components with tools/socgen.py (manifest -> HW, address map, BSP, firmware), and the vector engine (components/07_pattern: serial-bus stimulus/record/compare from bit patterns, tools/i2c_vectors.py). It is the working guide for the 5-stage AI-assisted SoC Bootcamp (S1 dev tools .. S5 full custom serial-comm tester), including how the work is split with ChatGPT (Claude: engineering workflow, components, templates, examples; ChatGPT: review and improve training materials) and how Claude checks those materials before they enter the site. Use when a bootcamp participant is setting up a PC or has trouble detecting or programming the board.
---

# Tang Nano 4K: open-source FPGA flow setup (Windows)

This guide sets up a Windows PC for the SoC Bootcamp. By the end you will have built a design, loaded it onto the Tang Nano 4K and seen its LED blink. Everything was checked on real hardware on 2026-12-03.

**Time:** about 30 minutes. Most of it is downloading.
**You need:**
- A Windows 10 or 11 PC with about 4 GB of free disk space, and admin rights for installing Gowin EDA.
- A Tang Nano 4K and a USB-C **data** cable. Some cables only carry power.
- Optional: a 3.3 V USB-UART dongle, for reading the serial output.

| Step | Tool | What it does |
|---|---|---|
| Synthesis | Yosys (`yowasp-yosys`) | Turns Verilog into a netlist |
| Place and route | nextpnr-himbaechel (`yowasp-nextpnr-himbaechel-gowin`) | Places and routes the netlist on the GW1NSR-4C |
| Bitstream | Apicula (`gowin_pack`) | Writes the netlist out as `.fs` |
| Programming | Gowin `programmer_cli` (default) or openFPGALoader | Loads `.fs` into SRAM or flash over USB-JTAG |

The board's FPGA is the Gowin **GW1NSR-LV4CQN48PC7/I6** (family `GW1NS-4`, JTAG idcode `0x0100981b`), clocked from a 27 MHz crystal on pin 45.

### Bootcamp stages and where this guide covers them

Each stage ends when the team has **evidence**, not when Claude says it is done.

| Stage | Confirm | Evidence | Sections |
|---|---|---|---|
| S1 dev tools | HW flow, SW tools, tester (USB-UART, scope) | logic blink from pure RTL; divider vs NCO ppm table | 1–8 |
| S2 basic SoC | core / bus / memory / GPIO | M3 blink from C; memory map from `blink.map` | 9 |
| S3 customized SoC | core + own UART on APB2 | slow blink (`socs/hello_uart.toml` self-test), "hello, world" from `UART_A` | 11, 12 |
| S4 tunable peripherals | timing values are registers | UART ppm × sample-phase shmoo; I2C `MODEL_TVD` × `T_SMP` calibration | 10, 11 |
| S5 full custom chip | SoC built for the test, vector engine | ADS1115 functional + tVD report (`socs/pattern_i2c.toml`) | 12, 13 |

---

## 1. Install the Python toolchain

You need Python 3.9 or later. Get it from python.org and tick "Add to PATH" in the installer.

> ⚠️ Create the virtual environment **outside** Dropbox, OneDrive and Google Drive. Cloud-sync clients lock files while `pip` is writing them, and the install fails with `WinError 32 ... being used by another process`. Your project files can stay in a synced folder.

In PowerShell, create the virtual environment:
```powershell
python -m venv $env:USERPROFILE\.venvs\fpga
```
Then install the tools into it:
```powershell
& $env:USERPROFILE\.venvs\fpga\Scripts\python.exe -m pip install yowasp-yosys yowasp-nextpnr-himbaechel-gowin apycula
```

These are WebAssembly builds, so there is no compiler to install. The first Yosys run prints "Preparing to run yowasp-yosys. This might take a while...". That only happens once.

Note: the nextpnr package is `yowasp-nextpnr-himbaechel-gowin`. A package named `yowasp-nextpnr-himbaechel` does not exist.

## 2. Install a programmer

**Default: Gowin Programmer.** It comes with Gowin EDA (Education edition) from gowinsemi.com, and the M3 labs need Gowin EDA anyway. It works with the board's **standard FTDI driver**, so there is no Zadig step. `build.ps1` uses `programmer_cli.exe` from it and expects Gowin under `D:\Gowin\Gowin_V1.9.11.03_Education_x64`. If yours is installed somewhere else, set `GOWIN_HOME`:
```powershell
$env:GOWIN_HOME = "C:\Gowin\Gowin_V1.9.11.03_Education_x64"
```

**Optional: OSS CAD Suite.** It provides openFPGALoader as an alternative programmer, plus `iverilog` for simulation.

1. Go to https://github.com/YosysHQ/oss-cad-suite-build/releases and download `oss-cad-suite-windows-x64-YYYYMMDD.tgz`, which is about 580 MB. The newest release sometimes has no Windows file yet; if so, take the one before it.
2. Extract it to `C:\` so you end up with `C:\oss-cad-suite`:
```powershell
tar -xzf $env:USERPROFILE\Downloads\oss-cad-suite-windows-x64-*.tgz -C C:\
```
3. Check that it runs:
```powershell
$env:PATH = "C:\oss-cad-suite\bin;C:\oss-cad-suite\lib;$env:PATH"; openFPGALoader --Version
```

> ⚠️ openFPGALoader needs `C:\oss-cad-suite\lib` on PATH. Without it, the program exits right away and prints nothing. `build.ps1` adds it for you.

OSS CAD Suite also includes `iverilog` and `vvp` for simulation.

## 3. USB driver

The board's USB-JTAG chip shows up as an **FTDI 0403:6010** device with two interfaces:

| Interface | Windows name | Gowin programmer (default) | openFPGALoader |
|---|---|---|---|
| 0 | USB Serial Converter A | FTDI driver (as installed) | **WinUSB** (Zadig) |
| 1 | USB Serial Converter B | FTDI driver (as installed) | leave as it is |

**With the default Gowin programmer, there is nothing to do.** Plug in the board and Windows installs FTDI's driver. Device Manager should show **USB Serial Converter A** and **USB Serial Converter B**.

**Only if you use openFPGALoader**, switch interface 0 to WinUSB with Zadig:

1. Plug in the board and download Zadig from https://zadig.akeo.ie.
2. Choose **Options → List All Devices**.
3. Select **USB Serial Converter A (Interface 0)**. Check the "(Interface 0)" suffix, because the two entries look almost the same.
4. Set the target driver to **WinUSB**, then click **Replace Driver**. Device Manager now lists it as "JTAG Debugger".
5. Replug the board.

> **To go back to the Gowin programmer:** in Device Manager, open the interface's properties and choose **Update driver → Browse my computer → Let me pick**. Pick **USB Serial Converter A** for interface 0 or **USB Serial Converter B** for interface 1. Then **replug the board**.

## 4. Check that the board is detected

With the Gowin programmer:
```powershell
& "$env:GOWIN_HOME\Programmer\bin\programmer_cli.exe" -d GW1NSR-4C -r 0
```
Expected: `ID Code is: 0x0100981B`.

If it crashes with `unknown encoding: utf-8:surrogateescape`, run this first. `build.ps1` does it for you.
```powershell
Remove-Item Env:PYTHONIOENCODING -ErrorAction SilentlyContinue
```

With openFPGALoader, the check is `openFPGALoader --detect -b tangnano4k`. Expected: `idcode 0x100981b`, `model GW1NSR-4C`.

## 5. Build and program the test design

Copy the `tn4k_hello/` folder. It contains `top.v`, `top.cst`, `tb.v`, `build.ps1` and `add_fs_header.ps1`.

> Gowin's programmer rejects Apicula's `.fs` as it is, with a bare `Error: Error found!`, because the file has no `//CheckSum` header. `build.ps1` runs `add_fs_header.ps1`, which reads Apicula's checksum from the bitstream footer and writes `top_gowin.fs` with the header added. Gowin's programmer loads that file. openFPGALoader uses `top.fs` directly.

```powershell
cd tn4k_hello
```
Build the design and load it into SRAM. SRAM is cleared at power-off, so this is safe for trying things out:
```powershell
.\build.ps1 -Sram
```
Write it to flash once it works. The design then stays after power-off:
```powershell
.\build.ps1 -Flash
```
Running `.\build.ps1` with no option only builds the bitstream. To program with openFPGALoader instead (needs WinUSB from step 3), add `-Programmer ofl`, for example `.\build.ps1 -Sram -Programmer ofl`.

If PowerShell refuses to run the script, run this first:
```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

Expected results:

| Check | Expected |
|---|---|
| Build | `Built top.fs (1167804 bytes)`, with max frequency around 240–250 MHz (it only needs 27 MHz) |
| SRAM load | Gowin: `Finished.` (user code `0x00003030` = the checksum). openFPGALoader: `Load SRAM: 100.00%` |
| Flash write | openFPGALoader: `CRC check: Success`. With the Gowin programmer (`-r 5`), flash writing hasn't been tested yet. |
| LED (pin 10) | Blinks twice a second (2 Hz) |
| TX (pin 8) | `Hello\r\n` about 3 times a second at 115200 8N1 |

### Manual commands (what `build.ps1` runs)
```powershell
yowasp-yosys -q -p "read_verilog top.v; synth_gowin -top top -json top.json"
yowasp-nextpnr-himbaechel-gowin --json top.json --write pnr.json --device GW1NSR-LV4CQN48PC7/I6 --vopt family=GW1NS-4 --vopt cst=top.cst
gowin_pack -d GW1NS-4 -o top.fs pnr.json
.\add_fs_header.ps1 -In top.fs -Out top_gowin.fs
programmer_cli -d GW1NSR-4C -r 2 --fsFile top_gowin.fs    # 2 = SRAM, 5 = embedded flash
```

### Optional: simulation
This should print `Hello<d><a>Hello<d><a>`:
```powershell
iverilog -o sim tb.v top.v; vvp -n sim
```

## 6. Read the UART output

The board's own serial port (interface 1, COMx) **does not** receive data from pin 8. Use an external 3.3 V USB-UART dongle:
- Connect Tang Nano 4K **pin 8** to **RX** on the dongle.
- Connect **GND** to **GND**.

Open the dongle's COM port at 115200 baud, 8N1, using PuTTY, Tera Term or the Arduino serial monitor. One bit should last 8.68 µs on a scope.

## 7. Change the design

- **LED rate:** in `top.v`, set `HALF = 27_000_000 / (2 × blink_Hz) − 1`. For example, 2 Hz gives `6_749_999` and 1 Hz gives `13_499_999`.
- **Baud rate:** set `INC = baud / 27e6 × 2^32`, truncated to an integer. For 115200 this is `18325193` (18325193.8 before truncation), so INC alone puts the baud rate −0.04 ppm off; the real error is set by the crystal's tolerance. A plain integer divider (234) would be about 0.16% off.
- **Pins:** edit `top.cst`. The pin names are `IO_LOC "<port>" <pin>;`.

After any change, run `.\build.ps1 -Sram` to rebuild and test.

## 8. Troubleshooting

| Symptom | Fix |
|---|---|
| `pip` fails with `WinError 32` | The virtual environment is inside a synced folder. Create it under `%USERPROFILE%\.venvs` as in step 1. |
| Gowin: `Error: Error found!` on SRAM Program | You loaded a `.fs` without the `//CheckSum` header. Use `top_gowin.fs`, which `build.ps1` makes. |
| Gowin: `Cable failed to open via the channel` | The FTDI channels are stuck "opened", often after driver changes. **Unplug and replug.** Check that both interfaces are USB Serial Converter A/B. |
| Gowin: crash with `unknown encoding: utf-8:surrogateescape` | Clear `PYTHONIOENCODING` (step 4). |
| openFPGALoader prints nothing and exits | `C:\oss-cad-suite\lib` is missing from PATH. |
| openFPGALoader: `usb_open() failed` | Interface 0 is on the FTDI driver. Use the Gowin programmer, or redo step 3. |
| openFPGALoader: `ftdi_usb_reset failed` | Seen on a board whose debugger reports serial `FACTORYAIOT_PRO`. Use the Gowin programmer. |
| Board not found at all | Use a data cable, try another USB port, check that Device Manager lists the board. |
| Wrong idcode or model | The board is not a Tang Nano 4K (it may be a 1K, 9K or 20K, which need a different `-b`). |
| LED doesn't change after a build | Check `.\build.ps1` reported no errors, then run `-Sram` again. |
| Flash write fails | Get SRAM loading working first, then try the other programmer. |
| Garbled serial text | Check the baud is 115200, the grounds are connected and the dongle is 3.3 V. |

## 9. Cortex-M3 blink (`m3_blink/`)

The GW1NSR-4C contains a **hard Cortex-M3**, built into the silicon. The open-source flow can't build its wrapper, so this part uses **Gowin EDA** for the FPGA side and **GCC** for the firmware.

> **Status (2026-12-03): works on hardware.** One script runs the whole flow (generate IP, build FPGA, build firmware, program), and the LED blinks at 2 Hz. The GUI isn't needed.

### What you design and what Gowin provides
| Part | Who provides it |
|---|---|
| M3 core, AHB bus matrix, APB bridge, flash, SRAM | Gowin_EMPU_M3 IP, generated for you |
| GPIO, UART, timers (ARM CMSDK designs) | Gowin_EMPU_M3 IP: you turn them on in the generator |
| Clock, reset and pin connections | You: `hw/top.v` and `hw/top.cst` |
| Custom peripheral (your own APB slave) | You, on the APB2 extension port (later labs) |
| Memory map | You: linker script `fw/gowin_m3.ld` (FLASH 0x00000000, SRAM 0x20000000) |
| Startup code and vector table | You: `fw/startup.c` |

A blink needs no AHB or APB logic from you.

### Extra tools
- **Gowin EDA** (Education edition) from gowinsemi.com. It includes the IP Core Generator and Gowin Programmer.
- **arm-none-eabi-gcc**: Arm GNU Toolchain from developer.arm.com, or the copy bundled with STM32CubeIDE or STM32Cube.

### Steps
1. **Tell the scripts where your tools are**, if they differ from the defaults:
   - `GOWIN_HOME` defaults to `D:\Gowin\Gowin_V1.9.11.03_Education_x64`.
   - `ARM_GCC_BIN` is the folder that contains `arm-none-eabi-gcc`.
```powershell
$env:GOWIN_HOME = "C:\Gowin\Gowin_V1.9.11.03_Education_x64"
```
```powershell
$env:ARM_GCC_BIN = "C:\path\to\arm-gnu-toolchain\bin"
```
2. **USB driver:** Gowin's programmer needs **FTDI's driver on both interfaces**. In Device Manager they show as **USB Serial Converter A** and **B**. If you used Zadig for openFPGALoader (step 3), switch both back. For each one, choose **Update driver → Browse my computer → Let me pick → USB Serial Converter A or B**, then **replug the board**.
3. **Run everything** from the `m3_blink` folder:
```powershell
.\run.ps1
```
   This runs four steps in order:
   1. `hw\gen_ip.ps1` writes the M3 IP settings. GPIO and UART0 are on and SRAM is 16 KB; the settings are at the top of the script.
   2. `gw_sh hw\build.tcl` synthesizes and places and routes the design, producing `hw\impl\pnr\m3_blink.fs`.
   3. `fw\build.ps1` builds the firmware, producing `blink.bin` (about 256 bytes).
   4. `programmer_cli -r 30` writes both files to flash and verifies them. It takes about 20 seconds.
4. After changing only the firmware:
```powershell
.\run.ps1 -Step fw
```
   This skips the 1–2 minute FPGA build.

GUI alternative: in Gowin Programmer, choose **MCU Mode → Firmware Erase, Program**, then select the `.fs` and `blink.bin`.

### Pitfalls found while setting this up
| Symptom | Fix |
|---|---|
| `can't find device: GW1NSR-LV4CQN48PC7/I6` | The Education edition only has **`GW1NSR-LV4CQN48PC6/I5`**. It's the same chip, and the bitstream works on the board. |
| `Bank 3 vccio(1.8) is locked` | Pin 15 (button) is in a **1.8 V** bank, so use `IO_TYPE=LVCMOS18`. |
| `location is a dedicated pin (DONE)` | Pin 9 is DONE. Use another pin for UART RX. |
| `programmer_cli` crashes with `unknown encoding: utf-8:surrogateescape` | Clear `PYTHONIOENCODING`. `run.ps1` does this for you. |
| `Cable failed to open via the channel` | The FTDI channels are stuck in an "opened" state, typically after driver changes. **Unplug and replug the board.** Also check that both interfaces are on FTDI's driver. |
| Zadig changed the wrong interface | Zadig lists Interface 0 and 1 with similar names. Check the "(Interface N)" suffix before replacing. |

### Expected result
| Check | Expected |
|---|---|
| LED (pin 10) | Blinks at 2 Hz, driven by GPIO0 bit 0 |
| UART0 TX (pin 8) | `Hello from M3` once per blink, 115200 8N1, read with an external dongle |

### Confirmed values
| Item | Value | Confirmed by |
|---|---|---|
| GPIO0 base | `0x40010000` | LED blinks on hardware |
| Flash / SRAM | 32 KB at `0x00000000` / 16 KB at `0x20000000` | Firmware runs |
| HCLK | 27 MHz (crystal, no PLL), `SYSTEM_CORE_CLOCK = 27000000` | 2 Hz blink rate matches |
| EMPU port names | `sys_clk`, `reset_n`, `gpioin`/`gpioout`/`gpioouten`, `uart0_txd`/`uart0_rxd` | Gowin's `gowin_empu_top.v` template |
| UART0 base | `0x40004000` | **Not yet checked** (needs an external dongle) |

### Lab tie-in
UART0's divider is a whole number: 27e6 / 115200 = 234, which makes the baud rate **+0.16%** off. The FPGA design's NCO is only **−0.04 ppm** off from its INC value, so the crystal's tolerance dominates. Measuring both bit times on a scope shows the difference.

## 10. I2C timing tester with a golden ADS1115 (`i2c_tester/`)

The FPGA acts as a **tester**. It runs an I2C transaction whose timing is set by registers (`t_low`, `t_high`, `t_su`, `t_smp`, `t_buf`) and checks the chip's answer. Sweeping one register measures one timing parameter of the chip. A **golden ADS1115 model** with adjustable timing (`tvd`, `tsu_min`) lives in the same FPGA, so the tester can be proven correct before a real chip is connected.

Simulate:
```powershell
.\build.ps1 -Sim
```
Build and load into SRAM:
```powershell
.\build.ps1 -Sram
```
Run both from the `i2c_tester` folder.

| Check | Expected |
|---|---|
| Simulation | `Result: 0 unexpected result(s)`. The tVD sweep recovers 0/10/20/40/80 cycles after a fixed 5-cycle calibration offset, and the setup sweep recovers `tsu_min` exactly. |
| LED | Slow blink (~1.2 s period) means the on-chip sweep is sane. Fast blink means something is wrong. |
| UART, pin 8 (dongle) | One shmoo row per model delay: `tvd=08 .............######…`. The pass edge moves right with tvd. |

Lab points:
- **Self-calibration:** with the model's tvd at 0, the first passing sample point (5 cycles) is the tester's own latency. Subtract it from every measurement.
- **Resolution:** one step is 37 ns at 27 MHz. That's fine for tVD (spec ~900 ns) but coarse for setup (spec ~100 ns). For finer steps, run the tester from a PLL clock.
- **Real chip:** open-drain pins in a 3.3 V bank, external pull-ups, and a scope check of the rise time first. See `i2c_tester/README.md`.

## 11. HW/SW co-design of a tester (`components/`)

A tester is built from **five parts that are designed together**. The register map is the contract between the hardware half and the software half:

```
datasheet limit (ns) ─► C test firmware ─► C driver ─► register map ─► APB wrapper ─► tester core ─► pins ─► chip
                         (sweep, stats)    (ns→cycles)   (*_regs.h)     (generated)    (cycle-exact)
                                                                                         └─► golden model (lab)
```

The draft components are in `components/`. Each folder has a README (purpose, tunable parameters, register map, test recipes, C API) and a `*_regs.h`. Read `components/README.md` first: it has the slot map, the common register layout, and the pin budget.

### 11.1 Split the work: what goes in hardware, what goes in C

| Put it in **hardware** (FPGA) when… | Put it in **C** (Cortex-M3) when… |
|---|---|
| It must happen on an exact clock cycle: edges, sample points, delays | It happens once per transfer or per run: sequencing, sweeps |
| It runs at bit rate: shifting, per-bit compare, error counting | It needs maths: ns→cycles, ppm, mean and jitter, pass windows |
| It must not miss a one-cycle event: sticky flags, counters | It's a decision or a report: PASS/FAIL tables, UART printout |

Rule of thumb: **hardware makes and measures timing; C chooses the timing and judges the result.** Every timing number the C code might want to change becomes a register (in cycles), never a Verilog constant.

### 11.2 The co-design loop (one component)

| Step | Artefact | Check before moving on |
|---|---|---|
| 1. Requirement | One line per timing parameter, in ns, from the datasheet | Each parameter names a sweep direction and a pass criterion |
| 2. Register map | README table in `components/NN_*/` | Common layout: ID 0x00, CTRL 0x04, STATUS 0x08, VERSION 0x38, CLK_HZ 0x3C. One knob per register. Safe reset values. |
| 3. C header | `*_regs.h` | It compiles, and the `_Static_assert` offsets pass (command below) |
| 4. Core + golden model RTL | `rtl/*.v`, `sim/tb.v` | Simulation sweeps recover the model's known timing (self-calibration) |
| 5. APB wrapper | `rtl/*_apb.v` | APB testbench: write/read every register, W1C, GO self-clears |
| 6. Integration | `gen_ip.ps1` features, `top.v` slot wiring, `.cst` pins | `run.ps1 -Step hw` builds. The pins are in the 3.3 V bank. |
| 7. Driver + test firmware | `fw/*.c` | First action: read the ID. Then a loopback or model test must PASS. |
| 8. Hardware run | `run.ps1`, then UART0 log | Results match the step 4 simulation, then a real chip |

Compile-check every header (from `components/`, after section 9's GCC is on PATH):
```powershell
foreach ($h in Get-ChildItem -Recurse -Filter *_regs.h) { arm-none-eabi-gcc -mcpu=cortex-m3 -mthumb -std=c11 -Wall -fsyntax-only -I include -x c $h.FullName; if ($?) { "OK  $($h.Name)" } }
```

Enable APB2 slots in `m3_blink/hw/gen_ip.ps1` (one `GOWIN_APB2_Mn_SUPPORT` per slot used):
```powershell
$features = @('GOWIN_GPIO_SUPPORT','GOWIN_UART0_SUPPORT','GOWIN_APB2_SUPPORT','GOWIN_APB2_M1_SUPPORT','GOWIN_APB2_M4_SUPPORT')
```

### 11.3 Build order for the bootcamp

1. **`01_sys` first** (stage S3). It proves the bus: the slot base, read/write, byte lanes, the reset polarity and the interrupt path. It has no timing logic, so a failure can only be the bus.
2. **`02_clkgen` + `06_tcap`**: something to make clocks wrong on purpose, and something to measure them. Each checks the other (M1 in `06_tcap`).
3. **A protocol tester**: `03_uart_tester` (two clocks), then `04_i2c_tester` (ADS1115) and `05_spi_tester` (offset).

### 11.4 Prompt template for Claude

```text
Component: components/04_i2c_tester (read its README.md and i2ct_regs.h first).
Goal: <one timing parameter to test, e.g. "measure ADS1115 tVD;DAT in fast mode">.
Hardware: write rtl/i2ct_apb.v that wraps rtl/i2c_tester.v exactly as the register map says
  (writes only on psel&penable&pwrite, W1C on STATUS[1], GO self-clears, reset values from the table).
  Testbench sim/tb_apb.v with APB write/read tasks; check every register's reset value.
Software: write fw/i2ct.c with i2ct_init() (ID check), i2ct_set_timing_ns() (ns->cycles via CLK_HZ),
  and a sweep that prints one '.'/'#' row per setting over UART0.
Do not change the register map. If you think it must change, stop and say why.
```

### 11.5 Review checklist (participants check what Claude generated)

- [ ] The register offsets in the RTL `case` and in `*_regs.h` match the README table (the `_Static_assert`s catch the C side).
- [ ] No timing constant in the RTL that is a register in the README.
- [ ] Every C timing value is in ns and converted with `CLK_HZ`. No hard-coded 27 MHz.
- [ ] The driver checks the ID before anything else, and every wait loop has a timeout.
- [ ] A golden-model or loopback test runs before any real-chip test.
- [ ] Injected faults are caught: `03_uart_tester` U2, or model knobs set out of spec. This **tests the tester**.

### 11.6 Debug ladder (stop at the first step that fails)

| Symptom | Likely cause | Check |
|---|---|---|
| ID reads 0 or bus fault | Wrong slot or base, slot not enabled in `gen_ip.ps1`, `psel` not wired | `01_sys` T1 (scan slots 1–12) |
| ID OK, SCRATCH wrong after reset | `master_prst` polarity | `01_sys` T2 |
| DONE never sets | GO not self-clearing, the core clock isn't running, or BUSY stuck | Simulation with the same register writes. Read STATUS. |
| Loopback fails at 0 ppm | Checker or pattern bug | Injection test (U2) |
| Real chip fails everywhere | Pins, pull-ups, voltage bank, address | Scope, `06_tcap` on SCL/SDA, TARGET address |

## 12. Build your own MCU from components (`tools/socgen.py`)

Components in `components/` are **generic**: each one can appear several times, and the generator decides its APB2 slot, address, pins and IRQ bit. You describe the MCU you want in a small manifest, and socgen produces the hardware, address map, BSP and firmware.

**1. Write a manifest** (`socs/my_mcu.toml`). Examples: `socs/uart3.toml` (3 UARTs) and `socs/i2c2_uart.toml` (2 I2C testers + UART).
```toml
[soc]
name = "my_mcu"
[console]                     # hard UART0 (115200 8N1) on a 3.3 V pin
tx = 44
[[periph]]
type = "uart"                 # folder components/*/component.toml with type = "uart"
name = "uart_a"
pins = { tx = 39, rx = 40 }   # leave out a pin = internal use only
[[periph]]
type = "i2ct"
name = "i2c_a"
pins = { scl = 42, sda = 43 }
params = { MODEL = 1 }        # keep the golden ADS1115 model (needed by the self-test)
```

**2. Check it.** Run from `soc-bootcamp\`. This prints the slot/address/pin table and the LUT/FF estimate, or a list of errors:
```powershell
python tools\socgen.py socs\my_mcu.toml --check
```

**3. Generate.** This writes `soc_builds\my_mcu\`: `hw\` (top, cst, sdc, tcl, IP features), `fw\bsp\` (`soc.h`, `soc.c`, drivers) and `fw\main.c`:
```powershell
python tools\socgen.py socs\my_mcu.toml
```

**4. Build and program.** This regenerates the EMPU IP with the right APB2 slots, runs gw_sh, builds the firmware and flashes both:
```powershell
.\soc_builds\my_mcu\run.ps1
```
Add `-NoProgram` to build only, or `-Step fw` after changing only C code.

**5. Read the result.** The LED **blinks slowly (1 Hz)** when every peripheral answered with the right ID and slot and passed its self-test. It **blinks fast (5 Hz)** when something failed. A dongle on the console pin shows the table:
```
SoC my_mcu: slot base     ID       INFO     self-test
  s1  40002400 53595330 01000001 PASS sys
  s2  40002500 55415254 01000002 PASS uart_a
```

**Using the peripherals in your code.** `soc.h` gives one pointer per instance, so `uartx_putc(UART_A, 'x')`, `i2ct_read_reg(I2C_A, 0x48, 1, 0x8583, &v)`, and the arrays `soc_uart[]` / `soc_i2ct[]` work for loops over all instances. Interrupts from any slot arrive on USER_INT0 (IRQn 1); read `SYS->IRQ_PENDING` to find the slot.

**Limits to plan around** (details: `components/GENERIC_SOC.md`):
- Only 8 free 3.3 V pins (10, 39–44, 46), so pins usually run out before logic does.
- At most 11 user peripherals (12 APB2 slots; slot 1 is `sys`).
- About 75 % logic packing with 2 I2C testers + 1 UART. `MODEL = 0` saves about 290 LUTs per I2C tester.
- 27 MHz is met with margin (Fmax 40 MHz). A faster PLL clock needs the I2C tester pipelined.
- 10 block RAMs: the M3 SRAM uses `sram_kb/2`, each vector engine 2. socgen refuses a manifest that needs more.

**Adding a new component type**: create a folder with RTL that has the standard APB slave ports, `INST`/`SLOT`/`CLK_HZ` parameters and an `irq`; a `*_regs.h` without addresses; a driver that takes the instance pointer; a no-wiring self-test; and a `component.toml`. The rules are in `components/README.md`. Simulate it in `components/sim/tb_apb.v` first.

## 13. Vector engine: serial buses as bit patterns (`components/07_pattern/`)

Any serial bus is a sequence of pin states. The vector engine plays one **step** at a time on up to 4 open-drain channels, records the pins at the end of every step, and compares them with the expected value. The step rate is an NCO register, so **one step can be one sampling point inside a bit** (for example 16 per I2C bit). The protocol lives in Python and C, not in RTL, so a new or deliberately broken bus needs no new hardware.

| Code (2 bits/channel/step) | Drive | Compare |
|---|---|---|
| 0 `D0` | pull low | no |
| 1 `D1` | release (pull-up high) | no |
| 2 `E0` | release | expect 0 |
| 3 `E1` | release | expect 1 |

**1. Make vectors.** For I2C, ch0 = SCL and ch1 = SDA. Master bits drive SDA, and slave bits are checked at one chosen phase:
```powershell
python tools\i2c_vectors.py --phases 16 --sample 7 --c i2c_vec.h
```
`--hex` writes a `$readmemh`-style file for simulation instead. One ADS1115 register read takes 200 steps at 4 phases/bit, or 800 at 16 (the memory holds 1024).

**2. Simulate first.** This needs `iverilog` and `vvp` (OSS CAD Suite) on PATH:
```powershell
powershell -File components\sim\run_pattern.ps1
```
Expected: A loopback, 1 fail at step 2. B I2C read 0x8583, PASS. C corrupted expectation, caught at step 125. D tVD sweep, where the first passing phase moves later as the model's tVD grows (0, 2, 5, 7, never). Result: 0 errors.

**3. Build a SoC with it.** `socs/pattern_i2c.toml` has the vector engine on pins 41/42 next to an I2C tester and a UART, with 10 of 10 BSRAM. A second engine needs `sram_kb = 8` (see `socs/fail/bsram_overflow.toml`).

**4. Firmware.** Use `pat_set_rate(PAT, steps_per_s)`, `pat_load(PAT, 0, i2c_vec, n)` and `pat_run(PAT, 0, n, timeout)`, which returns `T_OK` or `T_FAIL`. Then read `FAIL_COUNT`, `FIRST_FAIL` and `FAIL_CH`, and get the recorded waveform with `pat_capture()`. `pat_selftest()` uses LOOP mode, so no wiring is needed.

**Test the tester.** Before trusting a PASS on a real chip, run at least one vector that *must* fail: a flipped expected bit, a missing ACK, a glitch on SCL, or a missing STOP. Predict the failing step first. Then check that `FIRST_FAIL` matches.

**Limits.** Open-drain only, so push-pull buses work only at low rates. The engine samples once per step, at the end, so it misses edges between steps; use more phases or a capture timer for those. The resolution is one phase, so for cycle-level tVD use `04_i2c_tester` `T_SMP`.

## Notes for instructors

- Doing steps 1–2 before the session saves a lot of time, because of the 580 MB download. You can prepare one `C:\oss-cad-suite` folder and copy it to each PC.
- With the default Gowin programmer, no driver changes are needed. Zadig (step 3) is only for PCs that use openFPGALoader, and it needs admin rights.
- The Cortex-M3 hard core is not supported by the open flow. The M3 labs (section 9) use Gowin's tools, which need the **FTDI driver**. openFPGALoader needs **WinUSB**. Choose one programmer per PC to avoid switching drivers back and forth. Gowin's `programmer_cli` can also load plain FPGA designs: use operation 2 for SRAM or 5 for flash, with `--fsFile`. That means FTDI drivers everywhere and no Zadig is a workable choice for the whole bootcamp.
- After any driver change, have participants **replug the board** before programming.
- Installing Gowin EDA and an ARM GCC toolchain ahead of time also saves session time.

### Preparing training materials with ChatGPT and Claude

The work is split between two AIs. **Claude Code** owns the engineering workflow: SoC requirements → architecture and register map → Verilog → simulation → C driver → firmware → flash → test on the board with evidence. Its outputs are this guide, the generic customizable components in `components/`, code templates and working examples (`socs/`, `tn4k_hello/`, `m3_blink/`, `i2c_tester/`). **ChatGPT** reviews, proposes and improves the training materials: the site pages (`index.qmd`, `content/*.qmd`), the PBL method, schedule, rubric, worksheets, quizzes and instructor notes. ChatGPT cannot read this repo, so Claude Code checks every draft against the repo before it goes on the site.

- **Boundaries.** ChatGPT does not change RTL, drivers, firmware, register maps or this guide, and does not invent technical facts. When a page needs an example, command or measurement that does not exist yet, ChatGPT writes it as a request to Claude, which becomes an engineering task. When Claude confirms something new on the board, it updates the shared facts so the pages can follow. The owner passes files between them and makes the course decisions.
- **Coordination file.** A shared file at the project root (outside this repo) holds the roles, the task board, the shared facts (verified vs. not yet verified on the board), open questions and an append-only log. Both AIs read it first. ChatGPT ends each answer with a handoff block that the owner appends to it.
- **Files.** A revised existing page comes back as the whole file under its own name, with a summary of the changes. New pages: each stage gets `content/<sx>_theory.qmd`, `<sx>_worksheet.qmd`, `<sx>_quiz.qmd` and `<sx>_instructor.qmd`, using the same YAML header as the stage pages. Quiz answers go only in the instructor file.
- **Unknown facts.** A draft must not invent pins, addresses, timings or results. Anything not in the attached files is marked `[ต้องตรวจ: ...]` ("needs checking") and resolved before merging.

**Review checklist (Claude, before merging a draft)**
1. Every number, pin, address, file and register name matches the repo.
2. Anything not yet confirmed on the board is still described as unconfirmed.
3. The worksheet covers every checkpoint of its stage page, and each piece of evidence it asks for can be produced with the team kit.
4. Each quiz question has exactly one correct answer, and the key explains why.
5. The site renders with no broken links. Inside Dropbox, render a copy outside it (Quarto fails with os error 32 there).
6. Every `[ต้องตรวจ]` is answered or moved to the open questions.
