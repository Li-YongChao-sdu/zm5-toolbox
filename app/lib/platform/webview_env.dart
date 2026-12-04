/// 浏览器内核登录共用的 **WebView2 环境**（单例）。
///
/// **为什么要显式指定用户数据目录**：不指定时 WebView2 用官方默认位置
/// `<exe 所在目录>\<exe 名>.WebView2`（见 `WebViewEnvironmentSettings.userDataFolder`
/// 文档）。exe 旁边是**构建产物区** —— `scripts/build.ps1` 每次重建都会
/// 「删掉 `dist\` 里除 `data\` 以外的全部」，于是每次重新打包都把登录态
/// （Cookie 等）一起删掉。钉到 `<data>/webview2/` 才跟着用户数据走（DEV.md §24）。
///
/// **为什么全局只建一个**：官方规则「一个用户数据目录同时只能有一个
/// WebView2 会话」—— 隐身登录页（`silent_login.dart`）与可见登录浏览器
/// （`login_browser_page.dart`）各建各的会互相抢（后建的直接失败）。
/// 两者本来就被 `LoginBrowser` 的串行队列隔开，不会同时跑。
library;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as p;

import '../core/logger.dart';

class LoginWebViewEnv {
  LoginWebViewEnv._();

  static WebViewEnvironment? _env;
  static String? _dir;

  /// `<data>/webview2`（纯函数，单独可测）。
  static String userDataDirOf(String dataDir) => p.join(dataDir, 'webview2');

  /// 取（或首次创建）共用环境。
  ///
  /// 失败返回 `null` —— 调用方按「浏览器登录不可用」处理，走 HTTP ptlogin
  /// 兜底（`LoginFlow` 已有这条退路），**绝不因此阻断登录**。
  static Future<WebViewEnvironment?> ensure(String dataDir, {Logger? log}) async {
    final env = _env;
    if (env != null && _dir == dataDir) return env;
    try {
      final created = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(
          userDataFolder: p.absolute(userDataDirOf(dataDir)),
        ),
      );
      _env = created;
      _dir = dataDir;
          return created;
    } on Object catch (e) {
      log?.debug('login', 'WebView2 环境创建失败 → 浏览器登录不可用：$e');
      return null;
    }
  }

  /// 与环境配套的 cookie 读写器。
  ///
  /// **Windows 上必须传环境**：不传时 `CookieManager` 会走「默认环境」
  /// （官方默认用户数据目录，见插件 `cookie_manager.cpp` 的
  /// `createOrGetDefaultWebViewEnvironment`）—— 那跟我们钉到 `<data>/webview2`
  /// 的 webview **不是同一个 cookie 库**，轮询 `Pauth` 永远读不到，
  /// 隐身登录会白白等到超时才回退 HTTP。
  ///
  /// [env] 为 null（拿不到 `<data>`，用引擎默认位置）时保持原行为。
  static CookieManager cookieManager(WebViewEnvironment? env) =>
      env == null ? CookieManager() : CookieManager.instance(webViewEnvironment: env);
}
