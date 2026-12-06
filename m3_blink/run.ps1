# One-shot M3 flow: gen IP -> build FPGA -> build firmware -> program -> check
#   .\run.ps1                 everything, write to flash
#   .\run.ps1 -Step fw        firmware only (rebuild + flash, keeps last .fs)
#   .\run.ps1 -NoProgram      build only
#   .\run.ps1 -Watch COM5     after programming, read UART from an external dongle for 3 s
#   .\run.ps1 -Programmer ofl use openFPGALoader (WinUSB) instead of Gowin programmer_cli (FTDI driver)
param(
    [ValidateSet('all','ip','hw','fw')][string]$Step = 'all',
    [switch]$NoProgram,
    [ValidateSet('gowin','ofl')][string]$Programmer = 'gowin',   # gowin = FTDI driver, ofl = WinUSB
    [string]$Watch,
    [string]$GowinHome = $(if ($env:GOWIN_HOME)  { $env:GOWIN_HOME }  else { 'D:\Gowin\Gowin_V1.9.11.03_Education_x64' }),
    [string]$OssCad    = $(if ($env:OSS_CAD)     { $env:OSS_CAD }     else { 'C:\oss-cad-suite' }),
    [string]$ArmGccBin = $(if ($env:ARM_GCC_BIN) { $env:ARM_GCC_BIN } else { "$env:LOCALAPPDATA\stm32cube\bundles\gnu-tools-for-stm32\14.3.1+st.2\bin" })
)
$ErrorActionPreference = 'Stop'
if (($Step -ne 'fw' -or -not $NoProgram) -and -not (Test-Path "$GowinHome\IDE\bin\gw_sh.exe")) {
    throw "Gowin not found at '$GowinHome'. Set GOWIN_HOME (then reopen PowerShell and your AI assistant) or pass -GowinHome."
}
$root = $PSScriptRoot
$fs   = "$root\hw\impl\pnr\m3_blink.fs"
$bin  = "$root\fw\blink.bin"
function Step($m) { Write-Host "`n=== $m ===" -ForegroundColor Cyan }

if ($Step -in 'all','ip') {
    Step 'Generate Gowin_EMPU IP'
    & "$root\hw\gen_ip.ps1" -GowinHome $GowinHome
}

if ($Step -in 'all','hw') {
    Step 'Build FPGA (gw_sh)'
    Push-Location "$root\hw"
    cmd /c "`"$GowinHome\IDE\bin\gw_sh.exe`" build.tcl > gw_build.log 2>&1"
    $ok = $LASTEXITCODE -eq 0
    Pop-Location
    Get-Content "$root\hw\gw_build.log" | Select-String 'ERROR' | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    if (-not $ok -or -not (Test-Path $fs)) { throw "FPGA build failed - see hw\gw_build.log" }
    "Bitstream: $fs ($((Get-Item $fs).Length) bytes)"
}

if ($Step -in 'all','fw') {
    Step 'Build firmware (arm-none-eabi-gcc)'
    $env:ARM_GCC_BIN = $ArmGccBin
    Push-Location $root   # fw\build.ps1 changes directory; return the caller to where it was
    try { & "$root\fw\build.ps1" } finally { Pop-Location }
}

if (-not $NoProgram) {
    if (-not (Test-Path $fs)) { throw "No bitstream yet - run with -Step all or hw first" }
    if ($Programmer -eq 'gowin') {
        # Gowin programmer_cli: needs the FTDI driver on BOTH interfaces (no Zadig).
        Step 'Program flash (Gowin programmer_cli: firmware erase, program, verify)'
        Remove-Item Env:PYTHONIOENCODING -ErrorAction SilentlyContinue   # it crashes on utf-8:surrogateescape
        $pc = "$GowinHome\Programmer\bin\programmer_cli.exe"
        $out = cmd /c "`"$pc`" -d GW1NSR-4C -r 30 --fsFile `"$fs`" --mcuFile `"$bin`" 2>&1"
        $out | Where-Object { $_ -match 'Error|Success|successfully|ID Code' } | ForEach-Object { $_.Trim() }
        if (-not ($out -match 'Program and Verify firmware successfully')) {
            throw "Programming failed. If it says 'Cable failed to open', unplug and replug the board."
        }
    } else {
        # openFPGALoader: needs WinUSB on interface 0 (Zadig).
        Step 'Program flash (openFPGALoader: bitstream + MCU firmware)'
        $env:PATH = "$OssCad\bin;$OssCad\lib;$env:PATH"
        & openFPGALoader -b tangnano4k -f --mcufw $bin $fs
        if ($LASTEXITCODE -ne 0) { throw "Programming failed (board plugged in? interface 0 on WinUSB?)" }
    }
}

if ($Watch) {
    Step "UART on $Watch (115200 8N1, 3 s)"
    Start-Sleep -Milliseconds 500
    $p = New-Object System.IO.Ports.SerialPort $Watch,115200,None,8,One
    $p.Open(); Start-Sleep -Seconds 3; $s = $p.ReadExisting(); $p.Close()
    if ($s) { $s } else { Write-Host 'No UART data received.' -ForegroundColor Yellow }
}
Step 'Done'
