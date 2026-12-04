import 'dart:typed_data';

import '../core/logger.dart';
import '../core/login_error.dart';
import '../core/util.dart';
import '../platform/captcha_prompt.dart';
import '../platform/captcha_solver.dart';
import '../platform/login_browser.dart';
import 'captcha.dart';
import 'crypto_aes.dart';
import 'endpoints.dart';
import 'http_session.dart';

export '../core/login_error.dart' show LoginException;

export 'captcha.dart' show CaptchaRequired, LoginCaptcha;

export 'endpoints.dart';

/// 造梦西游5 在 4399 的 gameId。
const int zm5GameId = 100051601;

const String _formContentType = 'application/x-www-form-urlencoded';

/// `loginFrame.do` 里的隐藏表单字段（与 frame.html 实际 hidden input 一致）。
const Map<String, String> ptloginFormTemplate = <String, String>{
  'loginFrom': 'uframe',
  'postLoginHandler': '',
  'layoutSelfAdapting': 'true',
  'externalLogin': '',
  'displayMode': '',
  'layout': 'vertical',
  'bizId': '',
  'appId': '',
  'gameId': '',
  'css': '',
  'redirectUrl': '',
  'sessionId': '',
  'mainDivId': 'embed_login_div',
  'includeFcmInfo': 'false',
  'level': '0',
  'regLevel': '0',
  'sec': '1',
  'autoLogin': 'on',
  'userNameLabel': '4399用户名',
  'userNameTip': '请输入4399用户名',
  'welcomeTip': '欢迎回到4399',
};

/// 本次登录的方式 / 验证码（只用于日志摘要；不参与业务判断）。
///
/// `method` = 免密 / 隐身 / HTTP / 窗口 / 复用。
typedef LoginMeta = ({
  String method,
  String? captchaCode,
  int captchaAttempts,
  bool captchaAuto,
});

/// 一次登录的结果。
class LoginResult {
  const LoginResult({
    required this.uid,
    required this.token,
    required this.session,
    this.meta,
    this.uidSource = '未知',
    this.nameSource = '未知',
  });

  final int uid;
  final String token;
  final HttpSession session;

  /// 日志摘要用；注入的测试替身可以不传。
  final LoginMeta? meta;

  /// uid 的取得方式：`Pauth`（登录会话 Cookie，官方客户端同源）或 `cuid`
  /// （`get_role_info.php` 备用查询）。只用于日志 / 诊断。
  final String uidSource;

  /// 换 token 时 `userName` 的来源：`Pauth`（登录会话里的登录账号名）或
  /// `输入`（Pauth 里取不到时退回用户输入）。只用于日志 / 诊断。
  final String nameSource;
}

// ---------------------------------------------------------------------------
// 纯函数部分（可直接单测，不碰网络）
// ---------------------------------------------------------------------------

/// 组 ptlogin 表单。
///
/// [password] 就是要提交的**最终值**：`sec=0` 传明文，`sec=1` 传 CryptoJS AES 密文。
Map<String, String> buildPtloginParams(
  String account,
  String password, {
  String sec = '0',
}) {
  return <String, String>{
    ...ptloginFormTemplate,
    'username': account,
    'sec': sec,
    'password': password,
  };
}

/// 把参数编码成 `a=b&c=d`（与 Python `urlencode` 一致：空格 → `+`）。
String encodeForm(Map<String, String> params) => params.entries
    .map(
      (e) =>
          '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
    )
    .join('&');

/// 从 4399 登录会话的 `Pauth` Cookie 里取 uid。
///
/// `Pauth` 形如 `uid|user|name|...`，第一段就是 uid —— 官方客户端登录后由
/// `UniLogin.getUid` 拿到的也是它，**不需要**再按用户名查 `get_role_info`。
/// 没有 `Pauth` / 第一段不是正整数 → null，由调用方走备用查询。
int? uidFromCookies(Map<String, String> cookies) {
  final pauth = cookies['Pauth'] ?? '';
  if (pauth.isEmpty) return null;
  final uid = int.tryParse(pauth.split('|').first.trim());
  return (uid == null || uid <= 0) ? null : uid;
}

/// 从 `Pauth` 里取**登录账号名**（第二段），换 token 的 `userName` 要用它。
///
/// 官方 `PlatformManager.resetToke()` 的 `userName` 来自 4399 登录事件给的
/// `_gameObj.name`，不是玩家在输入框里敲的那串（[PlatformManager.as:115](swf)）。
/// 两者可能不一致（如用手机号登录一个账号名是别的串），`user_auth` 会因此回
/// `Error: auth error.`（实测：第三方助手也按 Pauth 第二段取账号名）。
/// 取不到（没有 Pauth / 段数不够 / 空段）→ null，由调用方退回输入值。
String? authNameFromCookies(Map<String, String> cookies) {
  final fields = (cookies['Pauth'] ?? '').split('|');
  if (fields.length < 2) return null;
  final name = fields[1].trim();
  return name.isEmpty ? null : name;
}

/// 从 `get_role_info.php` 的返回里取 uid（备用：登录会话里没有 Pauth 时）。
int parseUid(String body) {
  final m = RegExp(r'\d+').firstMatch(body.trim());
  if (m == null) {
    throw LoginException('获取 uid 失败，返回：${clip(body.trim(), 200)}');
  }
  return int.parse(m.group(0)!);
}

/// `user_auth` 返回的是不是可用 token。
bool looksLikeToken(String text) =>
    text.contains('|') && !text.startsWith('Error');

/// token 形如 `uid|user|name|timestamp|sign`。
List<String> splitToken(String token) => token.split('|');

/// token 打码，日志用。
String describeToken(String token) {
  final p = splitToken(token);
  if (p.length < 5) return Logger.redact(token);
  return '${p[0]}|${p[1]}|${p[2]}|****|****';
}

/// token 第 3 段 = 角色名。
String tokenRoleName(String token) {
  final p = splitToken(token);
  return p.length >= 3 ? p[2] : '';
}

// ---------------------------------------------------------------------------
// HTTP 流程
// ---------------------------------------------------------------------------

/// 账号 → 4399 uid。
Future<int> getUid(String account) async {
  final sess = HttpSession();
  try {
    final resp = await sess.get(cuidUrl + Uri.encodeQueryComponent(account));
    return parseUid(resp.body);
  } finally {
    await sess.close();
  }
}

/// 提交 4399 账号密码。成功返回空串，失败返回错误描述。
///
/// 先试 `sec=0`（明文，实测可登录）；服务端回「密码错误」时再试 `sec=1`（CryptoJS AES）。
Future<String> ptlogin(
  HttpSession sess,
  String account,
  String password,
) async {
  var err = await _ptloginAttempt(sess, account, password, sec: '0');
  if (err == '密码错误') {
    final aesPassword = await cryptoJsAesEncrypt(password);
    err = await _ptloginAttempt(sess, account, aesPassword, sec: '1');
  }
  return err;
}

/// 一次 ptlogin 回包的结局（内部用）。
class _PtloginReply {
  const _PtloginReply.ok() : error = '', captcha = null;
  const _PtloginReply.error(this.error) : captcha = null;
  const _PtloginReply.captcha(this.captcha) : error = '';

  final String error;
  final LoginCaptcha? captcha;

  bool get ok => error.isEmpty && captcha == null;
}

Future<String> _ptloginAttempt(
  HttpSession sess,
  String account,
  String passwordField, {
  required String sec,
}) async {
  final body = encodeForm(buildPtloginParams(account, passwordField, sec: sec));

  // 1) 先访问登录框，拿 USESSIONID 并触发风控检测
  final frame = await sess.post(
    ptloginFrameUrl,
    body: body,
    headers: {'Content-Type': _formContentType},
  );
  final frameCaptcha = await _captchaFromReply(sess, account, frame.body);
  if (frameCaptcha != null) throw CaptchaRequired(frameCaptcha);

  // 2) 真正登录
  final done = await sess.post(
    ptloginLoginUrl,
    body: body,
    headers: {'Content-Type': _formContentType},
  );
  final reply = await _parseLoginReply(sess, account, done);
  if (reply.captcha != null) throw CaptchaRequired(reply.captcha!);
  return reply.error;
}

/// 把 4399 回包变成「成功 / 普通错误 / 要验证码」。
Future<_PtloginReply> _parseLoginReply(
  HttpSession sess,
  String account,
  HttpReply done,
) async {
  final text = done.body;

  // HTTP 202 = 4399 限流（zmBox LoginProxy.as:167 明确判定），优先于 body 文案
  if (done.status == 202) {
    return const _PtloginReply.error('请稍后再试（4399 限流）');
  }

  for (final bad in const ['密码错误', '账号不存在', '不正确', '验证码错误']) {
    if (text.contains(bad)) {
      if (bad == '验证码错误') {
        // 错误页通常会带一张新验证码；拿不到就当普通失败。
        final fresh = await _captchaFromReply(sess, account, text);
        if (fresh != null) return _PtloginReply.captcha(fresh);
      }
      return _PtloginReply.error(bad);
    }
  }
  // 限流回包（实测 202 + 纯文本），人话优先于「ptlogin HTTP 202」。
  if (text.contains('请稍后再试')) {
    return const _PtloginReply.error('请稍后再试（4399 限流）');
  }
  final captcha = await _captchaFromReply(sess, account, text);
  if (captcha != null) return _PtloginReply.captcha(captcha);
  // 与 Python 参考对齐：只认 200（`done.ok` 会把 202 这类 2xx 放过去）。
  if (done.status != 200) {
    throw LoginException('ptlogin HTTP ${done.status}');
  }
  // 200 不等于登录成功：没有 Pauth 时 user_auth 只会回 auth error。
  // 宁可这里如实报错，也不要拿到「假成功」再去撞 user_auth。
  if ((sess.cookies['Pauth'] ?? '').isEmpty) {
    return const _PtloginReply.error('登录态没有建立（没有 Pauth）');
  }
  return const _PtloginReply.ok();
}

/// 从回包 HTML 里取验证码；回包没有 `captchaId` 时再问一次 `verify.do`
///（浏览器里 username 失焦走的就是这条）。
Future<LoginCaptcha?> _captchaFromReply(
  HttpSession sess,
  String account,
  String body,
) async {
  var page = parseCaptchaPage(body);
  if (!page.hasCaptcha) {
    if (!looksLikeCaptcha(body) && !isCaptchaError(body)) return null;
    final resp = await sess.get(
      captchaVerifyUrl(account),
      headers: {'Referer': ptloginFrameUrl},
    );
    page = parseCaptchaPage(resp.body);
    if (!page.hasCaptcha) return null;
  }

  final id = page.captchaId!;
  var image = Uint8List(0);
  try {
    final resp = await sess.get(
      captchaImageUrl(id),
      headers: {'Referer': ptloginFrameUrl},
    );
    if (resp.raw.isNotEmpty) image = Uint8List.fromList(resp.raw);
  } on Object {
    // 取不到图仍可让人工看窗口里的图输入，不要因此中断登录。
  }
  return LoginCaptcha(
    captchaId: id,
    image: image,
    inputId: page.inputId ?? 'inputCaptcha',
    inputName: page.inputName ?? 'captcha',
    sessionId: page.sessionId,
    rawHtml: body,
  );
}

/// 带验证码重新提交账号密码。
Future<_PtloginReply> _submitCaptcha(
  HttpSession sess,
  String account,
  String password,
  LoginCaptcha challenge,
  String code,
) async {
  Future<_PtloginReply> attempt(String passwordField, String sec) async {
    final params = <String, String>{
      ...buildPtloginParams(account, passwordField, sec: sec),
      'sessionId': challenge.effectiveSessionId,
      challenge.inputName: code,
    };
    final done = await sess.post(
      ptloginLoginUrl,
      body: encodeForm(params),
      headers: {'Content-Type': _formContentType},
    );
    return _parseLoginReply(sess, account, done);
  }

  var reply = await attempt(password, '0');
  if (reply.error == '密码错误') {
    final aesPassword = await cryptoJsAesEncrypt(password);
    reply = await attempt(aesPassword, '1');
  }
  return reply;
}

/// 用登录态换游戏 token。
///
/// [account] 必须是**登录账号名**（Pauth 第二段），不是玩家输入的登录串：
/// 官方 `PlatformManager.resetToke()` 传的是 4399 登录事件给的 `_gameObj.name`；
/// 传错会回 `Error: user id error.` / `Error: auth error.`。
Future<String> userAuth(
  HttpSession sess,
  String account,
  int uid, {
  int gameId = zm5GameId,
}) async {
  final body = encodeForm(<String, String>{
    'gameId': '$gameId',
    'userName': account,
    'userId': '$uid',
  });
  final resp = await sess.post(
    userAuthUrl,
    body: body,
    headers: {
      'Content-Type': _formContentType,
      'User-Agent': airUserAgent,
      // Referer 走会话默认 www.4399.com/（与 Python user_auth 实测成功的一致）。
    },
  );
  // HTTP 202 = 4399 限流（zmBox LoginProxy.as:167）
  if (resp.status == 202) {
    throw const LoginException('请稍后再试（4399 限流）');
  }
  final text = resp.body.trim();
  if (looksLikeToken(text)) return text;
  throw LoginException('user_auth 失败：${clip(text, 200)}');
}

/// 完整登录链各步（每步可注入，测试用）。
typedef GetUidFn = Future<int> Function(String account);
typedef SilentLoginStep = Future<SilentLoginResult> Function(
  String account,
  String password,
);
typedef PtloginStep = Future<String> Function(
  HttpSession sess,
  String account,
  String password,
);
typedef RateLimitAskStep = Future<LoginWindowResult?> Function(
  String account,
  String password,
  LoginAskReason reason,
);
typedef UserAuthStep = Future<String> Function(
  HttpSession sess,
  String account,
  int uid,
);

/// 限流后的最终报错（用户放弃可见窗口时）。
///
/// **不给分钟级的假等待**：`tmp/zm5.log` 实测 4399 的冷却是秒级（一次被拒到
/// 出验证码页 9~11 秒），「等 1~2 分钟」是我们自己加的、没有依据。
const String rateLimitedLoginMessage = '4399 暂时不受理这次登录：等几秒再点一次「登录」，通常 2~3 次就能过';

/// 要验证码、自动识别和人工兜底都没完成时的报错。
const String verificationLoginMessage = '4399 需要输入验证码：自动识别没有通过，请再试一次（已取消）';

/// ptlogin 的限流文案（4399 回 202 纯文本「请稍后再试」）。
bool isRateLimitedLoginError(String err) => err.contains('请稍后再试');

/// 提交一次验证码的结局（可注入，单测用）。
class CaptchaAttemptResult {
  const CaptchaAttemptResult.ok() : error = '', next = null;
  const CaptchaAttemptResult.error(this.error) : next = null;
  const CaptchaAttemptResult.next(this.next) : error = '';

  final String error;
  final LoginCaptcha? next;

  bool get ok => error.isEmpty && next == null;
}

typedef CaptchaAttemptStep = Future<CaptchaAttemptResult> Function(
  HttpSession sess,
  String account,
  String password,
  LoginCaptcha challenge,
  String code,
);
typedef CaptchaRefreshStep = Future<LoginCaptcha?> Function(
  HttpSession sess,
  String account,
);

/// HTTP 通道过验证码的结局（带最后一次识别到的 code，日志摘要用）。
typedef HttpCaptchaOutcome = ({bool ok, String? code, int attempts, bool auto});

/// 完整登录链：**隐身 WebView → HTTP ptlogin → 限流询问**。
///
/// 与官方客户端对齐（DEV.md §0.2）：客户端基于 token 登录、token 只认
/// Cookie（`user_auth`），所以这里每一步的目标都是拿到 Cookie：
/// 1. **隐身 WebView**（真浏览器指纹、无窗口）——成功直接用；
/// 2. 不可用（运行时缺失/设置关闭/页面没起来）→ **HTTP ptlogin** 兜底；
/// 3. HTTP 202 限流 / 隐身直接报限流 → **询问式可见浏览器**
///    （用户点头才弹窗；放弃 → 抛限流异常）；
/// 3b. 隐身看到**验证码 / 滑块页** → 同样询问式可见浏览器（无窗口没人能输）；
/// 4. 凭据类失败（密码错误等）→ 直接抛，**不换通道**（P1：换通道≠重试，
///    但凭据错误换通道只会白撞风控）。
class LoginFlow {
  LoginFlow({
    GetUidFn? getUidFn,
    SilentLoginStep? silentFn,
    PtloginStep? ptloginFn,
    RateLimitAskStep? askFn,
    UserAuthStep? userAuthFn,
    CaptchaAttemptStep? captchaAttemptFn,
    CaptchaRefreshStep? captchaRefreshFn,
  }) : _getUidFn = getUidFn ?? getUid,
       _silentFn = silentFn ?? LoginBrowser.acquireSilent,
       _ptloginFn = ptloginFn ?? ptlogin,
       _askFn = askFn ?? _defaultAsk,
       _userAuthFn = userAuthFn ?? _defaultUserAuth,
       _captchaAttemptFn = captchaAttemptFn ?? _defaultCaptchaAttempt,
       _captchaRefreshFn = captchaRefreshFn ?? _defaultCaptchaRefresh;

  final GetUidFn _getUidFn;
  final SilentLoginStep _silentFn;
  final PtloginStep _ptloginFn;
  final RateLimitAskStep _askFn;
  final UserAuthStep _userAuthFn;
  final CaptchaAttemptStep _captchaAttemptFn;
  final CaptchaRefreshStep _captchaRefreshFn;

  static Future<CaptchaAttemptResult> _defaultCaptchaAttempt(
    HttpSession sess,
    String account,
    String password,
    LoginCaptcha challenge,
    String code,
  ) async {
    final reply = await _submitCaptcha(
      sess,
      account,
      password,
      challenge,
      code,
    );
    if (reply.ok) return const CaptchaAttemptResult.ok();
    if (reply.captcha != null) return CaptchaAttemptResult.next(reply.captcha);
    return CaptchaAttemptResult.error(reply.error);
  }

  static Future<LoginCaptcha?> _defaultCaptchaRefresh(
    HttpSession sess,
    String account,
  ) => _captchaFromReply(sess, account, 'login_captcha');

  static Future<String> _defaultUserAuth(
    HttpSession sess,
    String account,
    int uid,
  ) => userAuth(sess, account, uid);

  static Future<LoginWindowResult?> _defaultAsk(
    String account,
    String password,
    LoginAskReason reason,
  ) => LoginBrowser.acquireAfterRateLimit(account, password, reason);

  /// HTTP 通道自动过验证码：识别 → 提交 → 错了换一张，最多 5 次。
  ///
  /// `ok=true` = 登录态 Cookie 已经在 [sess] 里；失败时也带回最后一次 code，
  /// 让日志摘要能写清“验证码是什么、第几张、没通过”。
  Future<HttpCaptchaOutcome> _solveHttpCaptcha(
    HttpSession sess,
    String account,
    String password,
    LoginCaptcha initial, {
    Future<String?> Function(LoginCaptcha challenge)? manualCode,
  }) async {
    final auto = manualCode == null;
    var challenge = initial;
    String? lastCode;
    var lastAttempt = 0;
    // 4399 的图有时很难认（实测连续 3 张都可能认错）；一张失败会让服务端
    // 换一张新图，所以多给几次机会，仍然失败才转人工。
    for (var attempt = 1; attempt <= 5; attempt++) {
      lastAttempt = attempt;
      String? raw;
      if (manualCode != null) {
        raw = await manualCode(challenge);
      } else {
        if (!CaptchaSolver.available) {
          return (ok: false, code: lastCode, attempts: lastAttempt, auto: auto);
        }
        raw = await CaptchaSolver.solve(challenge.image);
      }
      final code = raw == null ? null : normalizeCaptchaCode(raw);
      if (code == null) {
        // 人工输入取消 → 不再换图；自动识别失败 → 换一张再试。
        if (manualCode != null) {
          return (ok: false, code: lastCode, attempts: lastAttempt, auto: auto);
        }
        final fresh = await _captchaRefreshFn(sess, account);
        if (fresh == null) {
          return (ok: false, code: lastCode, attempts: lastAttempt, auto: auto);
        }
        challenge = fresh;
        continue;
      }
      lastCode = code;
      final reply = await _captchaAttemptFn(
        sess,
        account,
        password,
        challenge,
        code,
      );
      if (reply.ok) {
        return (ok: true, code: code, attempts: attempt, auto: auto);
      }
      if (reply.next != null) {
        challenge = reply.next!;
        continue;
      }
      if (isCaptchaError(reply.error)) {
        final fresh = await _captchaRefreshFn(sess, account);
        if (fresh == null) {
          return (ok: false, code: lastCode, attempts: lastAttempt, auto: auto);
        }
        challenge = fresh;
        continue;
      }
      return (ok: false, code: lastCode, attempts: lastAttempt, auto: auto);
    }
    return (ok: false, code: lastCode, attempts: lastAttempt, auto: auto);
  }

  static LoginMeta _windowMeta(LoginWindowResult r) => (
    method: '窗口',
    captchaCode: r.captchaCode,
    captchaAttempts: r.captchaAttempts,
    captchaAuto: r.captchaAuto,
  );

  Future<LoginResult> run(String account, String password) async {
    final sess = HttpSession();
    LoginMeta? meta;
    try {
      var cookies = const <String, String>{};
      final silent = await _silentFn(account, password);
      switch (silent.status) {
        case SilentLoginStatus.success:
          cookies = silent.cookies;
          meta = (
            method: '隐身',
            captchaCode: silent.captchaCode,
            captchaAttempts: silent.captchaAttempts,
            captchaAuto: silent.captchaAuto,
          );
        case SilentLoginStatus.failed:
          throw LoginException('4399 登录失败：${silent.detail}');
        case SilentLoginStatus.rateLimited:
          // 隐身页已经看到限流 → 不要再发 HTTP 撞一次冷却。
          final asked = await _askFn(
            account,
            password,
            LoginAskReason.rateLimited,
          );
          if (asked == null) {
            throw const LoginException(rateLimitedLoginMessage);
          }
          cookies = asked.cookies;
          meta = _windowMeta(asked);
        case SilentLoginStatus.needsVerification:
          // 隐身窗口过不了验证码 → 交给可见窗口（账号密码会自动补好）。
          final verified = await _askFn(
            account,
            password,
            LoginAskReason.verification,
          );
          if (verified == null) {
            throw const LoginException(verificationLoginMessage);
          }
          cookies = verified.cookies;
          meta = _windowMeta(verified);
        case SilentLoginStatus.unavailable:
          try {
            final err = await _ptloginFn(sess, account, password);
            if (err.isNotEmpty) {
              if (isRateLimitedLoginError(err)) {
                final askedHttp = await _askFn(
                  account,
                  password,
                  LoginAskReason.rateLimited,
                );
                if (askedHttp == null) {
                  throw const LoginException(rateLimitedLoginMessage);
                }
                cookies = askedHttp.cookies;
                meta = _windowMeta(askedHttp);
              } else {
                throw LoginException('4399 登录失败：$err');
              }
            } else {
              meta = (
                method: 'HTTP',
                captchaCode: null,
                captchaAttempts: 0,
                captchaAuto: true,
              );
            }
          } on CaptchaRequired catch (e) {
            // 先自己认（HTTP 通道，不弹窗）；认不出来才转人工。
            var solved = await _solveHttpCaptcha(
              sess,
              account,
              password,
              e.challenge,
            );
            if (!solved.ok && CaptchaPrompt.available) {
              // 没有浏览器窗口的平台（安卓）：图片 + 输入框兜底。
              solved = await _solveHttpCaptcha(
                sess,
                account,
                password,
                e.challenge,
                manualCode: (challenge) =>
                    CaptchaPrompt.ask(challenge.image, hint: '4399 需要输入验证码'),
              );
            }
            if (!solved.ok) {
              final verified = await _askFn(
                account,
                password,
                LoginAskReason.verification,
              );
              if (verified == null) {
                throw const LoginException(verificationLoginMessage);
              }
              cookies = verified.cookies;
              meta = _windowMeta(verified);
            } else {
              meta = (
                method: 'HTTP',
                captchaCode: solved.code,
                captchaAttempts: solved.attempts,
                captchaAuto: solved.auto,
              );
            }
          }
      }
      for (final e in cookies.entries) {
        sess.setCookie(e.key, e.value);
      }
      // uid 从登录会话取（官方客户端同样来自 `UniLogin.getUid` / Pauth）。
      // 以前先按用户名查 `get_role_info`：那个接口不认部分账号（如昵称登录），
      // 会在提交密码前就把登录掐断。只有会话里没有可用 Pauth 时才回退。
      var uid = uidFromCookies(sess.cookies);
      var uidSource = 'Pauth';
      if (uid == null) {
        uidSource = 'cuid';
        try {
          uid = await _getUidFn(account);
        } on Object catch (e) {
          final detail = e is LoginException ? e.message : '$e';
          throw LoginException(
            '4399 登录成功，但登录会话里没有可用的 Pauth，备用 uid 查询也失败：$detail',
          );
        }
      }
      // userName 必须是**登录账号名**（Pauth 第二段），不是用户输入值；
      // 传错 `user_auth` 会回 `auth error.`（见 [authNameFromCookies]）。
      final authName = authNameFromCookies(sess.cookies);
      final token = await _userAuthFn(sess, authName ?? account, uid);
      return LoginResult(
        uid: uid,
        token: token,
        session: sess,
        meta: meta,
        uidSource: uidSource,
        nameSource: authName == null ? '输入' : 'Pauth',
      );
    } catch (_) {
      await sess.close();
      rethrow;
    }
  }
}

/// 完整登录：隐身/HTTP/询问登录链 → 从 Pauth 取 uid（缺省才回退查询）→ `userAuth`。
///
/// 实现细节与兜底顺序见 [LoginFlow]。
Future<LoginResult> login(String account, String password) =>
    LoginFlow().run(account, password);
