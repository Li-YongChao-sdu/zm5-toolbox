# ============================================================
# zm5 - Android release build -> dist\android\
#
# Usage (from repo root):
#   scripts\build-android.ps1
#
# Produces a self-contained folder:
#   dist\android\
#     <product>-release.apk  the release APK (54MB, signed with the debug key -
#                       see android\app\build.gradle.kts, so `flutter run
#                       --release` and side-loading both work). <product> is
#                       read from AndroidManifest.xml (android:label), so the
#                       on-disk name follows the app name automatically.
#     run.bat           double-click launcher
#     run.ps1           launcher logic (start emulator -> install -> run)
#     README.txt        what this folder is
#
# Why a separate folder instead of reusing scripts\build.ps1: dist\ holds one
# folder per platform. build.ps1 only ever touches dist\windows\ (wiping its
# artifacts but keeping data\), this script only ever touches dist\android\.
# Neither can delete or overwrite the other's output.
#
# ASCII-only on purpose: PowerShell 5.1 mis-decodes UTF-8 without BOM.
# ============================================================
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$envFile = Join-Path $root 'scripts\env.ps1'
if (-not (Test-Path $envFile)) {
    throw "Missing $envFile - rebuild it first (see docs/SETUP.md)."
}
. $envFile

$app = Join-Path $root 'app'
$apkSrc = Join-Path $app 'build\app\outputs\flutter-apk\app-release.apk'
$dst = Join-Path $root 'dist\android'
$templates = Join-Path $PSScriptRoot 'android-dist'

Push-Location $app
try {
    # --no-tree-shake-icons mirrors scripts\build.ps1: incremental builds can
    # publish a stale icon-font subset that renders blank.
    #
    # Dropping to 'Continue' for the same reason as build.ps1: Gradle/javac
    # write warnings to stderr, and stderr + 'Stop' aborts the script before
    # it can copy the APK out.
    $prevEap = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        flutter build apk --release --no-tree-shake-icons
        if ($LASTEXITCODE -ne 0) { throw "flutter build apk failed (exit $LASTEXITCODE)" }
    } finally {
        $ErrorActionPreference = $prevEap
    }
} finally {
    Pop-Location
}

if (-not (Test-Path $apkSrc)) { throw "Expected APK missing: $apkSrc" }

# Rebuild dist\android from scratch - it is 100% generated, nothing to keep.
New-Item -ItemType Directory -Force -Path $dst | Out-Null
Get-ChildItem -LiteralPath $dst -Force | ForEach-Object {
    Remove-Item -LiteralPath $_.FullName -Recurse -Force
}

# Name the APK after the app label so it cannot drift from the product name
# again. Read the manifest as UTF-8; this script itself stays ASCII-only.
$manifest = Join-Path $root 'app\android\app\src\main\AndroidManifest.xml'
$product = 'zm5'
if (Test-Path $manifest) {
    $manifestText = Get-Content -LiteralPath $manifest -Raw -Encoding UTF8
    if ($manifestText -match 'android:label\s*=\s*"([^"]+)"') {
        $product = $Matches[1]
    }
}
$apkName = "$product-release.apk"

Copy-Item -LiteralPath $apkSrc -Destination (Join-Path $dst $apkName)
foreach ($f in @('run.bat', 'run.ps1', 'README.txt')) {
    $src = Join-Path $templates $f
    if (-not (Test-Path $src)) { throw "Missing launcher template: $src" }
    Copy-Item -LiteralPath $src -Destination $dst
}

$apk = Get-Item (Join-Path $dst $apkName)
Write-Host ''
Write-Host "Build OK. Output dir: $dst"
Write-Host "APK              : $($apk.FullName) ($([math]::Round($apk.Length/1MB,1)) MB)"
Write-Host 'Launcher         : run.bat  (double-click, or run.ps1)'
