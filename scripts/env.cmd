@echo off
rem zm5 local toolchain environment (current cmd session only)
rem usage (from repo root): call scripts\env.cmd
rem Repo root comes from this file's location; shared root comes from git's
rem common dir (= canonical checkout), so worktrees share the same toolchain.
for %%i in ("%~dp0..") do set ZM5_ROOT=%%~fi
set "COMMON="
for /f "delims=" %%i in ('git -C "%ZM5_ROOT%" rev-parse --path-format=absolute --git-common-dir 2^>nul') do set "COMMON=%%i"
if defined COMMON (
  for %%i in ("%COMMON%\..") do set ZM5_SHARED=%%~fi
) else (
  set ZM5_SHARED=%ZM5_ROOT%
)
set TOOLCHAIN=%ZM5_SHARED%\toolchain
set FLUTTER_ROOT=%TOOLCHAIN%\flutter
set PUB_CACHE=%TOOLCHAIN%\pub-cache
if not exist "%PUB_CACHE%" mkdir "%PUB_CACHE%"
set PATH=%TOOLCHAIN%;%FLUTTER_ROOT%\bin;%PATH%
if exist "%TOOLCHAIN%\env.local.cmd" call "%TOOLCHAIN%\env.local.cmd"
