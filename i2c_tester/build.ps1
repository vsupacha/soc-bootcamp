# I2C tester + golden ADS1115 model: simulate, build (open flow), program (Gowin programmer_cli)
#   .\build.ps1 -Sim       run both simulations
#   .\build.ps1            build only
#   .\build.ps1 -Sram      build + load SRAM (flash keeps whatever was there)
#   .\build.ps1 -Flash     build + write embedded flash
param(
    [switch]$Sim, [switch]$Sram, [switch]$Flash,
    [string]$GowinHome = $(if ($env:GOWIN_HOME) { $env:GOWIN_HOME } else { 'D:\Gowin\Gowin_V1.9.11.03_Education_x64' }),
    [string]$OssCad    = $(if ($env:OSS_CAD)    { $env:OSS_CAD }    else { 'C:\oss-cad-suite' })
)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$S   = "$env:USERPROFILE\.venvs\fpga\Scripts"
$rtl = 'rtl/top.v', 'rtl/i2c_tester.v', 'rtl/ads1115_model.v', 'rtl/uart_tx.v'

if ($Sim) {
    $env:PATH = "$OssCad\bin;$OssCad\lib;$env:PATH"
    $out = "$env:TEMP\i2c_sim.vvp"
    iverilog -g2005 -o $out sim/tb.v rtl/i2c_tester.v rtl/ads1115_model.v; vvp -n $out
    iverilog -g2005 -o $out sim/tb_top.v @rtl;                              vvp -n $out
    return
}

& "$S\yowasp-yosys.exe" -q -p "read_verilog $($rtl -join ' '); synth_gowin -top top -json top.json"
& "$S\yowasp-nextpnr-himbaechel-gowin.exe" --json top.json --write pnr.json `
    --device GW1NSR-LV4CQN48PC7/I6 --vopt family=GW1NS-4 --vopt cst=top.cst -q
& "$S\gowin_pack.exe" -d GW1NS-4 -o top.fs pnr.json
& "$PSScriptRoot\..\tn4k_hello\add_fs_header.ps1" -In top.fs -Out top_gowin.fs

function Invoke-GowinProgram([int]$op, [string]$what) {
    Remove-Item Env:PYTHONIOENCODING -ErrorAction SilentlyContinue
    $fs  = Join-Path $PSScriptRoot 'top_gowin.fs'
    $out = cmd /c "`"$GowinHome\Programmer\bin\programmer_cli.exe`" -d GW1NSR-4C -r $op --fsFile `"$fs`" 2>&1"
    $out | Where-Object { $_ -match 'Error|Finished|User Code' } | ForEach-Object { $_.Trim() }
    if (($out -match 'Error') -or -not ($out -match 'Finished')) { throw "$what failed (replug the board if 'Cable failed to open')." }
}
if ($Sram)  { Invoke-GowinProgram 2 'SRAM load' }
if ($Flash) { Invoke-GowinProgram 5 'Flash write' }
