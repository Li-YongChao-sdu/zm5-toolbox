import 'dart:async';

import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/captcha_code.dart' show normalizeCaptchaCode;
import '../core/logger.dart' show Logger;
import '../core/login_constants.dart' show ptloginFrameUrl;
import 'capability.dart';
import 'captcha_ocr.dart';
import 'captcha_solver.dart';
import 'login_browser.dart'
    show
        LoginBrowser,
        LoginComponentUnsupported,
        LoginDriver,
        LoginDriverHost,
        LoginRecipe,
        SilentLoginResult,
        SilentLoginStatus,
        browserCaptchaImageDataScript,
        browserCaptchaInfoScript,
        browserFillCaptchaScript,
        browserFillIfEmptyScript,
        browserRefreshCaptchaScript,
        browserSubmitScript,
        captchaIdFromSrc,
        decodeImageDataUrl,
        parseCaptchaDomInfo,
        probeLoginCookies,
        silentPageOutcome;
import 'webview_env.dart';

/// **隐身 WebView 登录**：真浏览器内核、无任何可见窗口。
///
/// 与可见登录页（`ui/pages/login_browser_page.dart`）走**同一份配方**
/// （[LoginRecipe] + [LoginDriver]）—— 同一个 `ptloginFrameUrl`、同一份填表/提交
/// 脚本、同一套 cookie 轮询与重试/超时；区别只有两处：**没有 UI**（原生端
/// `HeadlessInAppWebView` 创建的窗口本来就不带 `WS_VISIBLE` 且 `ShowWindow(SW_HIDE)`，
/// 用户永远看不到它）与**超时更短**（[LoginRecipe.silent] 60 秒，理由见该常量注释）。
///
/// 结局语义（交给 `LoginFlow` 分派）：
/// * 拿到 `Pauth` → [SilentLoginResult.success]；
/// * 页面报「请稍后再试」→ [SilentLoginResult.rateLimited]（别换 HTTP 撞冷却）；
/// * 页面要验证码 / 滑块 → [SilentLoginResult.needsVerification]（无窗口没人能输，
///   转可见窗口承接）；
/// * 密码错误等人机可判定的失败 → [SilentLoginResult.failed]（不换通道）；
/// * 运行时缺失 / 页面没起来 / 超时 / 插件异常 → [SilentLoginResult.unavailable]
///   （技术性失败，调用方回退 HTTP ptlogin）。
Future<SilentLoginResult> silentWebViewLogin(
  String username,
  String password, {
  String? dataDir,
  Logger? log,
}) =>
    _SilentLogin(username, password, dataDir, log).run();

/// 隐身登录侧对 [LoginDriverHost] 的实现：无 UI，全部结局直接收兵。
class _SilentLogin implements LoginDriverHost {
  _SilentLogin(this.username, this.password, this.dataDir, this.log);

  final String username;
  final String password;

  /// `<data>` 目录（null = 拿不到 → 用引擎默认用户数据位置，仅测试用）。
  final String? dataDir;

  @override
  final Logger? log;

  /// 与本次 webview 同环境的 cookie 读写器（[run] 里按环境换掉默认值）。
  CookieManager _cookie = CookieManager();

  HeadlessInAppWebView? _web;

  /// WebView 控制器（`onWebViewCreated` 给到；填表 / 轮询都经它）。
  InAppWebViewController? _controller;

  late LoginDriver _driver;

  Completer<SilentLoginResult>? _done;
  bool _closed = false;

  /// 自动过验证码：尝试次数 / 正在解 / 上次提交时间（防同一页连刷）。
  int _captchaTries = 0;
  bool _solvingCaptcha = false;
  DateTime? _lastCaptchaSubmit;
  String? _captchaCode;

  // ------------------------------------------------------------------
  // LoginDriverHost：驱动 ↔ 平台/UI 的接线
  // ------------------------------------------------------------------

  @override
  String get label => '隐身登录';

  @override
  bool get alive => !_closed;

  @override
  bool get webReady => _controller != null;

  @override
  bool get retryFillOnFailure => true;

  @override
  Future<String?> evalScript(String script) async {
    try {
      return await _controller!.evaluateJavascript(source: script);
    } on MissingPluginException {
      throw const LoginComponentUnsupported();
    }
  }

  @override
  Future<Map<String, String>> readCookies() async {
    try {
      return await probeLoginCookies((url) async {
        final list = await _cookie.getCookies(url: WebUri(url));
        return list.map((c) => (c.name, c.value));
      });
    } on MissingPluginException {
      throw const LoginComponentUnsupported();
    }
  }

  @override
  void onCookies(Map<String, String> jar) {
    log?.debug('login', '隐身登录成功，拿到 cookie：${jar.keys.join('+')}');
    _finish(SilentLoginResult.success(
      jar,
      captchaCode: _captchaCode,
      captchaAttempts: _captchaTries,
    ));
  }

  @override
  void onFillResult(String? filled) {
    if (filled == 'filled') log?.debug('login', '隐身登录页填入账号：$filled');
  }

  @override
  void onFillFailed(String? filled) {
    log?.debug('login', '隐身登录页没有正常填入表单（$filled）→ 回退 HTTP');
    _finish(const SilentLoginResult.unavailable());
  }

  @override
  void onSubmitOk(String? r) {
    log?.debug('login', '隐身登录页提交：$r');
  }

  @override
  void onSubmitScriptExhausted() {
    log?.debug('login', '隐身登录页脚本未就绪 → 回退 HTTP');
    _finish(const SilentLoginResult.unavailable());
  }

  @override
  void onSubmitNoSubmit() {
    log?.debug('login', '隐身登录页找不到提交按钮 → 回退 HTTP');
    _finish(const SilentLoginResult.unavailable());
  }

  @override
  void onPageText(String rawBody) {
    final text = rawBody.trim();
    if (text.isEmpty) return;
    final outcome = silentPageOutcome(text);
    if (outcome == null) return;
    if (outcome.status == SilentLoginStatus.needsVerification) {
      // 先自己识别；认不出来（或没有识别器）才转可见窗口。
      if (_captchaTries < 3) {
        unawaited(_trySolveCaptcha());
        return;
      }
      log?.debug('login', '隐身登录验证码自动识别已试 3 次 → 转可见窗口');
    }
    log?.debug('login', '隐身登录结局 ${outcome.status.name}：${outcome.detail}');
    _finish(outcome);
  }

  /// 在无窗口的 WebView 里读图 → 识别 → 填 → 提交。
  Future<void> _trySolveCaptcha() async {
    if (_closed || _solvingCaptcha) return;
    final last = _lastCaptchaSubmit;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 2)) {
      return;
    }
    _solvingCaptcha = true;
    try {
      await CaptchaOcr.ensureRegistered(log: log);
      if (!CaptchaSolver.available) {
        _finishNeedsVerification();
        return;
      }
      final info =
          parseCaptchaDomInfo(await evalScript(browserCaptchaInfoScript()));
      if (info == null || !info.present) {
        _finishNeedsVerification();
        return;
      }
      var bytes = decodeImageDataUrl(
          await evalScript(browserCaptchaImageDataScript()));
      for (var i = 0; (bytes == null || bytes.isEmpty) && i < 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        bytes = decodeImageDataUrl(
            await evalScript(browserCaptchaImageDataScript()));
      }
      if (bytes == null || bytes.isEmpty) {
        _finishNeedsVerification();
        return;
      }
      final raw = await CaptchaSolver.solve(bytes);
      final code = raw == null ? null : normalizeCaptchaCode(raw);
      if (code == null) {
        _captchaTries++;
        log?.debug('login', '隐身登录验证码识别失败（第 $_captchaTries 次）');
        if (_captchaTries >= 3) {
          _finishNeedsVerification();
          return;
        }
        final id = info.sessionId.isNotEmpty
            ? info.sessionId
            : captchaIdFromSrc(info.src);
        await evalScript(browserRefreshCaptchaScript(id));
        return;
      }
      await evalScript(browserFillIfEmptyScript(username, password));
      await evalScript(browserFillCaptchaScript(code));
      final r = await evalScript(browserSubmitScript());
      _captchaCode = code;
      _captchaTries++;
      _lastCaptchaSubmit = DateTime.now();
      log?.debug('login', '隐身登录已填验证码（第 $_captchaTries 次）→ $r');
    } on Object catch (e) {
      _captchaTries++;
      log?.debug('login', '隐身登录自动过验证码失败（第 $_captchaTries 次）：$e');
      if (_captchaTries >= 3) _finishNeedsVerification();
    } finally {
      _solvingCaptcha = false;
    }
  }

  void _finishNeedsVerification() {
    if (_closed) return;
    log?.debug('login', '隐身登录验证码未自动通过 → 转可见窗口');
    _finish(const SilentLoginResult.needsVerification());
  }

  @override
  void onUnavailable() {
    log?.debug('login', '隐身登录组件不支持 cookie/JS → 回退 HTTP');
    _finish(const SilentLoginResult.unavailable());
  }

  @override
  void onTimeout() {
    log?.debug('login', '隐身登录超时（${_driver.recipe.deadline}）→ 回退 HTTP');
    _finish(const SilentLoginResult.unavailable());
  }

  // ------------------------------------------------------------------
  // 生命周期
  // ------------------------------------------------------------------

  Future<SilentLoginResult> run() async {
    _driver = LoginDriver(
      host: this,
      recipe: LoginRecipe.silent,
      username: username,
      password: password,
    );
    if (!PlatformCapability.canBrowserLogin) {
      return const SilentLoginResult.unavailable();
    }
    if (!LoginBrowser.runtimePresent) {
      log?.debug('login', '隐身登录：WebView2 运行时缺失 → 回退 HTTP');
      return const SilentLoginResult.unavailable();
    }
    _done = Completer<SilentLoginResult>();
    // 用户数据目录钉在 <data>/webview2：WebView2 默认位置在 exe 旁，
    // 每次重新打包都会被 build.ps1 删掉（连登录态一起）。
    WebViewEnvironment? env;
    final dir = dataDir;
    if (dir != null) {
      env = await LoginWebViewEnv.ensure(dir, log: log);
      if (env == null) {
        log?.debug('login', '隐身登录：WebView2 环境起不来 → 回退 HTTP');
        return const SilentLoginResult.unavailable();
      }
      // cookie 必须同一个环境读写，否则读的是另一份 cookie 库。
      _cookie = LoginWebViewEnv.cookieManager(env);
    }
    try {
      _web = HeadlessInAppWebView(
        webViewEnvironment: env,
        initialUrlRequest: URLRequest(url: WebUri(ptloginFrameUrl)),
        initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
        onWebViewCreated: _onCreated,
        onLoadStop: _onLoadStop,
      );
      await _web!.run();
      _driver.startTimers();
      return await _done!.future;
    } on MissingPluginException catch (e) {
      log?.debug('login', '隐身登录组件不支持 → 回退 HTTP：$e');
      return const SilentLoginResult.unavailable();
    } on Object catch (e) {
      log?.debug('login', '隐身登录起不来 → 回退 HTTP：$e');
      return const SilentLoginResult.unavailable();
    } finally {
      _driver.cancelTimers();
      final web = _web;
      _web = null;
      if (web != null) {
        try {
          await web.dispose();
        } on Object {
          /* dispose 失败不影响结局 */
        }
      }
    }
  }

  void _finish(SilentLoginResult result) {
    if (_closed) return;
    _closed = true;
    _done?.complete(result);
  }

  /// 清残留 cookie 的 Future：`_onCreated` 里启动、`_onLoadStop` 里**等它完成**
  /// 再去填表 —— 否则清理还没结束就可能读到上一轮残留的 `Pauth`「假成功」。
  late final Future<void> _cleared = _clearCookies();

  Future<void> _clearCookies() async {
    // 清掉残留的 4399 cookie：过期的 Pauth 会让轮询“假成功”。
    try {
      await _cookie.deleteAllCookies();
    } on Object catch (e) {
      log?.debug('login', '清理旧 cookie 失败（不阻断）：$e');
    }
  }

  void _onCreated(InAppWebViewController web) {
    _controller = web;
    unawaited(_cleared); // 尽早开始清
  }

  void _onLoadStop(InAppWebViewController web, WebUri? url) {
    if (_closed) return;
    log?.debug('login', '隐身登录页加载完成：$url');
    if (!_driver.markLoadedOnce()) return;
    unawaited(_cleared.then((_) => _driver.fillAndSubmit(first: true)));
  }
}
