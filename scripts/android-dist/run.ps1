# ============================================================
# zm5 - launch the Android release build on the project emulator
#
# Usage:
#   dist\android\run.bat                 (double-click, same thing)
#   dist\android\run.ps1
#
# Steps: ensure the emulator is up -> install this folder's release APK ->
# start MainActivity. Everything is project-local (toolchain\), nothing is
# installed outside the repo.
#
# NOTE ON SPEED: this machine cannot run the emulator with host GPU - Flutter
# then renders a permanently black screen (verified with both Impeller and
# Skia backends). The working mode is software rendering, which is CPU-bound,
# so expect the emulator to be slow and to peg the host CPU. See
# docs/SETUP-ANDROID.md section 9.5.
#
# ASCII-only on purpose: PowerShell 5.1 mis-decodes UTF-8 without BOM.
# ============================================================
param(
    # Keep Android's own window/transition animations. Off by default because
    # under software rendering they cost real tap responsiveness.
    [switch]$KeepAnimations
)

$ErrorActionPreference = 'Stop'

# Native tools (adb, emulator) report perfectly normal progress on stderr: the
# first `adb devices` of a cold session prints "daemon not running; starting
# now" to stderr, and PowerShell 5.1 turns ANY stderr line from a native
# command into a terminating NativeCommandError while $ErrorActionPreference is
# 'Stop'. That killed this launcher on line 1 of the first adb call, i.e. every
# time adb's background daemon was not up yet (fresh boot / after reboot).
# So: never call a native tool directly here - go through Invoke-Native, which
# captures stdout+stderr and hands back the exit code instead of throwing.
function Invoke-Native {
    param(
        [Parameter(Mandatory = $true)][string]$Exe,
        [string[]]$Arguments = @()
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $Exe @Arguments 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    [pscustomobject]@{
        Lines    = @($out | ForEach-Object { "$_" })
        ExitCode = $code
    }
}

# <repo>\dist\android\run.ps1 -> <repo>
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent (Split-Path -Parent $here)

$envFile = Join-Path $root 'scripts\env.ps1'
if (-not (Test-Path $envFile)) {
    throw "Missing $envFile - rebuild it first (see docs/SETUP.md)."
}
. $envFile

$adb = Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe'
$emuExe = Join-Path $env:ANDROID_HOME 'emulator\emulator.exe'
if (-not (Test-Path $adb)) { throw "adb not found at $adb" }

$avdName = 'zm5'
$pkg = 'com.zm5.zm5'
$activity = "$pkg/.MainActivity"

$apk = Get-ChildItem -LiteralPath $here -Filter *.apk -ErrorAction SilentlyContinue |
    Select-Object -First 1
if (-not $apk) {
    throw "No APK next to this script - run scripts\build-android.ps1 first."
}

function Test-DeviceOnline {
    # NOTE: `adb devices` emits CRLF. Anchoring on 'device$' therefore matches
    # nothing and would make us start a SECOND emulator on top of a running
    # one - hence \s*$ instead.
    $r = Invoke-Native $adb @('devices')
    return [bool]($r.Lines | Where-Object { $_ -match 'device\s*$' })
}

# pidof right after `am start` is often still empty; retry briefly.
# NOTE: the variable must NOT be named $pid / $PID - that is a PowerShell
# read-only automatic variable and assigning to it throws.
function Get-AppPid {
    param([int]$Tries = 10)
    foreach ($i in 1..$Tries) {
        $r = Invoke-Native $adb @('shell', 'pidof', $pkg)
        # Gate on the exit code: pidof exits 1 when the app is not running, and
        # its stderr text must never be mistaken for a pid.
        $appPid = if ($r.ExitCode -eq 0) { ($r.Lines -join ' ').Trim() } else { '' }
        if ($appPid) { return $appPid }
        Start-Sleep -Seconds 1
    }
    return ''
}

# --- 1) emulator up ------------------------------------------------
if (-not (Test-DeviceOnline)) {
    if (-not (Test-Path $emuExe)) { throw "emulator not found at $emuExe" }
    Write-Host "Starting emulator '$avdName' (cold boot takes ~35s)..."
    $log = Join-Path $env:TEMP 'zm5-emulator.log'
    # -scale 2: the AVD's framebuffer is 540x1200 (see docs/SETUP-ANDROID.md 9.6) so
    # software rendering has 4x fewer pixels to rasterise; scaling the *window*
    # back up is a cheap compositor blit, not extra rasterisation.
    Start-Process -FilePath $emuExe `
        -ArgumentList '-avd', $avdName, '-no-snapshot-save', '-no-boot-anim', '-scale', '2' `
        -RedirectStandardOutput $log `
        -RedirectStandardError "$log.err" | Out-Null
    $null = Invoke-Native $adb @('wait-for-device')
} else {
    Write-Host "Emulator already online."
}

Write-Host 'Waiting for boot to complete...'
$ok = $false
foreach ($i in 1..60) {
    $boot = Invoke-Native $adb @('shell', 'getprop', 'sys.boot_completed')
    if ((($boot.Lines -join ' ')).Trim() -eq '1') { $ok = $true; break }
    Start-Sleep -Seconds 5
}
if (-not $ok) {
    Write-Host "Emulator log (last 10 lines of $log.err):"
    Get-Content -LiteralPath "$log.err" -ErrorAction SilentlyContinue |
        Select-Object -Last 10 | ForEach-Object { Write-Host "  $_" }
    throw 'Emulator did not finish booting in time.'
}
Write-Host 'Boot complete.'

# Turn off Android's own window/transition animations. Under software rendering
# every animation frame is CPU-rasterised, so these cost real responsiveness -
# they are the reason taps feel like they take seconds to land.
# Set -KeepAnimations to leave them alone (e.g. when chasing an animation bug).
if (-not $KeepAnimations) {
    $null = Invoke-Native $adb @('shell', 'settings', 'put', 'global', 'window_animation_scale', '0')
    $null = Invoke-Native $adb @('shell', 'settings', 'put', 'global', 'transition_animation_scale', '0')
    $null = Invoke-Native $adb @('shell', 'settings', 'put', 'global', 'animator_duration_scale', '0')
    Write-Host 'Android system animations disabled (pass -KeepAnimations to skip).'
}

# --- 2) install ----------------------------------------------------
# Always reinstall (adb install -r keeps data/signature): deciding from the
# device's lastUpdateTime is unreliable because the emulator clock has no
# network time source and drifts from the host.
Write-Host "Installing $($apk.Name) ($([math]::Round($apk.Length/1MB,1)) MB)..."
$install = Invoke-Native $adb @('install', '-r', $apk.FullName)
$install.Lines | ForEach-Object { Write-Host "  $_" }
if ($install.ExitCode -ne 0) { throw "adb install failed (exit $($install.ExitCode))" }

# --- 3) run --------------------------------------------------------
$start = Invoke-Native $adb @('shell', 'am', 'start', '-n', $activity)
if ($start.ExitCode -ne 0) {
    $start.Lines | ForEach-Object { Write-Host "  $_" }
    throw "adb am start failed (exit $($start.ExitCode))"
}

$appPid = Get-AppPid
Write-Host ''
if ($appPid) {
    Write-Host "Running. App pid = $appPid"
} else {
    Write-Host 'Launch command accepted, but no pid yet - give it a few seconds.'
}
Write-Host "APK: $($apk.FullName)"
