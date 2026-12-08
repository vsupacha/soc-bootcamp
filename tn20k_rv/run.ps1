# tn20k_rv: PicoRV32 SoC on the Tang Nano 20K, firmware baked into block RAM.
#   .\run.ps1                build firmware, build FPGA, load SRAM, read UART for 3 s
#   .\run.ps1 -Step sim      firmware + Icarus simulation only (no board)
#   .\run.ps1 -Flash         write external flash instead of SRAM (replaces the factory LiteX demo; untested)
#   .\run.ps1 -NoProgram     build only
param(
    [ValidateSet('all','fw','sim','hw')][string]$Step = 'all',
    [switch]$Flash,
    [switch]$NoProgram,
    [string]$Port      = 'COM7',
    [string]$GowinHome = $(if ($env:GOWIN_HOME)  { $env:GOWIN_HOME }  else { 'C:\Gowin\Gowin_V1.9.11.03_Education_x64' }),
    [string]$RvGccBin  = $(if ($env:RV_GCC_BIN)  { $env:RV_GCC_BIN }  else { 'C:\tools\xpack-riscv-none-elf-gcc-15.2.0-1\bin' }),
    [string]$OssCad    = $(if ($env:OSS_CAD)     { $env:OSS_CAD }     else { 'C:\oss-cad-suite' })
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$fw   = "$root\fw"
$hw   = "$root\hw"
$fs   = "$hw\impl\pnr\tn20k_rv.fs"
function Step($m) { Write-Host "`n=== $m ===" -ForegroundColor Cyan }
# Judge native tools by exit code only: warnings on stderr must not stop the script.
function Run($exe) {
    $ErrorActionPreference = 'Continue'
    & $exe @args 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { throw "$exe failed" }
}

# ---- firmware (always: the bitstream and the simulation both need the hex files)
Step 'Build firmware (riscv-none-elf-gcc, rv32im)'
$cc = "$RvGccBin\riscv-none-elf-gcc.exe"
Run $cc -march=rv32im_zicsr_zicntr -mabi=ilp32 -O2 -ffreestanding -nostdlib -nostartfiles `
    -Wall '-Wl,--gc-sections,--no-warn-rwx-segments' -T "$fw\link.ld" "-Wl,-Map=$fw\fw.map" -o "$fw\fw.elf" "$fw\start.S" "$fw\main.c" -lgcc
Run "$RvGccBin\riscv-none-elf-objcopy.exe" -O binary "$fw\fw.elf" "$fw\fw.bin"
Run py -I "$fw\mkhex.py" "$fw\fw.bin" $hw 32768
if ($Step -eq 'fw') { return }

# ---- simulation: the whole SoC running the real firmware
if ($Step -eq 'sim') {
    Step 'Simulate (Icarus Verilog)'
    $env:PATH = "$OssCad\bin;$OssCad\lib;$env:PATH"
    Push-Location $hw
    try {
        Run iverilog -g2012 -o tb.vvp tb_soc.v soc_top.v vendor/picorv32.v
        Run vvp -n tb.vvp
    } finally { Pop-Location }
    return
}

# ---- FPGA build
Step 'Build FPGA (gw_sh)'
Push-Location $hw
cmd /c "`"$GowinHome\IDE\bin\gw_sh.exe`" build.tcl > gw_build.log 2>&1"
$ok = $LASTEXITCODE -eq 0
Pop-Location
Get-Content "$hw\gw_build.log" | Select-String 'ERROR' | ForEach-Object { Write-Host $_ -ForegroundColor Red }
if (-not $ok -or -not (Test-Path $fs)) { throw "FPGA build failed - see hw\gw_build.log" }
"Bitstream: $fs"
if ($Step -eq 'hw' -or $NoProgram) { return }

# ---- program (COM port must be closed)
# 2 = SRAM Program. 9 = exFlash Erase,Program,Verify (GW2AR has no embedded flash; config flash is external).
# -Flash is not yet tried on the board.
$op = if ($Flash) { 9 } else { 2 }
Step $(if ($Flash) { 'Program flash' } else { 'Load SRAM' })
Remove-Item Env:PYTHONIOENCODING -ErrorAction SilentlyContinue
$out = cmd /c "`"$GowinHome\Programmer\bin\programmer_cli.exe`" -d GW2AR-18C -r $op --fsFile `"$fs`" 2>&1"
$out | Where-Object { $_ -match 'Error|Finished|Status Code|Target Device' } | ForEach-Object { $_.Trim() }
if (-not ($out -match 'Finished')) { throw "Programming failed. Close any terminal on $Port, or replug the board." }

# ---- watch the UART
Step "UART on $Port (115200 8N1, 3 s; banner is sent once at reset)"
$p = New-Object System.IO.Ports.SerialPort $Port,115200,None,8,One
$p.Open(); Start-Sleep -Seconds 3; $s = $p.ReadExisting(); $p.Close()
if ($s) { $s } else { Write-Host 'No UART data (the banner may have gone out before the port opened).' -ForegroundColor Yellow }
