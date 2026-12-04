zm5日常助手 - Android (release) build
=====================================

This folder holds the Android release APK plus a launcher.

  zm5日常助手-release.apk   58MB, release build (Dart AOT, asserts off). Signed with
                    the debug key - see app\android\app\build.gradle.kts -
                    so it side-loads and updates in place without a keystore.
  run.bat           double-click to launch
  run.ps1           launcher logic (start emulator -> install -> run)
  README.txt        this file

Rebuild with:  scripts\build-android.ps1   (from the repo root)

WHAT TO EXPECT
--------------
This app is Windows-first. On Android expect the desktop layout squeezed into
a portrait 1080x2400 screen: panels overflow, text is cramped. That is known
and deferred - see docs/SETUP.md section 9.5.

Speed: the emulator MUST run software rendering. Host-GPU passthrough makes
Flutter render a permanently black screen (confirmed with both the Impeller
and Skia backends), and software rendering is CPU-bound, so the host machine
pegs at 100% CPU while it is up. That is a hardware ceiling (4 cores, 15.8GB
RAM, integrated graphics), not a misconfiguration.

The launcher needs the repo's toolchain\ for the emulator/AVD, so run it in
place rather than copying this folder elsewhere.
