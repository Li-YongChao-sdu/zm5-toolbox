/// 程序版本号（**zm5日常助手自身**的版本，不是游戏配置版本）。
///
/// 单一来源是 `pubspec.yaml` 的 `version:`（构建/打包读它）—— 改版本时这里
/// 一起改，`test/core/app_version_test.dart` 守着两边一致。
///
/// 想显示**游戏配置版本**用 `GameInfoService.displayVersion`（状态栏已不显示，
/// 见设置页「配置更新」）。
library;

/// 当前程序版本，形如 `1.2.0`（不含 `+build`）。
const String kAppVersion = '1.100.3';
