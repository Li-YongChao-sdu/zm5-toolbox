/// 网络请求用的 User-Agent / Referer 常量（中立，**不依赖 auth 或 platform**）。
///
/// 从 `auth/http_session.dart` 下沉到这里：`game/session` 也要用 UA，
/// 但它不该 import `auth/`（分层：game 与 auth 是并列层）。
library;

/// 造梦西游5 客户端用的 UA（与 zmBox 保持一致）。
const String airUserAgent = '4399.air.wd|4399.zm5.air';

/// 浏览器 UA（4399 登录接口用）。
const String browserUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

/// 4399 要求的 Referer（对齐 Python `Session.request`）。
/// **不带它，ptlogin/login.do 会回 202「请稍后再试」——实测判别见 tool/probe_ptlogin.dart。**
const String browserReferer = 'https://www.4399.com/';
