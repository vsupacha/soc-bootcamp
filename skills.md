---
name: tang-nano-4k-open-flow
description: Set up the open-source FPGA flow (Yosys, nextpnr-himbaechel, Apicula, programmed with Gowin programmer_cli or openFPGALoader) on Windows for the Sipeed Tang Nano 4K, then build, program and check the blink + UART "Hello" test design. Also covers the Cortex-M3 blink (m3_blink), built with Gowin EDA and arm-none-eabi-gcc, the I2C timing tester with a golden ADS1115 model (i2c_tester), the HW/SW co-design workflow for tester peripherals on APB2 (components/: register map, RTL, C driver, test firmware), building a custom MCU from generic components with tools/socgen.py (manifest -> HW, address map, BSP, firmware), and the vector engine (components/07_pattern: serial-bus stimulus/record/compare from bit patterns, tools/i2c_vectors.py). It is the working guide for the 5-stage AI-assisted SoC Bootcamp (P01 logic blink through P05 vector engine), including the rules for the AI assistant in every stage, how participants structure prompts (section 14: six-part structure, prompt types, stage prompts), the review process for course materials. It also covers the second track on the Tang Nano 20K (section 15): a PicoRV32 RISC-V SoC built with Gowin EDA and riscv-none-elf-gcc, with HW/SW co-design of its fundamental components (UART, timer, interrupt controller). Use when a bootcamp participant is setting up a PC or has trouble detecting or programming the board.
---

# Tang Nano 4K: open-source FPGA flow setup (Windows)

This guide sets up a Windows PC for the SoC Bootcamp. By the end you will have built a design, loaded it onto the Tang Nano 4K and seen its LED blink. Everything was checked on real hardware on 2026-12-03, and the whole learner path (P01–P05, board only) was run again on a fresh PC on 2026-12-05.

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

Each stage ends when the team has **evidence**, not when the AI assistant says it is done.

| Stage | Confirm | Evidence | Sections | Worksheet (Thai prompts) |
|---|---|---|---|---|
| P01 dev tools | HW flow, SW tools, tester (USB-UART, scope) | `p01_blink` simulation; logic blink 2 Hz, then 3 Hz from SRAM; divider vs NCO ppm table | 1–8 | `content/p01_worksheet.qmd` |
| P02 basic SoC | core / bus / memory / GPIO | M3 blink from C; memory map from `blink.map` | 9 | `content/p02_worksheet.qmd` |
| P03 customized SoC | core + own UART on APB2 | APB testbench; slow blink (`socs/hello_uart.toml` self-test), "hello, world" from `UART_A` | 11, 12 | `content/p03_worksheet.qmd` |
| P04 tunable peripherals | timing values are registers | UART RX ppm × sample-phase shmoo in simulation (section 11.7); board shmoo and I2C `MODEL_TVD` × `T_SMP` later | 10, 11 | `content/p04_worksheet.qmd` |
| P05 full custom chip | SoC built for the test, vector engine | UART vector engine A–D in simulation, BSRAM budget with `--check` (`socs/pattern_uart.toml`) | 12, 13 | `content/p05_worksheet.qmd` |

This table is the Tang Nano 4K track. The Tang Nano 20K track (PicoRV32 RISC-V SoC: LED walk, SoC, UART, timer, interrupt controller) is in section 15.

The in-class P01–P05 worksheets focus on UART. Use the Thai worksheets as the learner prompt source. The I2C examples are optional technical references. Section 14.4 gives English prompts.

### Rules for the AI assistant in every stage

These rules apply whatever the prompt says, so a short or weak prompt still behaves safely. Teams write the goal and the spec; this guide supplies the rest. How to write prompts: section 14.

1. **Read first.** Read the skills.md sections and repo files the prompt names, plus the README of any component you touch. Say which ones you read.
2. **Stop and ask the team before** you:
   - program the board, SRAM or flash (the team approves; in a class, flash only when the instructor allows it);
   - run socgen *without* `--check` on a manifest whose `soc_builds\<name>\` already exists (it overwrites `fw\main.c`);
   - change a register map (`*_regs.h`, the README table) or a `component.toml`;
   - delete files, install software, change drivers, or change PATH or environment variables permanently.
3. **Reuse before writing.** Use the existing RTL, drivers and scripts in the repo. If you write new code, say so, explain why, and simulate it before anything goes to the board.
   - Run simulations in a folder under `%TEMP%` (for example `%TEMP%\p01_sim`), never inside `content\` or another repo folder: `.vvp` and `.vcd` files must not end up in the repo or on the site.
   - When an exercise changes a tracked file only to try something (a blink rate, a delay), work on a copy in `%TEMP%`, or `git restore` the file afterwards and say so.
4. **Debug one step at a time** (section 11.6): one hypothesis, one change, rerun, report.
5. **Report with evidence.** End every answer with this table:

   | Step | Command | Actual output (quoted) | Result | Still needed from the team |
   |---|---|---|---|---|

   - Result is PASS, FAIL or NOT RUN. Never write PASS for something you did not run.
   - What happens on the board (LED, scope, terminal, PicoScope) is the team's observation. Mark it *needs team check*.
6. **Fix the guide, don't hide it.** If this guide is wrong or unclear, say so and propose an edit to `skills.md` (loop step 5). Don't work around it silently.
7. **Answer in the team's language** (Thai or English). Keep commands, file names and register names exactly as they are in the repo.

---

## 1. Install the Python toolchain

You need Python 3.11 or later (`tools\socgen.py` uses `tomllib`). Get it from python.org and tick "Add to PATH" in the installer. Check with `python -c "import tomllib; print('tomllib OK')"`.

> ⚠️ Create the virtual environment **outside** Dropbox, OneDrive and Google Drive. Cloud-sync clients lock files while `pip` is writing them, and the install fails with `WinError 32 ... being used by another process`. Your project files can stay in a synced folder.

In PowerShell, create the virtual environment:
```powershell
python -m venv $env:USERPROFILE\.venvs\fpga
```
Then install the tools into it:
```powershell
& $env:USERPROFILE\.venvs\fpga\Scripts\python.exe -m pip install yowasp-yosys yowasp-nextpnr-himbaechel-gowin apycula
```

These are WebAssembly builds, so there is no compiler to install. yowasp prints "Preparing to run yowasp-…" on stderr; Windows PowerShell shows it in red as `NativeCommandError`. That is normal: judge the build by the `Built top.fs` line, not by the colour.

Note: the nextpnr package is `yowasp-nextpnr-himbaechel-gowin`. A package named `yowasp-nextpnr-himbaechel` does not exist.

## 2. Install a programmer

**Default: Gowin Programmer.** It comes with Gowin EDA (Education edition) from gowinsemi.com, and the M3 labs need Gowin EDA anyway. It works with the board's **standard FTDI driver**, so there is no Zadig step. `build.ps1` and the `run.ps1` scripts use `programmer_cli.exe` and `gw_sh.exe` from it, and fall back to `D:\Gowin\Gowin_V1.9.11.03_Education_x64` when `GOWIN_HOME` is not set. Set `GOWIN_HOME` once, for your user (ask before doing this for a team):
```powershell
[Environment]::SetEnvironmentVariable('GOWIN_HOME', 'C:\Gowin\Gowin_V1.9.11.03_Education_x64', 'User')
```
Then **close and reopen PowerShell and your local AI assistant**: windows that were already open don't see the new value. If Gowin is still not found, `run.ps1` stops with `Gowin not found at '…'. Set GOWIN_HOME (then reopen PowerShell and your local AI assistant) or pass -GowinHome.`

**OSS CAD Suite (needed for the bootcamp's simulations).** It provides `iverilog`, `vvp` and GTKWave, which P01, P03, P04 and P05 use, and openFPGALoader as an optional second programmer.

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

For simulation, put the same two folders on PATH in each new PowerShell window (or add them to the user PATH, with approval), then check `iverilog -V` (prints `Icarus Verilog version …`) and `(Get-Command gtkwave).Source` (`gtkwave --version` prints nothing useful on Windows).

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
| Build | `Built top.fs (1167804 bytes)` and `top.fs -> top_gowin.fs (checksum 0x3030)`. nextpnr runs with `-q`, so Fmax is not printed (it is about 240–250 MHz; the design only needs 27 MHz). |
| SRAM load | Gowin: `Finished.` (user code `0x00003030` = the checksum). openFPGALoader: `Load SRAM: 100.00%` |
| Flash write | openFPGALoader: `CRC check: Success`. With the Gowin programmer (`-r 5`), flash writing hasn't been tested yet, so the bootcamp worksheets use SRAM for P01. |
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

### Simulation
The P01 worksheet starts with a small LED counter, `content/examples/p01_blink.v` and `p01_blink_tb.v`. Run it on a copy in `%TEMP%` (from `soc-bootcamp\`, with OSS CAD Suite on PATH):
```powershell
$sim = Join-Path $env:TEMP 'p01_sim'; New-Item -ItemType Directory -Force $sim | Out-Null
Copy-Item content\examples\p01_blink.v, content\examples\p01_blink_tb.v $sim; Set-Location $sim
iverilog -g2012 -s p01_blink_tb -o p01_blink.vvp p01_blink.v p01_blink_tb.v; vvp p01_blink.vvp
```
Expected: `PASS: LED toggles every 4 clock cycles`, and `p01_blink.vcd` for GTKWave. To prove the checker works, change only the DUT instance `.HALF_CYCLES(HALF_CYCLES)` to `.HALF_CYCLES(5)` in the copy (not the `localparam`, which would change the checker too). Expected: `Cycle 4: expected LED=1, got 0`.

The full `tn4k_hello` testbench prints `Hello<d><a>Hello<d><a>`. Keep its output out of the repo too:
```powershell
iverilog -o $env:TEMP\tn4k_sim tn4k_hello\tb.v tn4k_hello\top.v; vvp -n $env:TEMP\tn4k_sim
```

### Look inside a bitstream (optional)
Apicula can turn a bitstream back into a Verilog netlist. It is a quick way to see what the FPGA actually received, for example to compare cell counts with the Yosys report:
```powershell
& $env:USERPROFILE\.venvs\fpga\Scripts\gowin_unpack.exe -d GW1NS-4 -o $env:TEMP\unpack.v tn4k_hello\top.fs
```
For `tn4k_hello` (about 1 s): 44 `LUT4`, 108 `ALU`, 252 flip-flops (`DFFE`/`DFFSE`/`DFFRE`) and 2 `OBUF` for the LED and TX pins.

## 6. Read the UART output

The board's own serial port (interface 1, COMx) **does not** receive data from pin 8. Use an external 3.3 V USB-UART dongle:
- Connect Tang Nano 4K **pin 8** to **RX** on the dongle.
- Connect **GND** to **GND**.

Open the dongle's COM port at 115200 baud, 8N1, using PuTTY, Tera Term or the Arduino serial monitor. One bit should last 8.68 µs on a scope.

## 7. Change the design

- **LED rate:** in `top.v`, set `HALF = 27_000_000 / (2 × blink_Hz) − 1`. For example, 2 Hz gives `6_749_999` (written `23'd6_750_000 - 1`) and 3 Hz gives `4_499_999` (`23'd4_500_000 - 1`, checksum `0x6CB8`, checked on the board 2026-12-05).
  `HALF` and `bcnt` are **23 bits** (largest value 8,388,607), so the slowest rate without changes is about 1.61 Hz. A larger value is truncated silently and the LED blinks at the wrong rate: 1 Hz (`13_499_999`) needs both `HALF` and `bcnt` widened to at least 24 bits (`[23:0]`, `24'd13_500_000 - 1`).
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

The GW1NSR-4C contains a **hard Cortex-M3**, built into the silicon. There are two ways to build the FPGA side; the firmware is the same C code, built with **GCC**, either way.

| | **Gowin EDA flow (default)** | **Open flow (experimental alternative)** |
|---|---|---|
| Use it when | You have Gowin EDA, or you will do P03–P05 (socgen) | You prefer not to install or use the Gowin IDE for the build |
| Script | `m3_blink\run.ps1` | `m3_blink\build_open.ps1` |
| How the M3 is wired | Gowin's EMPU IP (`gen_ip.ps1`; its Verilog is encrypted) | `hw\top_open.v` wires the `EMCU` primitive, flash and SRAM itself |
| Build tools | `gw_sh` (Gowin EDA), 1–2 min | section 1 venv (yosys, nextpnr-himbaechel, Apicula), about 10 s |
| Programming | Gowin `programmer_cli -r 30` (FTDI driver) | the same, or openFPGALoader with WinUSB |
| Covers | P02 `m3_blink`, P03–P05 socgen SoCs | P02 `m3_blink` only |

The steps below are the Gowin EDA flow. The open flow is described after them, with its concerns.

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
   - `GOWIN_HOME`: set it once for your user, as in section 2, then reopen PowerShell and your local AI assistant. Without it the scripts try `D:\Gowin\Gowin_V1.9.11.03_Education_x64` and stop with a "Gowin not found" message.
   - `ARM_GCC_BIN` is the folder that contains `arm-none-eabi-gcc`. The default is the STM32Cube bundle `%LOCALAPPDATA%\stm32cube\bundles\gnu-tools-for-stm32\14.3.1+st.2\bin`.
```powershell
$env:ARM_GCC_BIN = "C:\path\to\arm-gnu-toolchain\bin"
```
2. **USB driver:** Gowin's programmer needs **FTDI's driver on both interfaces**. In Device Manager they show as **USB Serial Converter A** and **B**. If you used Zadig for openFPGALoader (step 3), switch both back. For each one, choose **Update driver → Browse my computer → Let me pick → USB Serial Converter A or B**, then **replug the board**.
3. **Build first, program later.** From the `m3_blink` folder, build without touching the board:
```powershell
.\run.ps1 -NoProgram
```
   Expected: `Bitstream: …\m3_blink.fs (1773017 bytes)` and `Built blink.bin (256 bytes)`. When the team approves writing flash, run everything:
```powershell
.\run.ps1
```
   This runs four steps in order:
   1. `hw\gen_ip.ps1` writes the M3 IP settings. GPIO and UART0 are on and SRAM is 16 KB; the settings are at the top of the script.
   2. `gw_sh hw\build.tcl` synthesizes and places and routes the design, producing `hw\impl\pnr\m3_blink.fs`.
   3. `fw\build.ps1` builds the firmware, producing `blink.bin` (about 256 bytes).
   4. `programmer_cli -r 30` writes both files to flash and verifies them. It takes about 20 seconds.
4. After changing only the firmware, `.\run.ps1 -Step fw -NoProgram` builds it (no Gowin needed) and `.\run.ps1 -Step fw` builds and programs it with the existing bitstream. This skips the 1–2 minute FPGA build. If the change was only an exercise (P02.5: `delay_ms(250)` → `500`), `git restore m3_blink/fw/main.c` afterwards.
5. Read `fw\blink.map` for the memory map. Baseline with Arm GCC 14.3.1: `.text 0x100` at `0x00000000` (it contains `.isr_vector`, 0x40 bytes), `.data 0x0`, `.bss 0x4` at `0x20000000`, `_estack = 0x20004000`.

GUI alternative: in Gowin Programmer, choose **MCU Mode → Firmware Erase, Program**, then select the `.fs` and `blink.bin`.

### Alternative: open-source flow (experimental, without the Gowin IDE)

If you prefer not to use the Gowin IDE, the section 1 toolchain can also build the M3 design. Gowin's EMPU IP is encrypted, so yosys can't read it; instead `hw\top_open.v` instantiates the hard core (`EMCU` primitive) and wires the 32 KB code flash (`FLASH256K` through a small AHB client) and 16 KB SRAM (8 block RAMs). Pins, memory map and firmware are the same as the Gowin flow. The flash client and SRAM wiring are adapted from Apicula's `examples/emcu-with-apb-blinky.v` (MIT, https://github.com/YosysHQ/apicula).

From the `m3_blink` folder:
```powershell
.\build_open.ps1             # build only: FPGA (hw\top_open.v) + firmware
.\build_open.ps1 -Program    # then write flash with programmer_cli -r 30 (FTDI driver)
```
What it runs, in `hw\impl\open\` (yowasp only sees the current folder, so the script copies `top_open.v` and `top.cst` there):
```powershell
yowasp-yosys -q -l synth.log -p "read_verilog top_open.v; synth_gowin -nolutram -nowidelut -setundef -json synth.json"
yowasp-nextpnr-himbaechel-gowin --json synth.json --write pnr.json --device GW1NSR-LV4CQN48PC7/I6 --vopt family=GW1NS-4 --vopt cst=top.cst --freq 27 -l pnr.log -q
gowin_pack -d GW1NS-4 --mspi_as_gpio -o m3_blink_open.fs pnr.json        # no -c: compression doesn't work with the EMCU
..\..\..\..\tn4k_hello\add_fs_header.ps1 -In m3_blink_open.fs -Out m3_blink_open_gowin.fs
```
then `fw\build.ps1`, and with `-Program`, `programmer_cli -d GW1NSR-4C -r 30 --fsFile m3_blink_open_gowin.fs --mcuFile fw\blink.bin`. With `-Programmer ofl` it uses `openFPGALoader -b tangnano4k -f --mcufw fw\blink.bin m3_blink_open.fs` instead (needs WinUSB on interface 0, section 3).

Expected (checked on the board 2026-12-05, Apicula 0.32 from the section 1 venv):

| Check | Expected |
|---|---|
| Synthesis | `1 EMCU`, `1 FLASH256K`, `8 SDPB` |
| Place and route | `LUT4: 46/4608`, `DFF: 18/3456`, `BSRAM: 8/10`, `EMCU: 1/1` |
| Bitstream | `m3_blink_open.fs -> m3_blink_open_gowin.fs (checksum 0x9810)`, 1,168,219 bytes |
| Firmware | `Built blink.bin (256 bytes)`, byte-identical to the Gowin flow's |
| Flash write | `Verify Success` (twice), `Program and Verify firmware successfully.`; `programmer_cli -r 0` then shows `User Code is: 0x00009810` |
| LED | 2 Hz blink expected; **not yet observed** (see concerns) |

**Concerns (read before choosing this path):**
1. **The M3 running has not been observed yet.** Programming and verify pass and the board reports the new user code, but the LED blink (and UART0 output) were not checked on 2026-12-05. Until someone sees the 2 Hz blink, treat this path as unconfirmed. If the LED stays dark, go back to `run.ps1`.
2. **P02 only.** socgen (P03–P05) still needs Gowin EDA. An open replacement for `Gowin_EMPU_Top` would also need an APB2 slot decoder (the EMCU has one APB port, `PADDR[11:0]` from `0x40002000`, so slot n is `PADDR[11:8] == n+3`) and the user interrupt mapping (`GPINT`), which are inferred from Apicula's example, not measured.
3. **Programming still uses Gowin Programmer** (part of Gowin EDA), unless you use openFPGALoader. That needs Zadig/WinUSB on interface 0, and Gowin's programmer then needs the FTDI driver back (section 3). Pick one programmer per PC.
4. **The memory system is our RTL, not vendor IP.** The flash AHB client is simple (one wait state per word, no bursts). The 16 KB SRAM banking in `top_open.v` is new and has no simulation, because there is no simulation model of the `EMCU`. Fallback: Apicula's 8 KB layout (4 SDPB) with `LENGTH = 8K` for SRAM in `fw\gowin_m3.ld`.
5. **GPIO output-enable polarity is unknown** (the Gowin wrapper is encrypted). `top_open.v` drives the LED from `IOEXPOUTPUTO[0]` and ignores `IOEXPOUTPUTENO`. A real tristate GPIO needs the polarity checked on the board.
6. **Reset differs:** the core's reset inputs are tied as in Apicula's example and the button resets through `GSR`. Reset-button behaviour has not been checked.
7. **Don't upgrade Apicula on its own.** `yowasp-nextpnr-himbaechel-gowin` 0.11.1.0.post826 (latest on PyPI) pins `Apycula==0.32`; installing apycula 0.36 into the same venv fails with `ResolutionImpossible`. 0.32 builds this design, and 0.36 gives a byte-identical bitstream. OSS CAD Suite bundles its own matched set (Apicula 0.37.dev) and also builds it; don't mix the two.
8. **Bitstream details:** `add_fs_header.ps1` is still needed for Gowin's programmer (Apicula writes no `//CheckSum` header); no `-c`; `--mspi_as_gpio` follows Apicula's own Makefile for this board. The open bitstream is smaller (1,167,804 vs 1,773,017 bytes) and has its own user code (`0x9810`), so `-r 0` tells you which flow is in flash.
9. **Timing at higher fill is unknown.** nextpnr's Fmax for this tiny design (about 570–600 MHz) says nothing about socgen-sized designs (60–75 % of the logic).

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
| APB2 base and slot pitch | slot n at `0x40002400 + 0x100*(n-1)` | socgen `hello_uart` in flash: slow blink = SYS (slot 1) and UART_A (slot 2) ID, INFO slot number and self-test all PASS (2026-12-05) |
| `master_prst` polarity | peripherals are out of reset while the M3 runs | same run: SCRATCH writes read back, so the APB peripherals are not held in reset. `SYS->STATUS` bit 5 not read yet (needs the console) |
| Flash programming (`-r 30`) | bitstream + firmware | `run.ps1`: `Verify Success` twice, `Program and Verify firmware successfully.` (2026-12-05) |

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
| 2. Register map | README table in `components/NN_*/` | Common layout: ID 0x00, CTRL 0x04, STATUS 0x08, INFO 0x38, CLK_HZ 0x3C. One knob per register. Safe reset values. |
| 3. C header | `*_regs.h` | It compiles, and the `_Static_assert` offsets pass (command below) |
| 4. Core + golden model RTL | `rtl/*.v`, `sim/tb.v` | Simulation sweeps recover the model's known timing (self-calibration) |
| 5. APB wrapper | `rtl/*_apb.v` | APB testbench (section 11.7): write/read every register, W1C, GO self-clears |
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

1. **`01_sys` first** (stage P03). It proves the bus: the slot base, read/write, byte lanes, the reset polarity and the interrupt path. It has no timing logic, so a failure can only be the bus.
2. **`02_clkgen` + `06_tcap`**: something to make clocks wrong on purpose, and something to measure them. Each checks the other (M1 in `06_tcap`).
3. **A protocol tester**: `03_uart_tester` (two clocks), then `04_i2c_tester` (ADS1115) and `05_spi_tester` (offset).

### 11.4 Prompt template for the AI assistant

Use the six-part structure from section 14. For a component, the spec part is the register map, and the team owns it.

```text
[Context] Read skills.md §11–12, components/README.md, and components/03_uart_tester/README.md and uartx_regs.h.
[Goal] Add a TX byte counter to 03_uart_tester, readable by firmware, that resets on GO.
[Spec] New register (team's row): 0x28 TXCOUNT (first reserved word, 0x28–0x34), RO, reset 0, counts bytes sent since the last GO.
       Everything else in the register map stays the same.
[Steps] 1) Explain where in rtl/ the counter goes and which existing register logic it copies.
        2) Change the RTL and uartx_regs.h, and add uartx_txcount() to the driver.
        3) Extend components/sim/tb_apb.v: reset value, count after 3 bytes, cleared by GO.
           Give the exact iverilog command you used.
        Stop after the simulation. Do not regenerate a SoC or program the board.
[Don't] Don't change any existing offset or bit. If you think you must, stop and say why.
[Evidence] End with the evidence table (skills.md "Rules for the AI assistant").
```

### 11.5 Review checklist for generated changes

- [ ] The register offsets in the RTL `case` and in `*_regs.h` match the README table (the `_Static_assert`s catch the C side).
- [ ] No timing constant in the RTL that is a register in the README.
- [ ] Every C timing value is in ns and converted with `CLK_HZ`. No hard-coded 27 MHz.
- [ ] The driver checks the ID before anything else, and every wait loop has a timeout.
- [ ] A golden-model or loopback test runs before any real-chip test.
- [ ] Injected faults are caught: a deliberately wrong expectation (`tb_pattern.v` case C), a wrong I2C address (`tb_apb.v`: NACK), or model knobs set out of spec. This **tests the tester**. (`03_uart_tester` INJECT / test U2 is planned for `TESTER = 1` and is not in v1.0.)

### 11.6 Debug ladder (stop at the first step that fails)

| Symptom | Likely cause | Check |
|---|---|---|
| ID reads 0 or bus fault | Wrong slot or base, slot not enabled in `gen_ip.ps1`, `psel` not wired | `01_sys` T1 (scan slots 1–12) |
| ID OK, SCRATCH wrong after reset | `master_prst` polarity | `01_sys` T2 |
| DONE never sets | GO not self-clearing, the core clock isn't running, or BUSY stuck | Simulation with the same register writes. Read STATUS. |
| Loopback fails at 0 ppm | Checker or pattern bug | `tb_apb.v` shmoo row at 0 ppm (section 11.7); a wrong-expectation vector (section 13) |
| Real chip fails everywhere | Pins, pull-ups, voltage bank, address | Scope, `06_tcap` on SCL/SDA, TARGET address |

### 11.7 APB testbench and the UART shmoo in simulation

`components/sim/tb_apb.v` checks the APB wrappers of `01_sys`, `03_uart_tester` and `04_i2c_tester` together, and prints the UART RX shmoo. P03.2 and P04 use it. Run from `soc-bootcamp\` with OSS CAD Suite on PATH; the compiled file goes to `%TEMP%`:
```powershell
$sources = @(
    'components/sim/tb_apb.v'
    'components/01_sys/rtl/sys_apb.v'
    'components/03_uart_tester/rtl/uart_apb.v'
    'components/04_i2c_tester/rtl/i2ct_apb.v'
    'i2c_tester/rtl/i2c_tester.v'
    'i2c_tester/rtl/ads1115_model.v'
)
$sim = Join-Path $env:TEMP 'socbc_tb_apb.vvp'
iverilog -g2005 -s tb_apb -o $sim $sources
if ($LASTEXITCODE -ne 0) { throw 'APB compilation failed' }
vvp -n $sim
```
Expected (checked 2026-12-05):
- `ok` lines for every register check, then `UART shmoo: rows = RX ppm, cols = sample phase 0..15 ('#' = 4/4 bytes ok)`.
- 13 rows from −60000 to +60000 ppm, step 10000, 16 columns each. At phase 8 every row from −50000 to +50000 ppm passes, and ±60000 fails. The window tilts: a slow RX (−ppm) passes at early phases, a fast RX at late phases.
- `I2CT model read PASS`, `I2CT RDATA = 00008583`, `I2CT wrong address -> NACK`, and finally `Result: 0 error(s)`.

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
> ⚠️ Generating again **overwrites `fw\main.c`** with the template, and your application code in it is lost. If `soc_builds\my_mcu\` already exists, copy your `main.c` out first (the AI assistant must ask before doing this; see the rules at the top). `soc_builds\` is git-ignored.

**4. Build and program.** This regenerates the EMPU IP with the right APB2 slots, runs gw_sh, builds the firmware and flashes both:
```powershell
.\soc_builds\my_mcu\run.ps1
```
Add `-NoProgram` to build only, or `-Step fw` after changing only C code. The build prints Gowin's resource use (`Logic`, `Register`, `BSRAM`), `Bitstream: …` and `Built soc.bin (… bytes)`; compare them with socgen's estimate. Programming prints `Verify Success` and `Program and Verify firmware successfully.`

**5. Read the result.** The LED **blinks slowly (1 Hz)** when every peripheral answered with the right ID and slot and passed its self-test. It **blinks fast (5 Hz)** when something failed. A dongle on the console pin shows the table:
```
SoC my_mcu: slot base     ID       INFO     self-test
  s1  40002400 53595330 01000001 PASS sys
  s2  40002500 55415254 01000002 PASS uart_a
```

**P03 example: `socs/hello_uart.toml`.** SYS in slot 1 (`0x40002400`), UART_A in slot 2 (`0x40002500`, tx = 41, rx = 42), console tx = 44. `--check` estimates LUT 650 / FF 541 / BSRAM 8 of 10; the real build used Logic 616, FF 536, BSRAM 8 (2026-12-05), and the board showed the slow blink. Add the application after `soc_check()` in `fw\main.c`. The self-test leaves each UART at 115200 with loopback off, so this works without calling `uartx_init` again:
```c
if (fails == 0 && uartx_puts(UART_A, "hello, world\r\n") != 0) {
    con_puts("UART_A: TX timeout\r\n");
}
```
`uartx_puts` returns the number of bytes it could not send (0 = all sent).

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

**P05 worksheet:** use `content/p05_worksheet.qmd` for UART vectors, the runnable UART-only testbench and the `pattern_uart` budget.

### I2C engineering reference

**1. Make vectors.** For I2C, ch0 = SCL and ch1 = SDA. Master bits drive SDA, and slave bits are checked at one chosen phase:
```powershell
python tools\i2c_vectors.py --phases 16 --sample 7 --c i2c_vec.h
```
`--hex` writes a `$readmemh`-style file for simulation instead. One ADS1115 register read takes 200 steps at 4 phases/bit, or 800 at 16 (the memory holds 1024).

**2. Simulate first.** This needs Python, `iverilog` and `vvp` (OSS CAD Suite) on PATH. Run from `soc-bootcamp\`:
```powershell
powershell -File components\sim\run_pattern.ps1
```
Expected (checked 2026-12-05): `ID = 50415447 (  ok)`; `A loopback: fails=1 first_fail_step=2 (want 1 @ 2)`; `B I2C read 0x8583 (200 steps): status=00000006 fails=0 -> PASS`; `C corrupted expectation: fails=1 first_fail_step=125 -> caught`; D, the tVD sweep, where the first passing phase moves later as the model's tVD grows (tVD 0, 40, 80, 120 → phase 0, 2, 5, 7; 160 → never); `Result: 0 error(s)`. The vectors are regenerated in `components/sim/vec/` (git-ignored).

**3. Build a SoC with it.** `socs/pattern_i2c.toml` has the vector engine on pins 41/42 next to an I2C tester and a UART, with 10 of 10 BSRAM. A second engine needs `sram_kb = 8`. Check both with socgen:
```powershell
python tools\socgen.py socs\pattern_i2c.toml --check
python tools\socgen.py socs\fail\bsram_overflow.toml --check
```
Expected: `… BSRAM 10/10` for the first; the second stops with `ERROR BSRAM 12 > device 10 (M3 SRAM 16 KB uses 8; …)`.

**4. Firmware.** Use `pat_set_rate(PAT, steps_per_s)`, `pat_load(PAT, 0, i2c_vec, n)` and `pat_run(PAT, 0, n, timeout)`, which returns `T_OK` or `T_FAIL`. Then read `FAIL_COUNT`, `FIRST_FAIL` and `FAIL_CH`, and get the recorded waveform with `pat_capture()`. `pat_selftest()` uses LOOP mode, so no wiring is needed.

**Test the tester.** Before trusting a PASS on a real chip, run at least one vector that *must* fail: a flipped expected bit, a missing ACK, a glitch on SCL, or a missing STOP. Predict the failing step first. Then check that `FIRST_FAIL` matches.

**Limits.** Open-drain only, so push-pull buses work only at low rates. The engine samples once per step, at the end, so it misses edges between steps; use more phases or a capture timer for those. The resolution is one phase, so for cycle-level tVD use `04_i2c_tester` `T_SMP`.

## 14. Prompting the AI assistant: structure, prompt types and stage prompts

A prompt is part of the team's engineering work. A good one says **what is to be true at the end** and **how the team will know**. Ask the AI assistant to follow the rules near the top of this guide (read first, stop points, evidence table), so the team's prompt can concentrate on the goal and the spec.

### 14.1 Six-part structure

| Part | Thai label | What the team writes | Example |
|---|---|---|---|
| Context | บริบท | Which skills.md sections and repo files to read | "Read skills.md §9 and m3_blink/README.md" |
| Goal | เป้าหมาย | **One** checkable outcome | "the M3 toggles the LED at 2 Hz from C" |
| Spec | สเปก | The team's own numbers: pins, baud, rates, register rows, expected values | "tx = 41, rx = 42, 115200 8N1" |
| Steps and stop points | ขั้นตอนและจุดหยุด | Order of work, and where the AI assistant must stop for the team | "stop before programming" |
| Don't | ข้อห้าม | What must not change | "don't change the register map" |
| Evidence | หลักฐาน | What proves the goal, and the report format | "build log line, then the evidence table" |

Template to copy. Delete the `<...>` hints, keep the labels:

```text
[บริบท / Context]   อ่าน skills.md §<..> และ <files>
[เป้าหมาย / Goal]    <one checkable outcome>
[สเปก / Spec]        <team's numbers: pins, baud, register rows, expected values>
[ขั้นตอน / Steps]    1) ... 2) ... หยุดก่อน <program / flash / regenerate> และรอทีม
[ข้อห้าม / Don't]    <what must not change>
[หลักฐาน / Evidence] <what proves it>; จบด้วยตารางหลักฐาน
```

### 14.2 Prompt types

Doing (build) is only one of them. Use the others before and after it.

| Type | When | Pattern |
|---|---|---|
| **Explain** (read only) | Before changing anything you don't understand | "Read `<file>`. Explain `<lines / block>` for a year-3 EE student. Don't change any file. List 3 questions we should be able to answer afterwards." |
| **Plan** | Before a multi-step job | "Goal + spec ... Propose a numbered plan with a stop point before each board action and the evidence for each step. Don't run anything yet." |
| **Build** | Doing the work | The six-part structure (14.1). |
| **Review** | After the AI assistant, or another team, made something | "Check `<files>` against skills.md §11.5 one item at a time. Quote the line for each item. Don't fix anything yet." Ask a *fresh* assistant session, or the other team, not the session that wrote the code. |
| **Debug** | Something failed | "Symptom: `<what we saw, exact>`. Expected: `<...>`. Last change: `<...>`. Follow §11.6 from the top. Give one hypothesis, the one check that tests it, then stop." Paste only the error lines, not whole logs. |
| **Improve the guide** | the AI assistant or the team got stuck because the guide was unclear | "We got stuck at `<step>` because `<...>`. Propose a minimal edit to skills.md §<..> as a diff. Don't apply it until we agree." |

### 14.3 How much the team writes, stage by stage

The support fades so that by P05 the team writes and defends its own prompts. The "AI use (skills.md)" row of the rubric grades this.

| Stage | Given | Team writes |
|---|---|---|
| P01 | The whole prompt | Nothing. Run it, then rewrite it in your own words. |
| P02 | The prompt with blanks | The blanks: goal numbers, what to look up in the `.map` |
| P03 | Context, steps, don't, evidence | The **spec** (pins, baud, message, expected console output) |
| P04 (simulation) | Context, steps, scope, evidence | **Goal and spec** (what the shmoo must show, ppm range and step, phases, pass rule) |
| P05 (simulation) | Context, goal, steps, scope, evidence | The **spec** (UART frame, failing step, expected vector and UART status) |
| P04–P05 on the board | Nothing, only the structure | Everything. Teams swap prompts and review them with 14.5 before running them. |

### 14.4 Stage prompts (checked against the repo)

Commands are run from `soc-bootcamp\` in PowerShell. `<...>` marks what the team fills in. The worksheets (`content/p01_worksheet.qmd` … `p05_worksheet.qmd`) carry the same prompts in Thai; if the two differ, the worksheet is what students send, so fix whichever is wrong.

**P01.1, simulation first (whole prompt given)**
```text
[Context] Read the rules at the top of skills.md and §5 "Simulation". iverilog, vvp and GTKWave come from OSS CAD Suite (§2).
[Goal] The p01_blink simulation passes, and we see the checker catch a wrong value.
[Spec] HALF_CYCLES = 4 in the testbench; the LED toggles every 4 clock cycles.
[Steps] 1) Copy content/examples/p01_blink.v and p01_blink_tb.v to %TEMP%\p01_sim and run iverilog -g2012 and vvp there.
        2) In the copy only, change the DUT instance .HALF_CYCLES(HALF_CYCLES) to .HALF_CYCLES(5).
           Don't change localparam HALF_CYCLES = 4. Run again.
        3) Restore the copy, run once more and give the path of p01_blink.vcd.
        Stop before building or programming the board.
[Don't] Don't change files in content/examples.
[Evidence] Commands and quoted output of all 3 runs, then the evidence table.
```

**P01.3, logic blink (whole prompt given)**
```text
[Context] Read skills.md §1–5, then tn4k_hello/top.v, top.cst and build.ps1.
[Goal] Build the baseline bitstream with the open flow and check that the PC sees the board.
[Spec] GW1NSR-LV4C, ID 0x0100981B; LED pin 10 toggles every 6,750,000 cycles (2 Hz blink).
[Steps] Run .\build.ps1 in tn4k_hello (build only) and check top.fs and top_gowin.fs.
        When we say the board is plugged in, read the ID with Gowin programmer_cli -r 0 (§4).
        Stop for our approval before loading SRAM (P01.4).
[Don't] Don't write flash, and don't install or change drivers (e.g. Zadig) without asking.
[Evidence] Evidence table. LED rate and UART "Hello" are "needs team check".
```
For P01.5 (3 Hz), copy `top.v`, `top.cst`, `build.ps1` and `add_fs_header.ps1` to a new `%TEMP%` folder, change `HALF` there, build and load SRAM from the copy (section 7).

**P02, M3 blink (fill the blanks)**
```text
[Context] Read skills.md §9, m3_blink/README.md and m3_blink/fw/main.c.
[Goal] The M3 blinks the LED at <__> Hz from C, and we can explain where the code and data live.
[Spec] GPIO0 at 0x40010000, flash 32 KB, SRAM 16 KB. Blink rate <__> Hz.
[Steps] 1) Explain how main.c toggles the LED (GPIO0->DATAOUT) and how the delay sets the rate.
        2) Change the delay for <__> Hz. In m3_blink, run .\run.ps1 -Step fw -NoProgram and quote the build result.
        3) Stop. When we say so, run .\run.ps1 -Step fw (programs flash, ~20 s).
           Afterwards, if we don't keep the change, git restore m3_blink/fw/main.c.
        4) From m3_blink/fw/blink.map, make a table: .text, .data, .bss, _estack, flash and SRAM bytes used.
           Quote the .map line for every number.
[Don't] Don't change gen_ip.ps1, the linker script or the IP settings.
[Evidence] Evidence table. Blink rate measured by the team.
```

**P03, hello world from our own UART (team writes the spec)**
```text
[Context] Read skills.md §11–12, components/README.md, components/03_uart_tester/README.md and socs/hello_uart.toml.
[Goal] "hello, world" leaves OUR UART (UART_A), not the M3's UART0.
[Spec] <team: tx pin, rx pin, baud, message, how often, expected console table rows>
[Steps] 1) python tools\socgen.py socs\hello_uart.toml --check. Show the slot/address/pin table.
        2) Simulate components/sim/tb_apb.v with -DUART_ONLY as shown in P03.2. Give the exact command and the "error(s)" line.
        3) Stop. When we agree, run python tools\socgen.py socs\hello_uart.toml
           (if soc_builds\hello_uart\ exists, ask first: it overwrites fw\main.c).
        4) In soc_builds\hello_uart\fw\main.c, after the self-test, send the message with uartx_puts(UART_A, ...).
        5) .\soc_builds\hello_uart\run.ps1 -NoProgram. Quote LUT/FF use against socgen's estimate.
        6) Stop. When we say so, run it without -NoProgram.
[Don't] Don't change the register map or any component RTL.
[Evidence] Evidence table. Slow (1 Hz) or fast (5 Hz) blink, the console table on pin 44,
           and "hello, world" on our pin are "needs team check".
```

**P04, UART shmoo in simulation (team writes goal and spec)**
```text
[Context] Read skills.md §11, especially §11.1–11.2 and §11.7, components/03_uart_tester/README.md
          and components/sim/tb_apb.v.
[Goal] <team: what the RX pass window must show, e.g. vs clock error and sample point>
[Spec] <team: TX baud, ppm range and step, phases, bytes per point, pass rule>
[Steps] Run the Icarus command in the P03.2 worksheet with -DUART_ONLY from the repo root.
        If Icarus is missing, say which step is missing and use the pre-lab check.
[Don't] Use the existing testbench and RTL; simulation only.
[Evidence] Copy the shmoo header, all 13 rows and the Result line from stdout.
           Check phase 8 at 0 and ±60000 ppm, quoting the rows. Evidence table.
```
On the board later, the team writes the whole prompt: `uartx_set_rx_ppm(u, baud, ppm)` sets the RX offset and results print on the console, so a USB-UART dongle is needed.

**P05, UART vector engine in simulation**
```text
[Context] Read skills.md §12–13 and content/p05_worksheet.qmd.
[Goal] Compare a normal UART frame, an incorrect expectation and a low stop bit.
[Spec] <team: baud rate, payload, steps per bit, failing step and expected status>
[Steps] From the repo root, follow P05.1 to run p05_uart_vector_tb and save the VCD.
        Follow P05.5 for the two --check commands.
[Don't] Use the existing RTL; simulation and manifest checks only.
[Evidence] Commands, A–D log, VCD and an explanation of PAT_STATUS vs UART_STATUS.
```

Optional references for I2C design and verification:
- Read skills.md §12–13, `components/07_pattern/README.md`, `tools/i2c_vectors.py` and `socs/pattern_i2c.toml`.
- `i2c_vectors.py` makes a register **read** (`--phases`, `--sample`, `--expect`). A write and the fault vectors (NACK, SCL glitch, missing STOP) do not exist yet. If your prompt asks the AI assistant to add them, also ask for a simulation that proves them against the golden model and a deliberately wrong expectation.
- Expected values come from the ADS1115 datasheet, not from the AI assistant. Note that the golden model's OS bit is not the real chip's.
- The I2C pins and pull-up value must come from the instructor's verified pin table.

### 14.5 Prompt checklist (self-check and peer review)

A prompt is ready when the answer to every question is yes:
1. Does it name the skills.md sections and files to read?
2. Is there exactly one goal, and can someone else check it?
3. Are all numbers the team's own (pins, baud, rates, expected values), not left for the AI assistant to choose?
4. Is there a stop point before every board action and before any regenerate or overwrite?
5. Does it say what must not change?
6. Does it say what evidence proves the goal, and who observes it (the AI assistant's log or the team's eyes)?

### 14.6 Common mistakes

| Mistake | Why it hurts | Instead |
|---|---|---|
| "Make P03 work" | No goal to check; the AI assistant decides the spec | Goal + spec (14.1) |
| Asking the AI assistant whether its own code is correct | It tends to agree with itself | Review in a fresh session or by another team, against §11.5 |
| Leaving numbers to the AI assistant ("a suitable baud") | The spec is the team's design decision | Write the number and the reason |
| "Fix the error" with a whole log pasted | the AI assistant guesses at many causes at once | Symptom, expected, last change, one hypothesis (Debug) |
| No stop point | the AI assistant may program or overwrite before you've checked | "Stop before ... and wait for us" |
| Accepting PASS without output | PASS may mean "should work" | Ask for the quoted output; NOT RUN is an honest answer |

## 15. Tang Nano 20K: RISC-V SoC hardware/software co-design (`tn20k_leds/`, `tn20k_rv/`)

The second track runs the same co-design method on a bigger board, with a **soft** CPU that the team can see in full: PicoRV32 (RV32IM) instead of the Cortex-M3 hard core.

On the 4K, the M3, its bus and its peripherals come from Gowin as encrypted IP. Here every part of the SoC is readable Verilog in `tn20k_rv/hw/soc_top.v`:
- reset;
- RAM;
- address decoder;
- LED, button and UART registers;
- **timer**;
- **interrupt controller**.

Each component is a register map in C (`fw/soc.h`) and a block of RTL, and the register map is the contract between them, as in section 11. Everything below was checked on the board on 2026-12-08.

### 15.1 Board and tools

| Item | Value |
|---|---|
| FPGA | Gowin **GW2AR-LV18QN88C8/I7** (GW2AR-18C): 20,736 LUT4, 46 BSRAM, 24 DSP blocks (as the Gowin report counts them), 64 Mbit SDRAM in package |
| USB | BL616 bridge, seen as FTDI-compatible `0403:6010`. Two COM ports: the lower one is JTAG, the higher one is UART (on the reference PC: COM4 and COM7) |
| Clock | 27 MHz on pin 4 (no clock-chip setup needed) |
| LEDs | pins 15–20, **active-low** |
| Button S1 | pin 88 |
| UART | TX pin 69, RX pin 70, through the USB bridge, 115200 8N1 |
| Flash | holds Sipeed's factory LiteX demo; this track loads **SRAM only** (`programmer_cli -r 2`) |

Tools:
- **FPGA build:** Gowin EDA 1.9.11.03 Education. The open flow (section 1) does not support the GW2AR yet, so it is not used here. Builds run headless with `gw_sh build.tcl`.
- **Firmware:** xPack `riscv-none-elf-gcc` 15.2.0-1, unpacked to `C:\tools\` (no installer, about 465 MB). Flags: `-march=rv32im_zicsr_zicntr -mabi=ilp32 -O2 -ffreestanding -nostdlib -nostartfiles`.
- **Simulation:** Icarus from OSS CAD Suite (section 2).

`run.ps1` in `tn20k_rv` finds each tool from an environment variable, falling back to the reference paths: `GOWIN_HOME`, `RV_GCC_BIN`, `OSS_CAD`.

### 15.2 Track stages

| Stage | Confirm | Evidence | Files |
|---|---|---|---|
| P01 LED walk | Gowin flow, pins, LED polarity | LED0→LED5 walk, then all on, then all off, 0.25 s per step | `tn20k_leds/` |
| P02 RISC-V SoC | core / RAM / bus / registers; firmware built into the bitstream | `INFO=0x52560002` banner on the UART; `fw.map` sizes | `tn20k_rv/` |
| P03 UART console | a peripheral = register map + RTL + driver | `tb_soc.v` echoes `[A][b][7]` sent back to back; `[x]` echo on the board | `soc_top.v` `uart`, `soc.h` |
| P04 Timer | timing values are registers | the LED count rate follows `TIMER_LOAD`; `t` gives 4/16/1 Hz, checked by the `i` counts against time | `soc_top.v` timer, `main.c` |
| P05 Interrupt controller | events vs levels, the CPU's IRQ entry | `i` counts increase in the background; a new IRQ source works in simulation | `soc_top.v` IRQ block, `start.S`, `picorv32_ops.h` |

The Thai lesson pages are `content/t20_p01_*.qmd` … `content/t20_p05_*.qmd`, each with a worksheet `content/t20_p0n_worksheet.qmd` (site menu "5 ขั้นสู่ชิปทดสอบ (Tang Nano 20K)"). As in the 4K track, the prompts students send live in the worksheets, and the worksheets work on a copy in `%TEMP%`. The expected values in the worksheets come from runs on 2026-12-08/09.

### 15.3 Build, simulate, program

```powershell
cd tn20k_leds; & "$env:GOWIN_HOME\IDE\bin\gw_sh.exe" build.tcl      # P01
cd ..\tn20k_rv
.\run.ps1 -Step sim       # firmware + whole-SoC simulation (no board)
.\run.ps1 -NoProgram      # firmware + bitstream only
.\run.ps1                 # ... + load SRAM + read COM7 for 3 s
```

- **Firmware is in the bitstream.** `mkhex.py` splits `fw.bin` into four byte-lane hex files, and `soc_top.v` loads them with `$readmemh` into the RAM. So a C change needs the full Gowin build, about 2 minutes. There is no bootloader yet.
- **Before programming,** close every terminal on the UART COM port, then clear `PYTHONIOENCODING` (a non-default value breaks `programmer_cli`).
- **Simulation** (`tb_soc.v`) runs the real firmware. It makes the timer and the S1 debounce short so that interrupts happen within the run, decodes `uart_tx`, and sends characters on `uart_rx`. It prints `[tb] led changes=… trap=0 irq_en=0111`.

### 15.4 Memory map and the hardware/C split

| Address | Register | Hardware does | C does |
|---|---|---|---|
| `0x0000_0000` | RAM 32 KB | 4 byte-lane BSRAMs, preloaded | code, data, stack (`link.ld`) |
| `0x8000_0000` | LED | inverts for active-low pins | writes the pattern |
| `0x8000_0004` | BTN | synchronizes S1 | reads the level |
| `0x8000_0008/0C` | UART_DATA / STAT | shifts bits at 27 MHz / 115200, 16-byte RX FIFO | `uart_putc` waits for TX_BUSY = 0; `uart_getc` reads while RX_VALID |
| `0x8000_0010` | INFO | constant `0x52560002` | reads it first: proves the bus |
| `0x8000_0020/24` | IRQ_PEND / IRQ_EN | latches events, ORs `PEND & EN` onto CPU IRQ line 3 | enables sources, clears events (write 1) |
| `0x8000_0030/34/38` | TIMER_LOAD / COUNT / CTRL | counts down every cycle, reloads, pulses at 0 | chooses the period: `LOAD = CLK_HZ / rate − 1` |
| `0x8000_1000..3FFF` | free | room for the team's peripherals (4 KB pages) | |

The section 11.1 rule holds: **hardware makes and measures timing; C chooses the timing and judges the result.** For example, `TIMER_LOAD` is a register, never a Verilog constant, so `t` changes the rate without a rebuild.

### 15.5 Timer

- **Behaviour:** a 32-bit down-counter. When enabled, it counts from `TIMER_LOAD` to 0, pulses `timer_hit` for one cycle, and reloads.
  - The period is `(TIMER_LOAD + 1)` cycles: `CLK_HZ / 4 − 1` gives 4 Hz.
  - Writing `TIMER_CTRL` also reloads the count, so a new period starts cleanly.
- **Checks, in order:**
  1. In simulation, count the cycles between two `timer_hit` pulses. It must equal `TIMER_LOAD + 1`.
  2. On the board, the `i` timer count over a measured time must match the rate.
  3. The LED rate on a scope or PicoScope is the team's observation.
- **Exercise ideas:**
  - Add a second compare register (a PWM output on a free pin).
  - Add a capture register that latches `TIMER_COUNT` when S1 is pressed.
  - Each idea is one register-map row, a few lines of RTL, one C macro and one test.

### 15.6 Interrupt controller and PicoRV32 interrupts

- **Two kinds of source:**
  - An **event**, such as a one-cycle `timer_hit` or `btn_press`, must be *latched*. Otherwise the CPU misses it. C clears it by writing 1 to its IRQ_PEND bit (W1C).
  - A **level**, such as UART RX_VALID, stays pending until its cause goes away. The handler must remove the cause by draining the FIFO; writing to IRQ_PEND does nothing for it.
- **Into the CPU:** `irq_out = |(IRQ_PEND & IRQ_EN)` drives PicoRV32 IRQ line 3, which is set as level-sensitive (`LATCHED_IRQ = 32'hFFFF_FFF7`).
  - Lines 1 and 2 are PicoRV32's own: illegal instruction / EBREAK, and misaligned access. The handler prints them and halts with `101010` on the LEDs.
- **PicoRV32 is not the standard RISC-V CSR scheme:**
  - It jumps to `PROGADDR_IRQ = 0x10`, with the return address in `q0` and the pending lines in `q1`.
  - `start.S` saves the caller-saved registers, reads q0/q1 with `getq`, calls `irq_handler(pending, pc)` and returns with `retirq`.
  - All lines start masked; `main()` must call `maskirq(0)` after setting IRQ_EN.
  - These instructions are custom, so `picorv32_ops.h` writes them as `.insn` / `.word` encodings that any GCC accepts.
- **Order in `main()`:** set the timer, clear stale events (`IRQ_PEND = TIMER|BTN`), set `IRQ_EN`, then `maskirq(0)`.
- **Shared data:**
  - Variables written in the handler and read in `main()` are `volatile`.
  - The UART ring buffer has one writer per index: the handler writes `head`, and main writes `tail`.
- **Adding a source:** IRQ bit 3 is free and is already in the W1C mask.
  1. Register map row.
  2. `if (done_pulse) irq_latch[3] <= 1;` in `soc_top.v`.
  3. `#define IRQ_X (1u << 3)` in `soc.h`.
  4. A branch in `irq_handler` that clears the bit and does the minimum, plus the bit in `IRQ_EN`.
  5. Simulate before the board.
- **Debug ladder** (stop at the first step that fails):
  1. INFO reads `0x52560002`.
  2. IRQ_PEND shows the bit set.
  3. IRQ_EN has the bit.
  4. `maskirq(0)` was called.
  5. The handler clears the cause: a level that is never cleared means the CPU re-enters the handler forever, so main stops.

### 15.7 Pitfalls found while building it

| Symptom | Cause | Fix |
|---|---|---|
| PowerShell splits `-Wl,--gc-sections,...` | Commas are list operators in PowerShell | Quote it: `'-Wl,--gc-sections,--no-warn-rwx-segments'` |
| Script stops on a linker warning | `$ErrorActionPreference='Stop'` treats native stderr as an error | Judge native tools by exit code only (the `Run` helper in `run.ps1`) |
| `programmer_cli` crashes with a codec error | `PYTHONIOENCODING` set in the environment | `Remove-Item Env:PYTHONIOENCODING` before it |
| Simulation: outputs of `always @*` stay `x` | Icarus evaluates `always @*` only when an input changes, and some never change after time 0 | Use `assign` for such outputs |
| CPU fetches garbage in the first cycle | The bus is undefined before reset releases | Gate the request with `resetn` |
| Fast typing loses characters | One-byte UART receive | 16-byte RX FIFO and a level interrupt |
| Testbench write to a register races the clock | Writing at a posedge | Change it at `@(negedge clk)` |
| Passes simulation, wrong on the board, with a multiplier in the path | Gowin's DSP inference can mis-map some forms; the Education edition encrypts the netlist, so there is no gate-level simulation | Read the value back through a debug register on the board. If wrong, try `(* syn_dspstyle = "logic" *)` and pipeline it to meet timing |
| Timing report shows Fmax below 27 MHz but the board "works" | It works only by margin at room temperature | Always read the Fmax line after a build; pipeline until it passes |

### 15.8 Stage prompts (Tang Nano 20K)

**P02, RISC-V SoC (fill the blanks)**
```text
[Context] Read skills.md §15.1–15.4, tn20k_rv/README.md, fw/soc.h and fw/main.c.
[Goal] Build the SoC with our banner text and explain where code, data and stack are in fw.map.
[Spec] RAM 32 KB at 0x0; INFO = 0x52560002; banner "<__>".
[Steps] 1) Change only the banner string in main.c. 2) Run .\run.ps1 -Step sim and quote the banner line.
        3) Run .\run.ps1 -NoProgram, quote "fw.bin: … bytes used" and the Fmax line of the timing report.
        Stop for our approval before loading SRAM.
[Don't] Don't write flash. Don't change soc_top.v.
[Evidence] Evidence table. The banner on COM<__> is "needs team check".
```

**P04, Timer (fill the blanks)**
```text
[Context] Read skills.md §15.4–15.5 and the timer block in tn20k_rv/hw/soc_top.v.
[Goal] The LED counter runs at <__> Hz, set only from C.
[Spec] CLK_HZ = 27 000 000; TIMER_LOAD = CLK_HZ / <__> − 1. Don't change the RTL.
[Steps] 1) Show the arithmetic for TIMER_LOAD. 2) Change main.c, run -Step sim, and report the cycles between two
        timer_hit pulses in simulation. 3) Build with -NoProgram. Stop before loading SRAM.
[Don't] Don't make the period a Verilog constant.
[Evidence] Evidence table; the LED rate measured with a scope is "needs team check".
```

**P05, add an interrupt source (fill the blanks)**
```text
[Context] Read skills.md §15.6 and the interrupt-controller block in tn20k_rv/hw/soc_top.v, fw/start.S and fw/main.c.
[Goal] A new event <__> raises IRQ bit 3 and the handler counts it.
[Spec] Register map row we wrote: <__>. Bit 3 is an event (latched, write 1 to clear).
[Steps] 1) Propose the RTL and C changes and wait for our OK. 2) Add a check to tb_soc.v and run -Step sim.
        3) Build with -NoProgram. Stop before loading SRAM.
[Don't] Don't change the existing bits 0–2 or the PicoRV32 parameters.
[Evidence] Evidence table with the simulation output that shows the count increasing.
```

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
- **Files.** A revised existing page comes back as the whole file under its own name, with a summary of the changes. New pages: each stage has its lesson page (`content/p01_dev_tools.qmd`, `p02_soc_arch.qmd`, `p03_custom_uart.qmd`, `p04_tunable.qmd`, `p05_custom_chip.qmd`) and `content/<p0n>_worksheet.qmd`; `<p0n>_quiz.qmd` and `<p0n>_instructor.qmd` exist for P01 so far. Use the same YAML header as the stage pages. Prompts students send live in the worksheet only (the lesson page links to it). Quiz answers go only in the instructor file.
- **Unknown facts.** A draft must not invent pins, addresses, timings or results. Anything not in the attached files is marked `[ต้องตรวจ: ...]` ("needs checking") and resolved before merging.

**Review checklist (Claude, before merging a draft)**
1. Every number, pin, address, file and register name matches the repo.
2. Anything not yet confirmed on the board is still described as unconfirmed.
3. The worksheet covers every checkpoint of its stage page, and each piece of evidence it asks for can be produced with the team kit.
4. Each quiz question has exactly one correct answer, and the key explains why.
5. The site renders with no broken links. Inside Dropbox, render a copy outside it (Quarto fails with os error 32 there).
6. Every `[ต้องตรวจ]` is answered or moved to the open questions.
