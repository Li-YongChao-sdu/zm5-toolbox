import 'package:flutter/services.dart';

import 'capability.dart';

/// 安卓「前台服务保活」的**唯一出口**（桌面 / iOS 一律 no-op）。
///
/// ## 为什么需要它
/// 安卓会把退到后台的进程当「缓存进程」冻结（计时器不走、socket 收发停摆），长连接
/// 因此断掉。前台服务（带一条常驻通知）能让进程**不进**那一步 —— 心跳照回、连接不断、
/// 在线时长继续累计（服务端按「你在线多久」计时，断线就停表）。
///
/// 这是平台能力，Dart 侧只能经 MethodChannel 请求；原生实现在
/// `android/app/src/main/kotlin/com/zm5/zm5/OnlineKeepAliveService.kt`。
///
/// 厂商的「后台启动 / 自启动」开关（2026-11-19 用户拍板加引导）：厂商没有公开的
/// 读取接口，**查不到也改不了** —— 只能把用户送到对应设置页（[openAutoStartSettings]）
/// 并给出菜单路径，见 `autostart_guide.dart`。别在任何地方假装"已开启"。
///
/// **不做**的事（用户 2026-10-27 定稿，别再加）：开机自启、iOS 支持、
/// 通知里显示账号数。全部失败一律**静默返回 false**（保活失败不该拖垮登录）。
abstract final class KeepAliveBridge {
  static const MethodChannel _ch = MethodChannel('zm5/keepalive');

  /// 这台机器支持后台保活吗（只有安卓）。
  static bool get supported => PlatformCapability.isAndroid;

  /// 起服务（已经在跑就只是刷新通知）。返回是否真的起来了。
  static Future<bool> start() async {
    if (!supported) return false;
    try {
      return await _ch.invokeMethod<bool>('start') ?? false;
    } on Object {
      // 缺插件（桌面 / 测试环境）或原生抛错都当「没起来」，不影响主流程。
      return false;
    }
  }

  /// 停服务（没有在线账号 / 用户关掉开关 / 退出程序时调）。
  static Future<void> stop() async {
    if (!supported) return;
    try {
      await _ch.invokeMethod<void>('stop');
    } on Object {
      /* 停不掉就算了：进程退出时服务也会跟着没 */
    }
  }

  /// 查**真实**保活状态（只读系统状态，不碰游戏服）。
  ///
  /// `start()` 只代表「请求发出去了」：服务是异步起的，`startForeground` 失败会被
  /// 原生侧记下。查不到（桌面 / 通道异常）返回 `null` —— 调用方别拿它当失败。
  static Future<KeepAliveStatus?> status() async {
    if (!supported) return null;
    try {
      final m = await _ch.invokeMapMethod<Object?, Object?>('status');
      if (m == null) return null;
      return KeepAliveStatus.fromMap(m);
    } on Object {
      return null;
    }
  }

  /// 系统是否已允许本程序在后台联网（= 已加入「电池优化白名单」）。
  ///
  /// 未豁免时，灭屏静止约 30 分钟后系统会掐网络（Doze），**前台服务不豁免** ——
  /// 表现就是「锁屏半小时后掉线」。
  static Future<bool> batteryOptimizationIgnored() async {
    if (!supported) return true;
    try {
      return await _ch.invokeMethod<bool>('batteryIgnored') ?? true;
    } on Object {
      return true; // 查不到就别吓唬用户
    }
  }

  /// 弹系统的「允许后台运行」授权框（用户手动点一次）。
  ///
  /// 系统弹窗是异步的，返回时用户可能还没点 —— 调用方稍后再用
  /// [batteryOptimizationIgnored] 复查。
  static Future<void> requestBatteryExemption() async {
    if (!supported) return;
    try {
      await _ch.invokeMethod<void>('requestBattery');
    } on Object {
      /* 用户拒绝 / 没有该页面：保持现状 */
    }
  }

  /// 要通知权限：没问过就弹系统框；用户选过「不再询问」则打开本应用的通知设置页。
  static Future<void> requestNotifications() async {
    if (!supported) return;
    try {
      await _ch.invokeMethod<void>('requestNotifications');
    } on Object {
      /* 弹不出来就算了 */
    }
  }

  /// 打开本应用的「忽略数据限制」页（后台流量被省流量模式掐掉时用）。
  static Future<void> openBackgroundDataSettings() async {
    if (!supported) return;
    try {
      await _ch.invokeMethod<void>('openBackgroundData');
    } on Object {
      /* 没有该页面就算了 */
    }
  }

  /// 厂商名（原生 `Build.MANUFACTURER`，小写由 Dart 侧归一化）。查不到返回空串。
  static Future<String> manufacturer() async {
    if (!supported) return '';
    try {
      return await _ch.invokeMethod<String>('brand') ?? '';
    } on Object {
      return '';
    }
  }

  /// 打开厂商的「后台启动 / 自启动」页。
  ///
  /// 返回 `startup`（打开了厂商页面）/ `details`（没有直达页，退到应用详情页）/
  /// `failed`。**不返回值也无法说明用户开没开** —— 厂商没有读取接口。
  static Future<String> openAutoStartSettings() async {
    if (!supported) return 'failed';
    try {
      return await _ch.invokeMethod<String>('openAutoStart') ?? 'failed';
    } on Object {
      return 'failed';
    }
  }
}

/// 一次保活自检的快照（`KeepAliveBridge.status()` 的返回）。
///
/// 全是**系统状态**（服务在不在前台、两把锁、三项权限、当前网络），不包含任何
/// 游戏服数据，也不改变任何东西。
class KeepAliveStatus {
  const KeepAliveStatus({
    required this.running,
    required this.wakeLock,
    required this.wifiLock,
    required this.notifications,
    required this.batteryIgnored,
    required this.dataRestricted,
    required this.backgroundRestricted,
    required this.network,
    this.startError,
  });

  /// 前台服务真的挂上前台通知了吗（`startForeground` 成功才算）。
  final bool running;

  /// CPU 唤醒锁（防灭屏后 CPU 睡眠）。
  final bool wakeLock;

  /// 无线锁（防 Wi-Fi 射频休眠）。
  final bool wifiLock;

  /// 通知权限 + 通知总开关。
  final bool notifications;

  /// 已加入电池优化白名单。
  final bool batteryIgnored;

  /// 被省流量 / 后台流量限制。
  final bool dataRestricted;

  /// 应用信息里勾了「限制后台运行」。
  final bool backgroundRestricted;

  /// `wifi` / `cell` / `ethernet` / `vpn` / `none` / `other` / `unknown`。
  final String network;

  /// 最近一次 `startForeground` 失败原因（成功为 null）。
  final String? startError;

  factory KeepAliveStatus.fromMap(Map<Object?, Object?> m) => KeepAliveStatus(
        running: m['running'] == true,
        wakeLock: m['wakeLock'] == true,
        wifiLock: m['wifiLock'] == true,
        notifications: m['notifications'] == true,
        batteryIgnored: m['batteryIgnored'] == true,
        dataRestricted: m['dataRestricted'] == true,
        backgroundRestricted: m['backgroundRestricted'] == true,
        network: '${m['network'] ?? 'unknown'}',
        startError: m['startError'] as String?,
      );

  /// 需要处理的问题（人话，按设置页顺序）。空 = 都正常。
  List<String> get issues => <String>[
        if (!notifications) '通知未允许（保活提示不显示）',
        if (!batteryIgnored) '未加入电池优化白名单（灭屏久了可能掐网）',
        if (dataRestricted) '后台流量被系统限制',
        if (backgroundRestricted) '被系统限制后台运行',
      ];

  /// 完整技术快照（只进 debug 日志，方便下次定位）。
  String snapshot() =>
      'running=$running wakeLock=$wakeLock wifiLock=$wifiLock '
      'notifications=$notifications batteryIgnored=$batteryIgnored '
      'dataRestricted=$dataRestricted backgroundRestricted=$backgroundRestricted '
      'network=$network${startError == null ? '' : ' startError=$startError'}';
}
