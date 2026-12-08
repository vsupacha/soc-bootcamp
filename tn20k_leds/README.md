# tn20k_leds: LED test for the Tang Nano 20K

The first design to load on a new Tang Nano 20K. It checks the clock, the pins and the LED polarity before any CPU is involved.

Each step lasts 0.25 s: LED0 to LED5 light one at a time, then all six turn on, then all turn off.
- The walking light shows the pin order.
- The all-on and all-off steps show the polarity: the LEDs are active-low.

Verified on the board on 2026-12-08.

| File | What |
|---|---|
| `top.v` | Counter from the 27 MHz clock (pin 4) driving six active-low LEDs (pins 15–20) |
| `top.cst` | Pins |
| `build.tcl` | Gowin `gw_sh` batch build |

```powershell
& "$env:GOWIN_HOME\IDE\bin\gw_sh.exe" build.tcl
& "$env:GOWIN_HOME\Programmer\bin\programmer_cli.exe" -d GW2AR-18C -r 2 --fsFile "$PWD\impl\pnr\tn20k_leds.fs"
```

`-r 2` loads SRAM only, so a power cycle brings back the factory demo from flash. If `programmer_cli` fails with a Python encoding error, clear `PYTHONIOENCODING` first.
