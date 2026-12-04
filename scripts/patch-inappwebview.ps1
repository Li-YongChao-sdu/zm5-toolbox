# ============================================================
# zm5 安卓依赖补丁：flutter_inappwebview_android 1.1.3 × AGP 9
#
# 病因：该包 build.gradle 用 getDefaultProguardFile('proguard-android.txt')，
#       AGP 9 已移除该 API（官方建议改 proguard-android-optimize.txt）。
#       包 2024-10 后未再发版，无上游修复，只能就地打补丁。
# 影响：不打则 `flutter build apk` 在 :flutter_inappwebview_android 求值阶段必失败。
# 何时需要重跑：`flutter pub get` 升级/重下该包后（pub-cache 里文件被还原）。
# 用法（仓库根）： powershell -ExecutionPolicy Bypass -File scripts\patch-inappwebview.ps1
# 幂等：已打过就跳过，可放心反复执行。
# ============================================================
param([string]$PubCache = $env:PUB_CACHE)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $PubCache) {
    $PubCache = Join-Path $root 'toolchain\pub-cache'
}
$hostDir = Join-Path $PubCache 'hosted\pub.dev'
$hit = Get-ChildItem -Path $hostDir -Directory -Filter 'flutter_inappwebview_android-*' -ErrorAction SilentlyContinue
if (-not $hit) {
    Write-Output '[patch] 未找到 flutter_inappwebview_android（先跑 flutter pub get）'
    exit 0
}
foreach ($dir in $hit) {
    $gradle = Join-Path $dir.FullName 'android\build.gradle'
    if (-not (Test-Path $gradle)) { continue }
    $text = [System.IO.File]::ReadAllText($gradle)
    if ($text -notlike '*proguard-android.txt*') {
        Write-Output "[patch] $($dir.Name) 无需打补丁（已是修复版或已打过）"
        continue
    }
    $new = $text.Replace("getDefaultProguardFile('proguard-android.txt')",
                         "getDefaultProguardFile('proguard-android-optimize.txt')")
    [System.IO.File]::WriteAllText($gradle, $new)
    Write-Output "[patch] 已修补 $($dir.Name)：proguard-android.txt -> proguard-android-optimize.txt"
}
