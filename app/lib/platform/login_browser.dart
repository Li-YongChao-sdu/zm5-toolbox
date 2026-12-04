import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, Process, ProcessResult;
import 'dart:typed_data';

import '../core/logger.dart' show Logger;

/// 浏览器内核登录：**auth 层要 cookie，UI 层提供窗口**，这里是两者的接线。
///
/// 三级接线（`auth/login.dart` 的 [LoginFlow]）：
/// * [acquireSilent]：**隐身 WebView**（无窗口真内核登录）——成功拿 cookie，
///   报限流 / 凭据失败各有明确状态，平台或组件缺失回 [SilentLoginStatus.unavailable]
///   → 调用方回退纯 HTTP ptlogin；
/// * HTTP 也遇 202 限流 / 隐身看到验证码页 → [acquireAfterRateLimit]：**询问式**可见浏览器
///   （用户点头才弹窗，返回 `null` = 放弃 → 抛出对应异常）；
/// * [acquire]：可见浏览器内核登录（被询问流程复用，也可单独调）。
///
/// UI 层启动时用 `register*` 挂实现（要 Navigator / 引擎，只能在 UI 侧做）。
/// 可见登录窗口的结果：cookie + 本次验证码（自动/手动、第几张）。
///
/// 只用 record，不建新类；`captchaCode` 为空 = 这次没遇到验证码。
typedef LoginWindowResult = ({
  Map<String, String> cookies,
  String? captchaCode,
  int captchaAttempts,
  bool captchaAuto,
});

typedef BrowserLoginHandler = Future<LoginWindowResult?> Function(
    String username, String password);

/// 隐身登录的结局状态。
enum SilentLoginStatus {
  /// 拿到了登录态 cookie（含 `Pauth`）。
  success,

  /// 页面明确报 4399 限流（`请稍后再试`）——不要换 HTTP 通道再撞一次。
  rateLimited,

  /// 页面要求人工验证（验证码 / 滑块）——隐身窗口没人能输，转可见窗口承接。
  ///
  /// 以前这里算 [failed]（直接抛错、不弹窗），结果要验证码的账号永远登不进去。
  needsVerification,

  /// 平台不支持 / WebView2 运行时缺失 / 页面没加载起来等技术性失败
  /// → 调用方可回退 HTTP ptlogin。
  unavailable,

  /// 凭据类明确失败（密码错误等）→ 直接报错，不换通道。
  failed,
}

/// 隐身登录的结果。
class SilentLoginResult {
  const SilentLoginResult.success(
    this.cookies, {
    this.captchaCode,
    this.captchaAttempts = 0,
    this.captchaAuto = true,
  })  : status = SilentLoginStatus.success,
        detail = '';

  const SilentLoginResult.rateLimited([this.detail = ''])
      : status = SilentLoginStatus.rateLimited,
        cookies = const <String, String>{},
        captchaCode = null,
        captchaAttempts = 0,
        captchaAuto = true;

  const SilentLoginResult.needsVerification(
      [this.detail = '页面要求人机验证，隐身登录无法完成'])
      : status = SilentLoginStatus.needsVerification,
        cookies = const <String, String>{},
        captchaCode = null,
        captchaAttempts = 0,
        captchaAuto = true;

  const SilentLoginResult.unavailable()
      : status = SilentLoginStatus.unavailable,
        cookies = const <String, String>{},
        detail = '',
        captchaCode = null,
        captchaAttempts = 0,
        captchaAuto = true;

  const SilentLoginResult.failed(this.detail)
      : status = SilentLoginStatus.failed,
        cookies = const <String, String>{},
        captchaCode = null,
        captchaAttempts = 0,
        captchaAuto = true;

  final SilentLoginStatus status;
  final Map<String, String> cookies;
  final String detail;

  /// 本次隐身登录自动识别到的验证码（没遇到 = null）。
  final String? captchaCode;
  final int captchaAttempts;
  final bool captchaAuto;
}

typedef SilentLoginHandler = Future<SilentLoginResult> Function(
    String username, String password);

/// 为什么要问用户（决定对话框正文）：限流 / 要人工验证。
enum LoginAskReason { rateLimited, verification }

/// 限流 / 验证码后的询问：返回 cookie = 用户在可见窗口里完成登录；`null` = 用户放弃。
typedef RateLimitAskHandler = Future<LoginWindowResult?> Function(
    String username, String password, LoginAskReason reason);

/// 浏览器内核登录只在 Windows（WebView2）有实现。
///
/// 不引 `capability.dart`：那个文件会拉 `package:flutter`，而本文件被
/// `dart run tool/probe_*.dart` 引用，必须保持纯 Dart（见文件头注释）。
bool get _canBrowserLogin => Platform.isWindows;

class LoginBrowser {
  LoginBrowser._();

  static BrowserLoginHandler? _handler;
  static SilentLoginHandler? _silentHandler;
  static RateLimitAskHandler? _askHandler;

  /// 串行化：引擎并发（concurrency>1）可能同时登录多个账号，
  /// 浏览器（隐身或可见）一次只跑一个，后来的排队。
  static Future<void> _tail = Future<void>.value();

  /// WebView2 运行时（微软官方 Evergreen Bootstrapper 下载直链）。
  static const String runtimeDownloadUrl =
      'https://go.microsoft.com/fwlink/p/?LinkId=2124703';

  /// UI 启动时注册（只应在 Shell 启动时调用一次）。
  static void register(BrowserLoginHandler handler) => _handler = handler;

  /// 注册隐身登录实现；传 `null` = 关闭隐身登录（设置开关用）。
  static void registerSilent(SilentLoginHandler? handler) =>
      _silentHandler = handler;

  /// 隐身登录总开关（设置页）；关掉后 [acquireSilent] 恒回 unavailable。
  static bool _silentEnabled = true;

  static void setSilentEnabled(bool enabled) => _silentEnabled = enabled;

  /// 注册「限流 / 需要验证码后询问」实现（对话框 → 可见窗口）。
  static void registerRateLimitAsk(RateLimitAskHandler? handler) =>
      _askHandler = handler;

  /// 测试用：恢复到「不可用」状态。
  static void unregister() {
    _handler = null;
    _silentHandler = null;
    _askHandler = null;
  }

  /// WebView2 运行时是否已安装（EdgeUpdate 客户端键的 `pv` 值）。
  ///
  /// Win11 自带、装过 Edge 的 Win10 都有；极少数精简系统没有 →
  /// UI 层引导安装或走 HTTP 兜底。
  static bool get runtimePresent {
    if (!_canBrowserLogin) return false;
    const keys = <String>[
      r'HKLM\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
      r'HKLM\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
      r'HKCU\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
    ];
    for (final k in keys) {
      try {
        final ProcessResult r =
            Process.runSync('reg', ['query', k, '/v', 'pv']);
        if (r.exitCode == 0 && '${r.stdout}'.contains('pv')) return true;
      } on Object {
        /* reg 不可用 / 无权限 → 当作没装 */
      }
    }
    return false;
  }

  /// 取 4399 登录态 cookie（排队执行，一次一个窗口）。
  static Future<LoginWindowResult?> acquire(
      String username, String password) {
    final next = _tail.then((_) => _open(username, password));
    _tail = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  static Future<LoginWindowResult?> _open(String u, String p) {
    final h = _handler;
    if (h == null || !_canBrowserLogin) {
      return Future<LoginWindowResult?>.value(null);
    }
    return h(u, p);
  }

  /// 隐身登录（排队执行，与可见窗口互斥）。未注册（设置关闭 / 运行时缺失）
  /// 或平台不支持 → [SilentLoginStatus.unavailable]。
  static Future<SilentLoginResult> acquireSilent(
      String username, String password) {
    final next = _tail.then((_) => _silentOpen(username, password));
    _tail = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  static Future<SilentLoginResult> _silentOpen(String u, String p) async {
    final h = _silentHandler;
    // 运行时缺失 / 设置关闭 → 不注册，unavailable，调用方走 HTTP。
    if (h == null || !_silentEnabled || !_canBrowserLogin) {
      return const SilentLoginResult.unavailable();
    }
    // 与上一次账密尝试至少隔 [loginAttemptGap]（见该常量：4399 的冷却只有秒级，
    // 3 秒内连撞 4 次必然被拒）。
    await LoginAttemptPacer.instance.wait();
    try {
      return await h(u, p);
    } on Exception catch (e) {
      // 登录类异常是实现给的明确结局（超时/用户侧失败）→ failed，不换通道。
      return SilentLoginResult.failed('$e');
    } on Object catch (_) {
      // 其它技术故障（插件炸了等）→ unavailable，调用方回退 HTTP。
      return const SilentLoginResult.unavailable();
    }
  }

  /// 限流 / 验证码后的询问（排队执行）。未注册 → `null`（等价用户放弃）。
  static Future<LoginWindowResult?> acquireAfterRateLimit(
    String username,
    String password, [
    LoginAskReason reason = LoginAskReason.rateLimited,
  ]) {
    final next = _tail.then((_) => _askOpen(username, password, reason));
    _tail = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  static Future<LoginWindowResult?> _askOpen(
      String u, String p, LoginAskReason reason) {
    final h = _askHandler;
    if (h == null || !_canBrowserLogin) {
      return Future<LoginWindowResult?>.value(null);
    }
    return h(u, p, reason);
  }
}

/// 两次 4399 **账密登录尝试**之间的最小间隔。
///
/// 依据（`tmp/zm5.log`，2026-10-29 实测）：「请稍后再试」不是分钟级冷却 ——
/// 同一个账号在被拒后 **9~11 秒**内连刷 4 次就出现验证码页并登录成功。
/// 而我们的隐身登录 + 可见窗口会在 3 秒内连撞 4 次（隐身 2 发 + 窗口 1~2 发），
/// 窗口里的第一次提交必然被拒 → 看到空白限流页（黑屏）。留 6 秒即越过冷却窗口。
const Duration loginAttemptGap = Duration(seconds: 6);

/// 可见登录页命中限流后，自动重开登录页前的等待。
const Duration loginRateLimitRetryDelay = Duration(seconds: 4);

/// 可见登录页命中限流的自动重试次数上限（用尽后由用户点 ↻）。
const int loginRateLimitRetryMax = 1;

/// 登录尝试节拍器：保证两次账密登录尝试至少隔 [minGap]。
///
/// 时钟与等待都可注入，纯 Dart、可单测（本文件不能 import Flutter）。
class LoginAttemptPacer {
  LoginAttemptPacer({
    this.minGap = loginAttemptGap,
    DateTime Function()? now,
    Future<void> Function(Duration)? sleep,
  })  : _now = now ?? DateTime.now,
        _sleep = sleep ?? _defaultSleep;

  /// 进程内共用一个（隐身登录与可见窗口都要守同一个间隔）。
  static LoginAttemptPacer instance = LoginAttemptPacer();

  final Duration minGap;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;

  DateTime? _last;

  /// 距上次尝试不足 [minGap] 时补等差额，然后记下本次时刻。
  Future<void> wait() async {
    final last = _last;
    if (last != null) {
      final elapsed = _now().difference(last);
      if (elapsed < minGap) await _sleep(minGap - elapsed);
    }
    _last = _now();
  }

  /// 测试用：忘掉上一次（每个用例从头算）。
  void resetForTest() => _last = null;

  static Future<void> _defaultSleep(Duration d) => Future<void>.delayed(d);
}


/// 登录页 JS：只在输入框**为空**时填账号密码（不覆盖用户已输入的内容）。
///
/// 验证码页出现时账号密码栏是空的（`tmp/zm5.log` 10:38:49 实测），
/// 补填后用户只需输验证码，不必重打账号密码。
String browserFillIfEmptyScript(String username, String password) =>
    '(function(){try{'
    'var u=document.getElementById("username");'
    'var p=document.getElementById("j-password");'
    'if(!u||!p)return "no-form";'
    'var n=0;'
    'if(!u.value){u.value=${jsonEncode(username)};n++;}'
    'if(!p.value){p.value=${jsonEncode(password)};n++;}'
    'return n===0?"kept":"filled";'
    '}catch(e){return "err:"+e;}})()';

/// 登录页 JS：把账号密码填进真实表单（`jsonEncode` 保证任意字符安全）。
String browserFillScript(String username, String password) =>
    '(function(){try{'
    'var u=document.getElementById("username");'
    'var p=document.getElementById("j-password");'
    'if(!u||!p)return "no-form";'
    'u.value=${jsonEncode(username)};'
    'p.value=${jsonEncode(password)};'
    'return "filled";'
    '}catch(e){return "err:"+e;}})()';

/// 登录页 JS：点提交按钮。
///
/// **必须触发按钮/onsubmit**：表单是 `onsubmit=check_login(...)`（做 sec=1
/// 的 AES 加密），直接 `form.submit()` 会绕过加密，服务端收到空密码。
/// 页面脚本（validation.js）没加载完时返回 `waiting`，由调用方稍后再喊。
String browserSubmitScript() =>
    '(function(){try{'
    'if(typeof check_login==="undefined")return "waiting";'
    'var b=document.getElementById("j-login-submit-btn");'
    'if(b){b.click();return "clicked";}'
    'var f=document.getElementById("login_form");'
    'if(f&&f.requestSubmit){f.requestSubmit();return "requested";}'
    'return "no-submit";'
    '}catch(e){return "err:"+e;}})()';

/// 登录页 JS：读验证码输入框 / 图片 / hidden sessionId（JSON）。
///
/// `present` 只要求输入框存在：图片还没加载完时也要能判断「这是验证码页」，
/// 由调用方稍后再取图。
String browserCaptchaInfoScript() =>
    '(function(){try{'
    'var i=document.getElementById("inputCaptcha");'
    'var m=document.getElementById("captcha");'
    'var s=document.getElementById("sessionId");'
    'return JSON.stringify({present:!!i,src:m?m.src:"",'
    'inputId:i?i.id:"",inputName:i?i.name:"",sessionId:s?s.value:""});'
    '}catch(e){return "err:"+e;}})()';

/// 登录页 JS：把验证码图片画到 canvas 并返回 data URL（同源，不污染画布）。
///
/// 图片还没加载完 / 没有 canvas 权限时返回空串或 `err:`，调用方稍后重试。
String browserCaptchaImageDataScript() =>
    '(function(){try{'
    'var m=document.getElementById("captcha");'
    'if(!m||!m.complete||!m.naturalWidth)return "";'
    'var c=document.createElement("canvas");'
    'c.width=m.naturalWidth;c.height=m.naturalHeight;'
    'c.getContext("2d").drawImage(m,0,0);'
    'return c.toDataURL("image/jpeg",0.95);'
    '}catch(e){return "err:"+e;}})()';

/// 登录页 JS：换一张验证码（优先用页面自带的 `UniLoginChangPIC`）。
///
/// 模型只吐出 3 位时按失败处理；换一张比拿同一个图反复认更有用。
String browserRefreshCaptchaScript(String captchaId) =>
    '(function(){try{'
    'if(typeof UniLoginChangPIC==="function"&&${jsonEncode(captchaId)}.length){'
    'UniLoginChangPIC(${jsonEncode(captchaId)});return "refreshed";}'
    'var m=document.getElementById("captcha");'
    'if(m){m.src=m.src.split("&xx=")[0]+"&xx="+Date.now();return "src";}'
    'return "no-img";'
    '}catch(e){return "err:"+e;}})()';

/// 从图片地址里取 `captchaId`（页面没给 hidden sessionId 时兜底）。
String captchaIdFromSrc(String src) {
  final match = RegExp(r'captchaId=([^&\s]+)').firstMatch(src);
  return match?.group(1) ?? '';
}

/// 登录页 JS：填验证码输入框（触发 input/change，方便页面自己的校验）。
String browserFillCaptchaScript(String code) =>
    '(function(){try{'
    'var i=document.getElementById("inputCaptcha");'
    'if(!i)return "no-input";'
    'i.value=${jsonEncode(code)};'
    'i.dispatchEvent(new Event("input",{bubbles:true}));'
    'i.dispatchEvent(new Event("change",{bubbles:true}));'
    'return "filled";'
    '}catch(e){return "err:"+e;}})()';

/// 页面里验证码 DOM 的结构（[browserCaptchaInfoScript] 的 Dart 侧）。
class CaptchaDomInfo {
  const CaptchaDomInfo({
    required this.present,
    this.src = '',
    this.inputId = 'inputCaptcha',
    this.inputName = 'captcha',
    this.sessionId = '',
  });

  final bool present;
  final String src;
  final String inputId;
  final String inputName;
  final String sessionId;
}

/// 解析 [browserCaptchaInfoScript] 的回包；不是 JSON / 出错 → `null`。
CaptchaDomInfo? parseCaptchaDomInfo(String? raw) {
  if (raw == null || raw.isEmpty || raw.startsWith('err:')) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return CaptchaDomInfo(
      present: decoded['present'] == true,
      src: '${decoded['src'] ?? ''}',
      inputId: '${decoded['inputId'] ?? 'inputCaptcha'}',
      inputName: '${decoded['inputName'] ?? 'captcha'}',
      sessionId: '${decoded['sessionId'] ?? ''}',
    );
  } on Object {
    return null;
  }
}

/// 把 `data:image/jpeg;base64,...` 解成图片字节；不是图片 data URL → `null`。
Uint8List? decodeImageDataUrl(String? raw) {
  if (raw == null || !raw.startsWith('data:image/')) return null;
  final comma = raw.indexOf(',');
  if (comma < 0) return null;
  try {
    return base64Decode(raw.substring(comma + 1));
  } on Object {
    return null;
  }
}

/// 从登录页正文识别要提示用户的状态：`(提示文案, 是否警示)`。
///
/// 空文案 = 没认出来，不提示。`warn=true` 用警示色。
/// 顺序敏感：限流 → 明确的登录错误 → 兜底的「要完成验证」
/// （验证页可能是滑块/安全验证，只要求用户在窗口里完成，登录会自动继续）。
(String? banner, bool warn) loginPageBanner(String text) {
  if (text.isEmpty) return (null, false);
  if (text.contains('请稍后再试')) {
    return ('4399 暂时不受理这次登录（请稍后再试）：正在自动重试，稍等一下就好。', true);
  }
  for (final bad in const ['密码错误', '账号不存在', '不正确', '验证码错误']) {
    if (text.contains(bad)) return (text.split('\n').first, false);
  }
  if (text.contains('验证')) {
    return ('页面要求完成验证：请直接在窗口里完成，登录会自动继续。', true);
  }
  return (null, false);
}

/// 轮询登录态 cookie 的 4399 域（Pauth 落在哪个域就从哪个域取）。
const List<String> browserProbeUrls = <String>[
  'https://ptlogin.4399.com/',
  'https://www.4399.com/',
  'https://save.api.4399.com/',
];

/// 隐身登录的页面文字结局：`null` = 还没出结果（继续轮询）。
///
/// 与可见窗口的区别：隐身没有用户可交互——限流直接收兵（别等），
/// 凭据错误直接报（不换通道），人机验证页明确报「需要验证」（转可见窗口）。
SilentLoginResult? silentPageOutcome(String text) {
  if (text.isEmpty) return null;
  if (text.contains('请稍后再试')) return const SilentLoginResult.rateLimited();
  // 「验证码错误」不是凭据失败：换一张再试，别直接收兵。
  if (text.contains('验证码错误')) {
    return const SilentLoginResult.needsVerification('验证码错误，换一张再试');
  }
  for (final bad in const ['密码错误', '账号不存在', '不正确']) {
    if (text.contains(bad)) return SilentLoginResult.failed(bad);
  }
  if (text.contains('验证')) {
    return const SilentLoginResult.needsVerification();
  }
  return null;
}

// ---------------------------------------------------------------------------
// 登录「配方」：隐身 WebView 与可见登录页共用的唯一一份
// ---------------------------------------------------------------------------

/// 读登录页正文的 JS（截断 400 字）：轮询用它识别提示 / 结局。
const String browserBodyTextScript =
    "document.body?(document.body.innerText||'').slice(0,400):''";

/// 登录**配方**——隐身 WebView 与可见登录页共用的一套可调参数
///（[LoginRecipe]）＋一套共用流程（[LoginDriver]）。
///
/// 两处真正不同的只有两件事：**有没有 UI**（由 [LoginDriverHost] 回调表达）
/// 与**超时取多少**（[deadline]）。
///
/// ⚠️ **待用户拍板的疑似问题**：两处 [deadline] 当前**不一致** ——
/// [silent] 60 秒、[visible] 2 分钟（各自来由见对应常量的注释）。本次**只把值
/// 改成参数、不改行为**：两处仍各自传各自现有的值。若需统一，请用户拍板。
class LoginRecipe {
  const LoginRecipe({
    required this.deadline,
    this.pollEvery = const Duration(milliseconds: 500),
    this.firstFillDelay = const Duration(milliseconds: 700),
    this.scriptRetryDelay = const Duration(milliseconds: 600),
    this.fillRetryDelay = const Duration(milliseconds: 600),
    this.fillMaxTry = 5,
    this.scriptMaxTry = 10,
  });

  /// 轮询登录态的间隔。
  final Duration pollEvery;

  /// 首次填表成功后的等待（给页面脚本留启动时间）。
  final Duration firstFillDelay;

  /// 提交脚本报 `waiting`（页面脚本未就绪）时的重试间隔。
  final Duration scriptRetryDelay;

  /// 填表未成功时的重试间隔。
  final Duration fillRetryDelay;

  /// 填表重试上限。
  final int fillMaxTry;

  /// 提交脚本 `waiting` 的重试上限。
  final int scriptMaxTry;

  /// 整轮超时。
  final Duration deadline;

  /// 隐身 WebView 配方：**60 秒**超时。
  ///
  /// 来由（原 `silent_login.dart` 的 `_deadline = Duration(seconds: 60)`）：隐身
  /// **没有窗口、没有人工介入** —— 页面迟迟不出结果就尽快回退 HTTP ptlogin，
  /// 不让后台登录长时间卡住（验证码页会立刻以 `needsVerification` 收兵，不在这等）。
  static const LoginRecipe silent =
      LoginRecipe(deadline: Duration(seconds: 60));

  /// 可见登录页配方：**2 分钟**超时。
  ///
  /// 来由（原 `login_browser_page.dart` 的 `_deadline = Duration(minutes: 2)`）：
  /// 要留时间给**用户在窗口里完成滑块 / 验证码**。
  /// 命中限流**不再续时**（原「再续 2 分钟」是把「请稍后再试」误当分钟级冷却，
  /// 见 [loginAttemptGap] 的依据）；验证页出现时由页面调 [LoginDriver.pauseTimeout]。
  static const LoginRecipe visible =
      LoginRecipe(deadline: Duration(minutes: 2));
}

/// 宿主「组件不支持」（如 `MissingPluginException`）时抛出的哨兵异常 ——
/// [LoginDriver] 据此走技术性失败的兜底结局。
///
/// 为什么要哨兵：本文件被 `auth/login.dart` 引用、必须能被 `dart run tool/*.dart`
/// 使用，**不能 import Flutter**，所以无法直接 `catch (MissingPluginException)`；
/// 由宿主把「组件不支持」翻译成这个纯 Dart 异常。
class LoginComponentUnsupported implements Exception {
  const LoginComponentUnsupported([this.message = '']);

  final String message;

  @override
  String toString() => message.isEmpty ? 'LoginComponentUnsupported' : message;
}

/// 依次探测 [browserProbeUrls] 各域，把 cookie 汇成一个 jar（丢弃空名 / 空值）。
///
/// [fetch] 由宿主提供（用**与环境配套**的 `CookieManager` 读一域 cookie）；
/// 本函数保持纯 Dart，与具体 WebView 实现无关。
Future<Map<String, String>> probeLoginCookies(
  Future<Iterable<(String, String)>> Function(String url) fetch,
) async {
  final jar = <String, String>{};
  for (final url in browserProbeUrls) {
    for (final (name, value) in await fetch(url)) {
      if (name.isNotEmpty && value.isNotEmpty) jar[name] = value;
    }
  }
  return jar;
}

/// 登录驱动的**宿主**：把「与窗口 / UI 交互」的少数动作交给宿主实现，
/// [LoginDriver] 本身保持纯 Dart（见 [LoginComponentUnsupported] 说明）。
///
/// 无 UI 的那一侧（隐身登录）把 UI 相关回调实现成空 / 直接收兵。
abstract class LoginDriverHost {
  /// 日志（可为空）。
  Logger? get log;

  /// 日志前缀：`隐身登录` / `登录`。
  String get label;

  /// 是否还能继续（可见页额外看 `mounted`）。
  bool get alive;

  /// WebView 控制器是否已就绪（未就绪时轮询先不动作）。
  bool get webReady;

  /// 填表未成功时是否由驱动自动重试（隐身 = true；可见页 = false，交宿主提示）。
  bool get retryFillOnFailure;

  /// 在页面上执行 JS；组件不支持（`MissingPluginException`）时抛
  /// [LoginComponentUnsupported]。
  Future<String?> evalScript(String script);

  /// 轮询登录态 cookie；组件不支持时抛 [LoginComponentUnsupported]。
  Future<Map<String, String>> readCookies();

  /// 拿到 `Pauth`。
  void onCookies(Map<String, String> jar);

  /// 每次填表尝试的结果（`filled` / `no-form` / …）。
  void onFillResult(String? filled);

  /// 放弃填表（宿主不重试，或重试已耗尽）。
  void onFillFailed(String? filled);

  /// 提交已发出（`clicked` / `requested`）。
  void onSubmitOk(String? r);

  /// 提交脚本 `waiting` 重试次数耗尽。
  void onSubmitScriptExhausted();

  /// 找不到提交按钮。
  void onSubmitNoSubmit();

  /// 每轮轮询拿到的页面正文（**原始，未处理**）。
  void onPageText(String rawBody);

  /// 技术性失败（组件不支持等）。
  void onUnavailable();

  /// 整轮超时。
  void onTimeout();
}

/// 登录**驱动**：把隐身 WebView 与可见登录页**共用**的流程收在一处 ——
/// cookie 轮询、填表、提交（含「脚本未就绪」重试）、超时、重试计数、结局判定。
///
/// 宿主差异（有没有 UI）走 [LoginDriverHost] 回调；与 UI 无关的差异（超时取多少）
/// 走 [LoginRecipe.deadline]。
///
/// **纯 Dart**：本文件被 `auth/login.dart` 引用、必须能被 `dart run tool/*.dart`
/// 使用，**不能 import Flutter** —— 所以驱动不直接持有 `InAppWebViewController` /
/// `CookieManager`，页面动作由 [LoginDriverHost.evalScript] /
/// [LoginDriverHost.readCookies] 注入。
class LoginDriver {
  LoginDriver({
    required this.host,
    required this.recipe,
    required this.username,
    required this.password,
  });

  final LoginDriverHost host;
  final LoginRecipe recipe;
  final String username;
  final String password;

  Timer? pollTimer;
  Timer? timeoutTimer;
  Timer? scriptRetryTimer;

  /// 本轮是否已触发首次填表。
  bool loaded = false;

  /// 是否已发出提交。
  bool submitted = false;

  /// 提交脚本 `waiting` 的已重试次数。
  int scriptTries = 0;

  /// 填表的已重试次数。
  int fillTries = 0;

  Logger? get _log => host.log;

  /// 起轮询与超时定时器（窗口就绪后调用）。
  void startTimers() {
    pollTimer = Timer.periodic(recipe.pollEvery, (_) => _tick());
    timeoutTimer = Timer(recipe.deadline, host.onTimeout);
  }

  /// 停掉全部定时器（收尾 / `dispose` 调用）。
  void cancelTimers() {
    pollTimer?.cancel();
    timeoutTimer?.cancel();
    scriptRetryTimer?.cancel();
  }

  /// ↻ 重新开始：重置本轮状态并重挂超时（轮询保持原相位，与改动前一致）。
  void restart() {
    scriptRetryTimer?.cancel();
    timeoutTimer?.cancel();
    loaded = false;
    submitted = false;
    scriptTries = 0;
    fillTries = 0;
    timeoutTimer = Timer(recipe.deadline, host.onTimeout);
  }

  /// 暂停超时（验证码 / 滑块页：用户正在输入，别用 2 分钟把人踢出去）。
  ///
  /// [restart] 会重新挂上超时，所以只在「验证页出现」时调一次。
  void pauseTimeout() {
    timeoutTimer?.cancel();
    timeoutTimer = null;
  }

  /// 首次进入页面后置位；返回「是不是第一次」。
  bool markLoadedOnce() {
    if (loaded) return false;
    loaded = true;
    return true;
  }

  Future<void> _tick() async {
    if (!host.alive || !host.webReady) return;
    try {
      final jar = await host.readCookies();
      if ((jar['Pauth'] ?? '').isNotEmpty) {
        host.onCookies(jar);
        return;
      }
      final body = await host.evalScript(browserBodyTextScript);
      host.onPageText(body ?? '');
    } on LoginComponentUnsupported {
      host.onUnavailable();
    } on Object catch (e) {
      _log?.debug('login', '${host.label}轮询（暂不算错）：$e');
    }
  }

  /// 填表 + 提交（[first] = 首次进入页面时触发）。异常一律吞掉只记日志
  /// （页面可能已被释放）。
  Future<void> fillAndSubmit({required bool first}) async {
    if (!host.alive) return;
    try {
      await _fillAndSubmit(first: first);
    } on Object catch (e) {
      _log?.debug(
          'login', '${host.label}重试失败（暂不算错）：${Logger.redact('$e')}');
    }
  }

  Future<void> _fillAndSubmit({required bool first}) async {
    if (!host.alive) return;
    if (first) {
      final filled =
          await host.evalScript(browserFillScript(username, password));
      host.onFillResult(filled);
      if (filled != 'filled') {
        if (!host.retryFillOnFailure || ++fillTries >= recipe.fillMaxTry) {
          host.onFillFailed(filled);
          return;
        }
        unawaited(Future<void>.delayed(
            recipe.fillRetryDelay, () => fillAndSubmit(first: true)));
        return;
      }
      await Future<void>.delayed(recipe.firstFillDelay);
    } else {
      await Future<void>.delayed(recipe.scriptRetryDelay);
    }
    if (!host.alive || submitted) return;
    final r = await host.evalScript(browserSubmitScript());
    if (r == 'waiting') {
      if (++scriptTries >= recipe.scriptMaxTry) {
        host.onSubmitScriptExhausted();
        return;
      }
      scriptRetryTimer =
          Timer(recipe.scriptRetryDelay, () => fillAndSubmit(first: false));
      return;
    }
    if (r == 'no-submit') {
      host.onSubmitNoSubmit();
      return;
    }
    submitted = true;
    host.onSubmitOk(r);
  }
}
