import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/captcha_code.dart' show normalizeCaptchaCode;
import '../../core/logger.dart' show Logger;
import '../../core/login_constants.dart' show ptloginFrameUrl;
import '../../core/login_error.dart' show LoginException;
import '../../platform/capability.dart';
import '../../platform/captcha_ocr.dart';
import '../../platform/captcha_solver.dart';
import '../../platform/login_browser.dart';
import '../../platform/open.dart' show openUrl;
import '../../platform/webview_env.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets/dialogs.dart' show sanitizeForUi;
import '../widgets/zm5_button.dart';
import '../widgets/zm5_icon_button.dart';

/// 浏览器内核登录（Windows WebView2）的 UI 入口。
///
/// 返回：
/// * `LoginWindowResult`：cookie（出现 `Pauth` 即算成功）+ 验证码信息；
/// * `null`：走纯 HTTP ptlogin 兜底（组件缺失且用户同意 / 窗口起不来）；
/// * 抛 [LoginException]：用户取消或超时——**不兜底**（P1：不重试）。
Future<LoginWindowResult?> showLoginBrowserPage({
  required String username,
  required String password,
  String? dataDir,
  Logger? log,
}) async {
  final nav = rootNavKey.currentState;
  if (nav == null || !PlatformCapability.canBrowserLogin) return null;
  if (!LoginBrowser.runtimePresent) {
    log?.debug('login', 'WebView2 运行时缺失 → 引导安装或走 HTTP 兜底');
    await showDialog<void>(
      context: nav.context,
      builder: (c) => AlertDialog(
        title: const Text('需要登录组件'),
        content: const Text(
            '浏览器内核登录需要 Microsoft WebView2 运行时（系统级组件，装一次即可）。\n\n'
            '·「去下载安装」：打开微软官方页面，装完后再点一次「登录」。\n'
            '·「用普通方式登录」：走原来的 HTTP 登录（可能再次遇到限流）。'),
        actions: [
          Zm5Button(
            label: '用普通方式登录',
            kind: Zm5ButtonKind.ghost,
            onPressed: () => Navigator.pop(c),
          ),
          Zm5Button(
            label: '去下载安装',
            kind: Zm5ButtonKind.primary,
            onPressed: () {
              openUrl(LoginBrowser.runtimeDownloadUrl);
              Navigator.pop(c);
            },
          ),
        ],
      ),
    );
    return null;
  }
  Object? end;
  // 用户数据目录钉在 <data>/webview2（不能用 WebView2 默认位置：那在 exe 旁、
  // 每次重新打包都会被删）。起不来 = 浏览器登录不可用 → 走 HTTP 登录。
  WebViewEnvironment? webViewEnv;
  if (dataDir != null) {
    webViewEnv = await LoginWebViewEnv.ensure(dataDir, log: log);
    if (webViewEnv == null) {
      log?.debug('login', 'WebView2 环境起不来 → 走 HTTP 登录');
      return null;
    }
  }
  // 与上一次账密尝试至少隔 [loginAttemptGap]（4399 的冷却只有秒级）：否则隐身登录
  // 刚撞完，窗口里第一次自动提交必然被拒 → 跳到只有一行「请稍后再试~」的空白页
  //（WebView2 跨文档导航先画黑 = 用户看到的黑屏）。
  await LoginAttemptPacer.instance.wait();
  try {
    end = await nav.push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => _BrowserLoginPage(
          username: username,
          password: password,
          webViewEnv: webViewEnv,
          log: log,
        ),
      ),
    );
  } on Object catch (e) {
    log?.error('login', '登录窗口起不来，回退 HTTP 登录：$e');
    return null;
  }
  if (end is LoginWindowResult) return end;
  if (end == const _UseHttp()) return null;
  if (end is LoginException) throw end;
  throw const LoginException('登录未完成：窗口已关闭');
}

/// 页面里明确表示「走 HTTP 兜底」的返回标记。
class _UseHttp {
  const _UseHttp();
}

class _BrowserLoginPage extends StatefulWidget {
  const _BrowserLoginPage({
    required this.username,
    required this.password,
    this.webViewEnv,
    this.log,
  });

  final String username;
  final String password;

  /// 共用 WebView2 环境（null = 不指定用户数据目录，用引擎默认位置；
  /// 只有拿不到 `<data>` 时才会这样，见 [showLoginBrowserPage]）。
  final WebViewEnvironment? webViewEnv;

  final Logger? log;

  @override
  State<_BrowserLoginPage> createState() => _BrowserLoginState();
}

class _BrowserLoginState extends State<_BrowserLoginPage>
    implements LoginDriverHost {
  InAppWebViewController? _web;

  /// 本页与隐身登录共用的**同一份配方**（[LoginRecipe] + [LoginDriver]）；
  /// 本页是可见窗口，超时取 [LoginRecipe.visible]（2 分钟）。
  late final LoginDriver _driver;

  bool _closed = false;
  String _banner = '';
  bool _bannerWarn = false;
  String _status = '正在打开 4399 登录页…';
  String _lastText = '';

  /// 本页当前停在「请稍后再试」页上（决定超时文案，也防止重复调度自动重试）。
  bool _rateLimited = false;

  /// 已自动重试次数（用户手动 ↻ 会清零）。
  int _autoRetries = 0;

  /// 自动重试的等待定时器。
  Timer? _retryTimer;

  /// 本页已做过「验证页补填 + 暂停超时」（每次导航重置）。
  bool _verificationHandled = false;

  /// 自动过验证码：尝试次数 / 正在解 / 上次提交时间（防同一页连刷）。
  int _captchaTries = 0;
  bool _solvingCaptcha = false;
  DateTime? _lastCaptchaSubmit;
  String? _captchaCode;
  bool _captchaAuto = true;

  /// 页面是否还在加载（加载中盖一层遮罩，避免露出 WebView2 的黑底）。
  bool _loading = true;

  /// 必须与 [InAppWebView] 用同一个 WebView2 环境，否则读的是另一份 cookie 库
  ///（见 [LoginWebViewEnv.cookieManager]）。
  CookieManager get _cookies =>
      LoginWebViewEnv.cookieManager(widget.webViewEnv);

  // ------------------------------------------------------------------
  // LoginDriverHost：驱动 ↔ UI 的接线
  // ------------------------------------------------------------------

  @override
  Logger? get log => widget.log;

  @override
  String get label => '登录';

  @override
  bool get alive => !_closed && mounted;

  @override
  bool get webReady => _web != null;

  @override
  bool get retryFillOnFailure => false;

  @override
  Future<String?> evalScript(String script) async {
    try {
      return await _web!.evaluateJavascript(source: script);
    } on MissingPluginException {
      throw const LoginComponentUnsupported();
    }
  }

  @override
  Future<Map<String, String>> readCookies() async {
    try {
      return await probeLoginCookies((url) async {
        final list = await _cookies.getCookies(url: WebUri(url));
        return list.map((c) => (c.name, c.value));
      });
    } on MissingPluginException {
      throw const LoginComponentUnsupported();
    }
  }

  @override
  void onCookies(Map<String, String> jar) => unawaited(_popCookies(jar));

  @override
  void onFillResult(String? filled) {
    widget.log?.debug('login', '登录页填入账号：$filled');
  }

  @override
  void onFillFailed(String? filled) {
    // 不是预期的登录表单（加载失败/被重定向）→ 明确告诉用户点 ↻。
    setState(() {
      _banner =
          '登录页没有正常加载（${sanitizeForUi(filled ?? '空')}），请点右上角 ↻ 重试。';
      _bannerWarn = true;
    });
  }

  @override
  void onSubmitOk(String? r) {
    setState(() => _status = '已提交，等待 4399 响应…');
    widget.log?.debug('login', '登录页提交：$r');
  }

  @override
  void onSubmitScriptExhausted() {
    setState(() => _status = '页面脚本未就绪，请点右上角 ↻ 重试');
  }

  @override
  void onSubmitNoSubmit() {
    setState(() {
      _banner = '找不到提交按钮，请点右上角 ↻ 重试。';
      _bannerWarn = true;
    });
  }

  @override
  void onPageText(String rawBody) =>
      _applyPageText(sanitizeForUi(rawBody).trim());

  @override
  void onUnavailable() {
    widget.log?.debug('login', '登录组件不支持 cookie 读取 → 回退 HTTP 登录');
    _popFallback();
  }

  @override
  void onTimeout() {
    _popErr(_rateLimited
        ? '登录超时：4399 一直不受理，稍等几秒再点一次「登录」。'
        : '登录超时：2 分钟未完成。可以再点一次「登录」。');
  }

  @override
  void initState() {
    super.initState();
    _driver = LoginDriver(
      host: this,
      recipe: LoginRecipe.visible,
      username: widget.username,
      password: widget.password,
    );
    _driver.startTimers();
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _driver.cancelTimers();
    super.dispose();
  }

  // ------------------------------------------------------------------
  // 结果出口
  // ------------------------------------------------------------------

  void _popErr(String message) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(LoginException(message));
  }

  void _popFallback() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(const _UseHttp());
  }

  Future<void> _popCookies(Map<String, String> cookies) async {
    if (_closed || !mounted) return;
    // 自动识别的 code 已知；手动输入时读一次输入框，日志里才能写出“验证码是什么”。
    var code = _captchaCode;
    var auto = _captchaAuto;
    try {
      final v = await _web?.evaluateJavascript(
          source: 'document.getElementById("inputCaptcha")?.value || ""');
      if (v is String && v.trim().isNotEmpty) {
        final manual = v.trim();
        if (code == null || manual != code) {
          code = manual;
          auto = false;
        }
      }
    } on Object {
      // 读不到就按已记录的信息（自动识别/手动未知）走，不阻断登录。
    }
    if (_closed || !mounted) return;
    _closed = true;
    widget.log?.debug('login',
        '浏览器内核登录成功，拿到 cookie：${cookies.keys.join('+')}');
    Navigator.of(context).pop((
      cookies: cookies,
      captchaCode: code,
      captchaAttempts: _captchaTries,
      captchaAuto: auto,
    ));
  }

  // ------------------------------------------------------------------
  // 页面文字 → 提示 / 自动重试 / 验证页（轮询由 [LoginDriver] 驱动）
  // ------------------------------------------------------------------

  /// 验证码 / 滑块页（「验证码错误」是错误提示，不算验证页）。
  static bool _isVerificationPage(String text) =>
      text.contains('验证') && !text.contains('验证码错误');

  void _applyPageText(String text) {
    if (text.isEmpty) return;
    // 页面正文一变就进日志——出问题时能直接看到卡在哪一页、页面说了什么。
    if (text != _lastText) {
      _lastText = text;
      final line = text.replaceAll('\n', ' / ');
      widget.log?.debug('login',
          '页面文字：${line.length > 160 ? line.substring(0, 160) : line}');
    }
    // 限流单独走：横幅要带「第几次自动重试」，不能用通用文案覆盖。
    if (text.contains('请稍后再试')) {
      _onRateLimited();
      return;
    }
    // 「验证码错误」= 换一张重来，不要把它当普通错误停住。
    if (text.contains('验证码错误')) {
      _verificationHandled = false;
      _onVerificationPage();
    }
    final (shown, warn) = loginPageBanner(text);
    if (shown != null && (shown != _banner || warn != _bannerWarn)) {
      widget.log?.debug('login', '页面提示：$shown');
      setState(() {
        _banner = shown;
        _bannerWarn = warn;
      });
    }
    if (_isVerificationPage(text)) _onVerificationPage();
  }

  /// 「请稍后再试」：立即自动重开登录页（最多 [loginRateLimitRetryMax] 次）。
  ///
  /// 依据（`tmp/zm5.log`）：4399 的冷却是**秒级**——同一账号被拒后 9~11 秒内
  /// 连刷 4 次就出验证码页并登录成功。原来这里写「等 1~2 分钟」并把超时续 2 分钟，
  /// 用户就对着空白页干等。
  void _onRateLimited() {
    if (_rateLimited) return;
    _rateLimited = true;
    final retry = _autoRetries < loginRateLimitRetryMax;
    widget.log?.debug(
      'login',
      retry
          ? '页面报限流（请稍后再试）→ ${loginRateLimitRetryDelay.inSeconds} 秒后自动重试'
          : '页面仍报限流（请稍后再试）→ 等用户点右上角 ↻',
    );
    setState(() {
      _bannerWarn = true;
      _banner = retry
          ? '4399 暂时不受理这次登录：正在自动重试（第 ${_autoRetries + 1} 次）…'
          : '4399 仍然不受理：点右上角 ↻ 立即重试，通常 2~3 次就能过。';
    });
    if (!retry) return;
    _autoRetries++;
    _retryTimer?.cancel();
    _retryTimer = Timer(loginRateLimitRetryDelay, () {
      _retryTimer = null;
      if (!mounted) return;
      unawaited(_restart());
    });
  }

  /// 验证页：暂停 2 分钟超时 + 补填账号密码 + 自动识别验证码。
  ///
  /// 识别失败不阻塞：窗口仍然可以人工输入（输入框和提交按钮都在）。
  void _onVerificationPage() {
    if (_verificationHandled) return;
    _verificationHandled = true;
    widget.log?.debug('login', '页面要求验证：暂停超时，先尝试自动识别');
    _driver.pauseTimeout();
    setState(() => _status = '正在自动识别验证码…');
    unawaited(_autoSolveCaptcha());
  }

  Future<void> _fillIfEmpty() async {
    try {
      final r = await _web?.evaluateJavascript(
          source: browserFillIfEmptyScript(widget.username, widget.password));
      widget.log?.debug('login', '验证页补填账号密码：$r');
    } on Object catch (e) {
      widget.log?.debug('login', '验证页补填失败（不阻断）：${Logger.redact('$e')}');
    }
  }

  Future<void> _autoSolveCaptcha() async {
    if (_closed || _solvingCaptcha) return;
    if (_captchaTries >= 5) {
      if (mounted) setState(() => _status = '自动识别没有成功，请手动输入验证码');
      return;
    }
    final last = _lastCaptchaSubmit;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 2)) {
      return;
    }
    _solvingCaptcha = true;
    try {
      final info = parseCaptchaDomInfo(
          await _web?.evaluateJavascript(source: browserCaptchaInfoScript()));
      if (info == null || !info.present) {
        if (mounted) setState(() => _status = '页面要求完成安全验证，请直接在窗口里完成');
        return;
      }
      // 窗口可能比 main() 的识别器注册更早打开；这里再等一次（幂等）。
      await CaptchaOcr.ensureRegistered(log: widget.log);
      if (!CaptchaSolver.available) {
        if (mounted) setState(() => _status = '请手动输入验证码（自动识别未启用）');
        return;
      }
      var bytes = decodeImageDataUrl(await _web
          ?.evaluateJavascript(source: browserCaptchaImageDataScript()));
      for (var i = 0; (bytes == null || bytes.isEmpty) && i < 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        bytes = decodeImageDataUrl(await _web
            ?.evaluateJavascript(source: browserCaptchaImageDataScript()));
      }
      if (bytes == null || bytes.isEmpty) {
        if (mounted) setState(() => _status = '验证码图片还没加载好，请手动输入');
        return;
      }
      final raw = await CaptchaSolver.solve(bytes);
      final code = raw == null ? null : normalizeCaptchaCode(raw);
      if (code == null) {
        _captchaTries++;
        widget.log?.debug('login', '验证码识别失败（第 $_captchaTries 次）');
        if (_captchaTries < 5) {
          final id = info.sessionId.isNotEmpty
              ? info.sessionId
              : captchaIdFromSrc(info.src);
          await _web?.evaluateJavascript(
              source: browserRefreshCaptchaScript(id));
          await Future<void>.delayed(const Duration(milliseconds: 400));
          // 让下一轮轮询重新进验证页 → 再识别新图。
          _verificationHandled = false;
          if (mounted) setState(() => _status = '自动识别没认准，已换一张…');
        } else if (mounted) {
          setState(() => _status = '自动识别没有成功，请手动输入验证码');
        }
        return;
      }
      await _fillIfEmpty();
      await _web?.evaluateJavascript(source: browserFillCaptchaScript(code));
      final r = await _web
          ?.evaluateJavascript(source: browserSubmitScript());
      _captchaCode = code;
      _captchaAuto = true;
      _captchaTries++;
      _lastCaptchaSubmit = DateTime.now();
      widget.log?.debug('login', '自动填验证码（第 $_captchaTries 次）→ $r');
      if (mounted) setState(() => _status = '已自动填写验证码，正在提交…');
    } on Object catch (e) {
      _captchaTries++;
      widget.log?.debug('login', '自动过验证码失败（第 $_captchaTries 次）：$e');
      if (mounted) setState(() => _status = '自动识别失败，请手动输入验证码');
    } finally {
      _solvingCaptcha = false;
    }
  }

  // ------------------------------------------------------------------
  // 窗口生命周期（填表/提交由 [LoginDriver] 驱动，见其回调实现）
  // ------------------------------------------------------------------

  Future<void> _onCreated(InAppWebViewController web) async {
    _web = web;
    // 清掉上一次残留的 4399 cookie：过期的 Pauth 会让轮询“假成功”。
    try {
      await _cookies.deleteAllCookies();
    } on Object catch (e) {
      widget.log?.debug('login', '清理旧 cookie 失败（不阻断）：$e');
    }
  }

  void _onLoadStart(InAppWebViewController web, WebUri? url) {
    if (_closed) return;
    // 新文档：清掉上一次的「这次加载」状态，并盖上加载遮罩。
    _verificationHandled = false;
    if (!_loading) setState(() => _loading = true);
  }

  void _onLoadStop(InAppWebViewController web, WebUri? url) {
    if (_closed) return;
    widget.log?.debug('login', '页面加载完成：$url');
    if (_loading) setState(() => _loading = false);
    if (!_driver.markLoadedOnce()) return;
    setState(() => _status = '登录页已打开，自动填入账号…');
    // 填表/提交走共用驱动；它内部已 catch 并脱敏记日志（`evaluateJavascript`
    // 抛错可能**回带注入的脚本源码（含密码）**）。
    unawaited(_driver.fillAndSubmit(first: true));
  }

  Future<void> _restart({bool manual = false}) async {
    if (_closed) return;
    if (manual) _autoRetries = 0;
    widget.log?.debug('login', manual ? '↻ 重新开始' : '自动重试：重新打开登录页');
    _retryTimer?.cancel();
    _retryTimer = null;
    _rateLimited = false;
    _verificationHandled = false;
    _captchaTries = 0;
    _solvingCaptcha = false;
    _lastCaptchaSubmit = null;
    _captchaCode = null;
    _captchaAuto = true;
    _driver.restart();
    setState(() {
      _banner = '';
      _bannerWarn = false;
      _lastText = '';
      _status = '重新打开登录页…';
    });
    // 自动重试也要守「两次账密尝试至少隔 6 秒」（见 loginAttemptGap）。
    await LoginAttemptPacer.instance.wait();
    if (_closed) return;
    await _web?.loadUrl(urlRequest: URLRequest(url: WebUri(ptloginFrameUrl)));
  }

  // ------------------------------------------------------------------
  // UI
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('4399 登录（浏览器内核）'),
        leading: zm5IconButton(
          icon: Icons.close,
          tooltip: '关闭',
          size: 20,
          onPressed: () => _popErr('登录未完成：窗口已关闭'),
        ),
        actions: [
          zm5IconButton(
            icon: Icons.refresh,
            tooltip: '重新开始',
            size: 20,
            onPressed: () => unawaited(_restart(manual: true)),
          ),
          const SizedBox(width: Gaps.xs),
        ],
      ),
      body: Column(
        children: [
          if (_banner.isNotEmpty)
            Container(
              width: double.infinity,
              color: _bannerWarn
                  ? context.zc.warn.withValues(alpha: 0.15)
                  : context.zc.fail.withValues(alpha: 0.15),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: _bannerWarn ? context.zc.warn : context.zc.fail,
                  ),
                  const SizedBox(width: Gaps.sm),
                  Expanded(
                    child: Text(
                      _banner,
                      style: const TextStyle(fontSize: Zm5Text.caption),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: InAppWebView(
                    webViewEnvironment: widget.webViewEnv,
                    initialUrlRequest:
                        URLRequest(url: WebUri(ptloginFrameUrl)),
                    initialSettings:
                        InAppWebViewSettings(javaScriptEnabled: true),
                    onWebViewCreated: _onCreated,
                    onLoadStart: _onLoadStart,
                    onLoadStop: _onLoadStop,
                  ),
                ),
                // 加载遮罩：WebView2 跨文档导航时先画黑底，盖住它并给个明确进度。
                if (_loading)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(height: Gaps.sm),
                            Text('正在加载 4399 登录页…',
                                style:
                                    TextStyle(fontSize: Zm5Text.caption)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                const SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: Gaps.sm),
                Expanded(
                  child: Text(
                    _status,
                    style: TextStyle(
                        fontSize: Zm5Text.caption, color: context.zc.muted),
                  ),
                ),
                Zm5Button(
                  label: '取消',
                  kind: Zm5ButtonKind.ghost,
                  height: 26,
                  onPressed: () => _popErr('登录未完成：窗口已关闭'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
