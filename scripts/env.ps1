# ============================================================
# zm5 local toolchain environment (current session only)
#
# Usage (PowerShell, from repo root):  . .\scripts\env.ps1
# Usage (cmd,        from repo root):  call scripts\env.cmd
#
# Repo root is derived from this file's own location (scripts\env.ps1 -> ..).
#
# Shared root (where the heavy toolchain + regenerable domain data live):
#   1. $env:ZM5_SHARED when already set, else
#   2. the parent of git's common dir (= the canonical checkout), else
#   3. the repo root itself.
# So every parallel workspace (git worktree) shares the SAME toolchain
# instead of copying it.
#
# ASCII-only on purpose: PowerShell 5.1 mis-decodes UTF-8 without BOM.
# ============================================================
$env:ZM5_ROOT = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

if (-not $env:ZM5_SHARED) {
    $commonDir = $null
    try { $commonDir = (& git -C $env:ZM5_ROOT rev-parse --path-format=absolute --git-common-dir 2>$null) } catch {}
    if ($commonDir -and (Test-Path $commonDir)) {
        $env:ZM5_SHARED = (Resolve-Path (Join-Path $commonDir '..')).Path
    } else {
        $env:ZM5_SHARED = $env:ZM5_ROOT
    }
}

$env:TOOLCHAIN    = Join-Path $env:ZM5_SHARED 'toolchain'
$env:FLUTTER_ROOT = Join-Path $env:TOOLCHAIN 'flutter'
$env:PUB_CACHE    = Join-Path $env:TOOLCHAIN 'pub-cache'
# toolchain\ root goes on PATH: nuget.exe (needed by flutter_inappwebview_windows).
$env:PATH = $env:TOOLCHAIN + ';' + (Join-Path $env:FLUTTER_ROOT 'bin') + ';' + $env:PATH
New-Item -ItemType Directory -Force -Path $env:PUB_CACHE | Out-Null

# Machine-specific bits (e.g. Python's install dir) live in an untracked file.
$local = Join-Path $env:TOOLCHAIN 'env.local.ps1'
if (Test-Path $local) { . $local }

# -- Android toolchain (optional: skipped entirely when the dirs are absent) --
# jdk17       = full JDK (AGP needs javac)
# android-sdk = platform-tools(adb) / platforms / build-tools, all project-local
# gradle-home = GRADLE_USER_HOME: Gradle caches stay out of C:\Users
$jdkHome     = Join-Path $env:TOOLCHAIN 'jdk17'
$androidHome = Join-Path $env:TOOLCHAIN 'android-sdk'
if (Test-Path $jdkHome) {
    $env:JAVA_HOME = $jdkHome
    $env:PATH = (Join-Path $jdkHome 'bin') + ';' + $env:PATH
}
if (Test-Path $androidHome) {
    $env:ANDROID_HOME     = $androidHome
    $env:ANDROID_SDK_ROOT = $androidHome
    $env:GRADLE_USER_HOME = Join-Path $env:TOOLCHAIN 'gradle-home'
    New-Item -ItemType Directory -Force -Path $env:GRADLE_USER_HOME | Out-Null
    foreach ($p in @((Join-Path $androidHome 'platform-tools'), (Join-Path $androidHome 'cmdline-tools\latest\bin'), (Join-Path $androidHome 'emulator'))) {
        if (Test-Path $p) { $env:PATH = $p + ';' + $env:PATH }
    }
    # Android "user state" stays project-local (adb keys / debug keystore / AVD data).
    # Both the new and old variable names point at the same physical dir.
    $androidUserHome = Join-Path $env:TOOLCHAIN 'android-home\.android'
    $env:ANDROID_SDK_HOME      = Join-Path $env:TOOLCHAIN 'android-home'
    $env:ANDROID_USER_HOME     = $androidUserHome
    $env:ANDROID_EMULATOR_HOME = $androidUserHome
    $env:ANDROID_AVD_HOME      = Join-Path $androidUserHome 'avd'
    New-Item -ItemType Directory -Force -Path $env:ANDROID_AVD_HOME | Out-Null
}
