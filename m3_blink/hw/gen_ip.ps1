# Generate the Gowin_EMPU (GW1NS-4C) IP without the GUI.
# The IP generator only copies Gowin's templates and writes two include files:
#   config.v          -> `define per enabled feature (same names the GUI writes)
#   gowin_empu_name.v -> module name macros
# Edit $features / $sramKB, then rerun. SRAM must match fw/gowin_m3.ld.
param(
    [string]$GowinHome = $(if ($env:GOWIN_HOME) { $env:GOWIN_HOME } else { 'D:\Gowin\Gowin_V1.9.11.03_Education_x64' }),
    [ValidateSet(2,4,8,16)][int]$SramKB = 16
)
$ErrorActionPreference = 'Stop'
$features = @('GOWIN_GPIO_SUPPORT', 'GOWIN_UART0_SUPPORT')   # add e.g. GOWIN_APB2_SUPPORT, GOWIN_APB2_M1_SUPPORT

$src = Join-Path $GowinHome 'IDE\ipcore\gowin_empu_gw1ns4\data'
$dst = Join-Path $PSScriptRoot 'ip\gowin_empu'
New-Item -ItemType Directory -Force $dst | Out-Null
Copy-Item "$src\gowin_empu.v", "$src\gowin_empu_top.v" $dst -Force

$brams = @{2 = 1; 4 = 2; 8 = 4; 16 = 8}[$SramKB]          # 1 BSRAM = 2 KB
$cfg = ($features + "NUM_BRAMS_$brams") | ForEach-Object { "``define $_" }
Set-Content -Encoding ascii "$dst\config.v" $cfg
Set-Content -Encoding ascii "$dst\gowin_empu_name.v" @(
    '`define getname(oriName,tmodule_name) \~oriName.tmodule_name',
    '`define module_name_empu Gowin_EMPU_Top'
)
"IP generated in $dst  (SRAM $SramKB KB, features: $($features -join ', '))"
