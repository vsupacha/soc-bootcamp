# Build + program a socgen SoC: EMPU IP -> FPGA (gw_sh) -> firmware (GCC) -> flash (programmer_cli).
#   .\run.ps1               everything, then write flash (bitstream + firmware)
#   .\run.ps1 -NoProgram    build only
#   .\run.ps1 -Step fw      firmware only (keeps the last bitstream)
param(
    [ValidateSet('all','ip','hw','fw')][string]$Step = 'all',
    [switch]$NoProgram,
    [string]$GowinHome = $(if ($env:GOWIN_HOME)  { $env:GOWIN_HOME }  else { 'D:\Gowin\Gowin_V1.9.11.03_Education_x64' }),
    [string]$ArmGccBin = $(if ($env:ARM_GCC_BIN) { $env:ARM_GCC_BIN } else { "$env:LOCALAPPDATA\stm32cube\bundles\gnu-tools-for-stm32\14.3.1+st.2\bin" })
)
$ErrorActionPreference = 'Stop'
if (($Step -ne 'fw' -or -not $NoProgram) -and -not (Test-Path "$GowinHome\IDE\bin\gw_sh.exe")) {
    throw "Gowin not found at '$GowinHome'. Set GOWIN_HOME (then reopen PowerShell and your AI assistant) or pass -GowinHome."
}
$root = $PSScriptRoot
function Step($m) { Write-Host "`n=== $m ===" -ForegroundColor Cyan }
$name = (Select-String -Path "$root\hw\build.tcl" -Pattern 'output_base_name (\S+)').Matches[0].Groups[1].Value
$fs   = "$root\hw\impl\pnr\$name.fs"
$bin  = "$root\fw\soc.bin"

if ($Step -in 'all','ip') {
    Step 'Generate Gowin_EMPU IP (features from hw\ip_features.txt)'
    $dst = "$root\hw\ip\gowin_empu"
    New-Item -ItemType Directory -Force $dst | Out-Null
    Copy-Item "$GowinHome\IDE\ipcore\gowin_empu_gw1ns4\data\gowin_empu.v", "$GowinHome\IDE\ipcore\gowin_empu_gw1ns4\data\gowin_empu_top.v" $dst -Force
    Get-Content "$root\hw\ip_features.txt" | Where-Object { $_ } | ForEach-Object { "``define $_" } | Set-Content -Encoding ascii "$dst\config.v"
    Set-Content -Encoding ascii "$dst\gowin_empu_name.v" @('`define getname(oriName,tmodule_name) \~oriName.tmodule_name', '`define module_name_empu Gowin_EMPU_Top')
    (Get-Content "$dst\config.v") -join ' '
}
if ($Step -in 'all','hw') {
    Step 'Build FPGA (gw_sh)'
    Push-Location "$root\hw"
    cmd /c "`"$GowinHome\IDE\bin\gw_sh.exe`" build.tcl > gw_build.log 2>&1"
    $ok = $LASTEXITCODE -eq 0
    Pop-Location
    Get-Content "$root\hw\gw_build.log" | Select-String 'ERROR' | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    if (-not $ok -or -not (Test-Path $fs)) { throw "FPGA build failed - see hw\gw_build.log" }
    Get-Content "$root\hw\gw_build.log" | Select-String 'Logic|Register|BSRAM|I/O Port' | Select-Object -First 6 | ForEach-Object { $_.Line.Trim() }
    "Bitstream: $fs"
}
if ($Step -in 'all','fw') {
    Step 'Build firmware'
    $env:ARM_GCC_BIN = $ArmGccBin
    Push-Location $root   # fw\build.ps1 changes directory; return the caller to where it was
    try { & "$root\fw\build.ps1" } finally { Pop-Location }
}
if (-not $NoProgram) {
    Step 'Program flash (programmer_cli: bitstream + firmware, verify)'
    Remove-Item Env:PYTHONIOENCODING -ErrorAction SilentlyContinue
    $out = cmd /c "`"$GowinHome\Programmer\bin\programmer_cli.exe`" -d GW1NSR-4C -r 30 --fsFile `"$fs`" --mcuFile `"$bin`" 2>&1"
    $out | Where-Object { $_ -match 'Error|Success|successfully' } | ForEach-Object { $_.Trim() }
    if (-not ($out -match 'Program and Verify firmware successfully')) { throw "Programming failed (replug the board if 'Cable failed to open')." }
    'LED: slow blink = all self-tests PASS, fast blink = a peripheral failed (see console on the con_tx pin).'
}
