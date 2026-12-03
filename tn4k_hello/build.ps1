# Build + program Tang Nano 4K (open-source build flow)
# Usage: .\build.ps1                     -> build only
#        .\build.ps1 -Sram               -> build + load SRAM (lost at power-off)
#        .\build.ps1 -Flash              -> build + write embedded flash
#        .\build.ps1 -Sram -Programmer ofl  -> program with openFPGALoader (needs WinUSB via Zadig)
# Default programmer is Gowin programmer_cli, which uses FTDI's own driver (no Zadig).
param(
    [switch]$Sram,
    [switch]$Flash,
    [ValidateSet('gowin','ofl')][string]$Programmer = 'gowin',
    [string]$GowinHome = $(if ($env:GOWIN_HOME) { $env:GOWIN_HOME } else { 'D:\Gowin\Gowin_V1.9.11.03_Education_x64' }),
    [string]$OssCad    = $(if ($env:OSS_CAD)    { $env:OSS_CAD }    else { 'C:\oss-cad-suite' })
)
$ErrorActionPreference = 'Stop'
$S = "$env:USERPROFILE\.venvs\fpga\Scripts"   # venv kept outside Dropbox/OneDrive (file locks)
Set-Location $PSScriptRoot

& "$S\yowasp-yosys.exe" -q -p "read_verilog top.v; synth_gowin -top top -json top.json"
& "$S\yowasp-nextpnr-himbaechel-gowin.exe" --json top.json --write pnr.json `
    --device GW1NSR-LV4CQN48PC7/I6 --vopt family=GW1NS-4 --vopt cst=top.cst -q
& "$S\gowin_pack.exe" -d GW1NS-4 -o top.fs pnr.json
"Built top.fs ($((Get-Item top.fs).Length) bytes)"
& "$PSScriptRoot\add_fs_header.ps1" -In top.fs -Out top_gowin.fs   # Gowin programmer needs the //CheckSum header

function Invoke-GowinProgram([int]$op, [string]$what) {
    # op 2 = SRAM Program, op 5 = embFlash Erase,Program
    Remove-Item Env:PYTHONIOENCODING -ErrorAction SilentlyContinue   # programmer_cli crashes on utf-8:surrogateescape
    $pc  = "$GowinHome\Programmer\bin\programmer_cli.exe"
    $fs  = Join-Path $PSScriptRoot 'top_gowin.fs'
    $out = cmd /c "`"$pc`" -d GW1NSR-4C -r $op --fsFile `"$fs`" 2>&1"
    $out | Where-Object { $_ -match 'Error|Finished|Success|successfully' } | ForEach-Object { $_.Trim() }
    if (($out -match 'Error') -or -not ($out -match 'Finished')) {
        throw "$what failed. If it says 'Cable failed to open', unplug and replug the board; both interfaces must be on FTDI's driver."
    }
}

if ($Programmer -eq 'gowin') {
    if ($Sram)  { Invoke-GowinProgram 2 'SRAM load' }
    if ($Flash) { Invoke-GowinProgram 5 'Flash write' }
} else {
    $env:PATH = "$OssCad\bin;$OssCad\lib;$env:PATH"   # openFPGALoader needs its DLLs
    if ($Sram)  { & openFPGALoader -b tangnano4k top.fs }
    if ($Flash) { & openFPGALoader -b tangnano4k -f top.fs }
}
