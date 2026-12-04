import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../gameinfo/repo_root.dart';

/// 安卓清单的 `INTERNET` 权限必须由 **main** 清单声明。
///
/// 2026-10-12 真机实测：release 包装上真机后所有网络请求都失败 ——
///   `SocketException: Failed host lookup: 'cz.4399.com' (OS Error: No address
///    associated with hostname, errno = 7)`
/// 版本数据、登录全部拿不到，界面只剩本地基线数据（右下角仍显示 V47.5）。
///
/// 根因是 Flutter 官方模板的一个坑：`src/debug/AndroidManifest.xml` 和
/// `src/profile/AndroidManifest.xml` 都写着「开发期要 INTERNET（好让
/// Flutter 工具连上应用做断点/热重载）」，于是 **debug 包有网络权限、release
/// 包没有**——只有 `src/main` 的清单会进 release，而它默认什么都不声明。
/// 在模拟器上被误判成「模拟器没网」，直到真机复现才定位到。
///
/// 所以这里锁定：main 清单必须自己声明 INTERNET，不依赖 debug/profile 兜底。
void main() {
  test('main AndroidManifest 必须声明 INTERNET 权限（否则 release 包断网）', () {
    final manifest =
        File(p.join(repoRoot().path, 'app', 'android', 'app', 'src', 'main',
            'AndroidManifest.xml'));
    if (!manifest.existsSync()) {
      // 非本机/非完整检出：没有可验的清单，跳过而非误报。
      return;
    }
    final xml = manifest.readAsStringSync();
    expect(
      RegExp(r'''<uses-permission\s+android:name\s*=\s*["']android\.permission\.INTERNET["']\s*/>''')
          .hasMatch(xml),
      isTrue,
      reason: 'src/main/AndroidManifest.xml 没声明 android.permission.INTERNET。'
          'Flutter 的 debug/profile 清单会替开发包注入它，但 release 只合并 '
          'src/main，于是 release 包完全没有网络权限，一切请求都变成 '
          '"Failed host lookup ... No address associated with hostname"。',
    );
  });

  /// 文案之外的第二道锁：**后台保活**靠前台服务，权限 / 服务声明缺一条，
  /// 运行时就是「登录正常、切后台必掉」，而且日志里只会看到"连接断开"，很难追。
  test('main AndroidManifest 必须声明后台保活的前台服务（缺了切后台必掉线）', () {
    final manifest = File(p.join(repoRoot().path, 'app', 'android', 'app', 'src',
        'main', 'AndroidManifest.xml'));
    if (!manifest.existsSync()) return;
    final xml = manifest.readAsStringSync();

    for (final perm in <String>[
      'android.permission.FOREGROUND_SERVICE',
      // Android 14+ 前台服务必须声明类型；specialUse 是绕开 dataSync「24h 内 6h」
      // 上限的那个类型（见 OnlineKeepAliveService.kt 的注释）。
      'android.permission.FOREGROUND_SERVICE_SPECIAL_USE',
      'android.permission.POST_NOTIFICATIONS',
      // 前台服务挡不住 CPU 睡眠：没有它，灭屏后心跳定时器不走，连接照样断。
      'android.permission.WAKE_LOCK',
      // 同一权限也覆盖 WifiLock：CPU 醒着但 Wi-Fi 射频睡了，包一样收不到。
      'android.permission.ACCESS_NETWORK_STATE',
    ]) {
      expect(
        RegExp('<uses-permission\\s+android:name\\s*=\\s*["\']'
                '${RegExp.escape(perm)}["\']\\s*/>')
            .hasMatch(xml),
        isTrue,
        reason: 'src/main/AndroidManifest.xml 缺少 $perm',
      );
    }
    expect(
      RegExp(r'<service\s+[^>]*android:name="\.OnlineKeepAliveService"[^>]*>')
          .hasMatch(xml),
      isTrue,
      reason: '没有注册 OnlineKeepAliveService：起服务会抛，保活静默失效',
    );
    expect(
      RegExp(r'android:foregroundServiceType="specialUse"').hasMatch(xml),
      isTrue,
      reason: '前台服务类型必须是 specialUse（dataSync 在 Android 15+ 有 6 小时上限）',
    );
  });

  /// 「后台启动」直达页靠厂商包名跳转：Android 11+ 没声明 `<queries>` 就看不到
  /// 这些包，openAutoStart 会全部判不存在、只能退到应用详情页。
  test('main AndroidManifest 必须声明厂商设置页的 <queries> 包名', () {
    final manifest = File(p.join(repoRoot().path, 'app', 'android', 'app', 'src',
        'main', 'AndroidManifest.xml'));
    if (!manifest.existsSync()) return;
    final xml = manifest.readAsStringSync();

    for (final pkg in <String>[
      'com.hihonor.systemmanager',
      'com.huawei.systemmanager',
      'com.miui.securitycenter',
      'com.coloros.safecenter',
      'com.vivo.permissionmanager',
      'com.samsung.android.lool',
    ]) {
      expect(
        RegExp('<package\\s+android:name\\s*=\\s*["\']'
                '${RegExp.escape(pkg)}["\']\\s*/>')
            .hasMatch(xml),
        isTrue,
        reason: 'src/main/AndroidManifest.xml 的 <queries> 缺少 $pkg：'
            'Android 11+ 看不到该包，「去开启后台启动」会直接降级到应用详情页',
      );
    }
  });
}
