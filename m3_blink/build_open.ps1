# m3_blink with the OPEN flow (no Gowin IDE for the build): yosys -> nextpnr-himbaechel -> Apicula gowin_pack.
# EXPERIMENTAL alternative to run.ps1 (skills.md section 9, "Alternative: open-source flow").
#   .\build_open.ps1                 build FPGA (hw\top_open.v) + firmware, no programming
#   .\build_open.ps1 -Program        then write flash with Gowin programmer_cli -r 30 (FTDI driver)
#   .\build_open.ps1 -Program -Programmer ofl   openFPGALoader --mcufw instead (needs WinUSB, Zadig)
# Outputs: hw\impl\open\m3_blink_open.fs (Apicula), m3_blink_open_gowin.fs (with //CheckSum header), fw\blink.bin
param(
    [switch]$Program,
    [ValidateSet('gowin','ofl')][string]$Programmer = 'gowin',
    [string]$Venv      = "$env:USERPROFILE\.venvs\fpga",
    [string]$GowinHome = $(if ($env:GOWIN_HOME)  { $env:GOWIN_HOME }  else { 'D:\Gowin\Gowin_V1.9.11.03_Education_x64' }),
    [string]$OssCad    = $(if ($env:OSS_CAD)     { $env:OSS_CAD }     else { 'C:\oss-cad-suite' }),
    [string]$ArmGccBin = $(if ($env:ARM_GCC_BIN) { $env:ARM_GCC_BIN } else { "$env:LOCALAPPDATA\stm32cube\bundles\gnu-tools-for-stm32\14.3.1+st.2\bin" })
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$S    = "$Venv\Scripts"
$out  = "$root\hw\impl\open"
function Step($m) { Write-Host "`n=== $m ===" -ForegroundColor Cyan }
function Check($what) { if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" } }
if (-not (Test-Path "$S\gowin_pack.exe")) { throw "Apicula not found in '$Venv'. Install the section 1 venv first." }
New-Item -ItemType Directory -Force $out | Out-Null

Copy-Item "$root\hw\top_open.v", "$root\hw\top.cst" $out -Force   # yowasp (WebAssembly) only sees the current folder
Push-Location $out
try {
    Step 'Synthesis (yosys)'
    & "$S\yowasp-yosys.exe" -q -l synth.log -p "read_verilog top_open.v; synth_gowin -nolutram -nowidelut -setundef -json synth.json"
    Check 'yosys'
    Select-String -Path synth.log -Pattern '^\s+\d+\s+(EMCU|FLASH256K|SDPB)\b' | Select-Object -Last 3 | ForEach-Object { $_.Line.Trim() }

    Step 'Place and route (nextpnr-himbaechel)'
    & "$S\yowasp-nextpnr-himbaechel-gowin.exe" --json synth.json --write pnr.json --device GW1NSR-LV4CQN48PC7/I6 `
        --vopt family=GW1NS-4 --vopt cst=top.cst --freq 27 -l pnr.log -q
    Check 'nextpnr'
    Select-String -Path pnr.log -Pattern 'LUT4:|DFF:|BSRAM:|EMCU:' | Select-Object -Last 4 | ForEach-Object { $_.Line.Trim() }

    Step 'Bitstream (gowin_pack, no -c: compression does not work with the EMCU)'
    & "$S\gowin_pack.exe" -d GW1NS-4 --mspi_as_gpio -o m3_blink_open.fs pnr.json
    Check 'gowin_pack'
    & "$root\..\tn4k_hello\add_fs_header.ps1" -In m3_blink_open.fs -Out m3_blink_open_gowin.fs
} finally { Pop-Location }

Step 'Build firmware (arm-none-eabi-gcc, same as run.ps1)'
$env:ARM_GCC_BIN = $ArmGccBin
Push-Location $root
try { & "$root\fw\build.ps1" } finally { Pop-Location }

$fs  = "$out\m3_blink_open.fs"
$gfs = "$out\m3_blink_open_gowin.fs"
$bin = "$root\fw\blink.bin"
"Bitstream: $gfs ($((Get-Item $gfs).Length) bytes)"

if ($Program) {
    if ($Programmer -eq 'ofl') {
        Step 'Program flash (openFPGALoader, needs WinUSB on interface 0)'
        $env:PATH = "$OssCad\bin;$OssCad\lib;$env:PATH"
        & openFPGALoader -b tangnano4k -f --mcufw $bin $fs
    } else {
        Step 'Program flash (programmer_cli -r 30: bitstream + firmware, verify)'
        if (-not (Test-Path "$GowinHome\Programmer\bin\programmer_cli.exe")) {
            throw "Gowin Programmer not found at '$GowinHome'. Set GOWIN_HOME (then reopen PowerShell and your AI assistant) or pass -GowinHome."
        }
        Remove-Item Env:PYTHONIOENCODING -ErrorAction SilentlyContinue
        $o = cmd /c "`"$GowinHome\Programmer\bin\programmer_cli.exe`" -d GW1NSR-4C -r 30 --fsFile `"$gfs`" --mcuFile `"$bin`" 2>&1"
        $o | Select-String 'Verify Success|successfully|rror' | ForEach-Object { $_.Line.Trim() }
        if (-not ($o -match 'Program and Verify firmware successfully')) { throw 'Programming failed (see output above)' }
    }
}
