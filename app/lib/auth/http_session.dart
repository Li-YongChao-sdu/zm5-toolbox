import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/user_agents.dart';

export '../core/user_agents.dart';

/// 一次 HTTP 应答。
class HttpReply {
  const HttpReply({
    required this.status,
    required this.body,
    required this.headers,
    this.raw = const <int>[],
  });

  final int status;
  final String body;
  final Map<String, List<String>> headers;

  /// 原始响应字节（诊断 / 解压用；[body] 是它的 UTF-8 硬解结果）。
  final List<int> raw;

  String? header(String name) {
    final v = headers[name.toLowerCase()] ?? headers[name];
    return (v == null || v.isEmpty) ? null : v.first;
  }

  bool get ok => status >= 200 && status < 300;
}

/// 带 Cookie 的 4399 HTTP 会话。
///
/// `HttpClient` 本身不管理 Cookie，这里手写一个小 jar（并**手动跟随重定向**，
/// 这样每一跳的 `Set-Cookie` 都能进 jar，行为对齐 Python 的 `HTTPCookieProcessor`）。
class HttpSession {
  HttpSession({
    HttpClient? client,
    this.userAgent = browserUserAgent,
    this.referer = browserReferer,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? HttpClient() {
    _client.autoUncompress = false;
    _client.connectionTimeout = const Duration(seconds: 20);
  }

  final HttpClient _client;
  String userAgent;
  String referer;

  /// 单次请求的整体超时（连接 + 回包 + 读完）。官方/参考实现是 30s；
  /// **没有它，服务端接受连接后不回包会让这一步无限挂起**（登录/删档卡死）。
  final Duration timeout;

  /// Cookie jar（按域 / 路径 / 过期存取）—— 对齐浏览器 cookie 库与 Python
  /// `CookieJar`。老实现是扁平的 `name→value`：把**所有** Cookie 发给**每个** host
  /// （登录用的 `USESSIONID` 会被发到 `save.api.4399.com`），且只看空值、不过期。
  final Map<String, _CookieEntry> _jar = <String, _CookieEntry>{};

  /// 当前 Cookie **原始值**（诊断 / 落盘 / 手动重灌用；展示前须自行脱敏）。
  ///
  /// 同名 Cookie 可能有多个域，这里按入库顺序取先入的那条 —— 仅用于展示与落盘。
  Map<String, String> get cookies => Map.unmodifiable(<String, String>{
        for (final e in _jar.values) e.name: e.value,
      });

  /// 手动灌入一条 Cookie（账号里存的 `webCookies` 重灌走这里）。
  ///
  /// 无域信息 → 作**泛域**处理（发给所有 host）：这类是我们自己落盘的 4399 登录
  /// Cookie，行为与老实现一致。
  void setCookie(String name, String value) {
    final e = _CookieEntry(
      name: name,
      value: value,
      domain: '',
      path: '/',
      expiresAt: null,
      hostOnly: false,
      wildcard: true,
    );
    _jar[e.key] = e;
  }

  /// 组装应发给 [url] 的 `Cookie` 头（按域 / 路径匹配；过期即淘汰）。
  String _cookieHeaderFor(Uri url) {
    final now = DateTime.now();
    final parts = <String>[];
    for (final e in _jar.values.toList()) {
      if (e.expiresAt != null && !e.expiresAt!.isAfter(now)) {
        _jar.remove(e.key);
        continue;
      }
      if (!e.matches(url)) continue;
      parts.add('${e.name}=${e.value}');
    }
    return parts.join('; ');
  }

  void _storeCookie(Uri url, Cookie c) {
    final rawDomain = c.domain ?? '';
    final hostOnly = rawDomain.isEmpty;
    final domain = hostOnly
        ? url.host.toLowerCase()
        : rawDomain.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    final path = (c.path == null || c.path!.isEmpty) ? '/' : c.path!;
    DateTime? expires;
    final maxAge = c.maxAge;
    if (maxAge != null) {
      expires = DateTime.now().add(Duration(seconds: maxAge));
    } else if (c.expires != null) {
      expires = c.expires;
    }
    final e = _CookieEntry(
      name: c.name,
      value: c.value,
      domain: domain,
      path: path,
      expiresAt: expires,
      hostOnly: hostOnly,
      wildcard: false,
    );
    _jar[e.key] = e;
  }

  void _removeCookie(String host, String name) {
    _jar.removeWhere((_, e) => e.name == name && e.domainMatches(host));
  }

  Future<HttpReply> get(String url, {Map<String, String> headers = const {}}) =>
      _send('GET', url, null, headers);

  Future<HttpReply> post(
    String url, {
    Object? body,
    Map<String, String> headers = const {},
  }) =>
      _send('POST', url, body, headers);

  Future<HttpReply> _send(
    String method,
    String url,
    Object? body,
    Map<String, String> extra,
  ) async {
    var current = Uri.parse(url);
    for (var hop = 0; hop < 8; hop++) {
      final req = await _client.openUrl(method, current).timeout(timeout);
      req.followRedirects = false;
      // 线格式对齐 Python urllib（实测对齐前 4399 风控更易回 202）：Title-Case 头名、
      // Accept-Encoding: identity（dart 默认发 gzip —— 这也是 user_auth
      // 曾吐 gzip 二进制的根因）、不发 Accept、Connection: close。
      final port = current.port;
      final host = current.host.contains(':')
          ? '[${current.host}]'
          : current.host;
      final hostValue = port == 80 || port == 443 ? host : '$host:$port';
      req.headers
        ..set('Host', hostValue, preserveHeaderCase: true)
        ..set('User-Agent', userAgent, preserveHeaderCase: true)
        ..set('Referer', referer, preserveHeaderCase: true)
        ..set('Accept-Encoding', 'identity', preserveHeaderCase: true)
        ..set('Connection', 'close', preserveHeaderCase: true);
      final cookieHeader = _cookieHeaderFor(current);
      if (cookieHeader.isNotEmpty) {
        req.headers.set('Cookie', cookieHeader, preserveHeaderCase: true);
      }
      extra.forEach(
          (k, v) => req.headers.set(k, v, preserveHeaderCase: true));

      if (body != null) {
        final bytes = body is List<int> ? body : utf8.encode('$body');
        req.headers.set('Content-Length', bytes.length,
            preserveHeaderCase: true);
        req.add(bytes);
      }

      final resp = await req.close().timeout(timeout);
      final payload = await resp
          .fold<List<int>>(<int>[], (a, b) => a..addAll(b))
          .timeout(timeout);

      for (final c in resp.cookies) {
        if (c.value.isEmpty) {
          _removeCookie(current.host, c.name);
        } else {
          _storeCookie(current, c);
        }
      }

      final status = resp.statusCode;
      if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308) {
        final loc = resp.headers.value(HttpHeaders.locationHeader);
        if (loc == null) break;
        current = current.resolve(loc);
        continue;
      }

      final headers = <String, List<String>>{};
      resp.headers.forEach((name, values) {
        headers[name.toLowerCase()] = values;
      });

      // 服务端（save.api.4399.com 等）会**无条件**回 gzip，而我们为了和
      // Python 参考实现对齐（urllib 不发 Accept-Encoding）关了 autoUncompress，
      // 所以这里手动解压，否则 body 是二进制（App 弹窗里的 □◇ 就是没解压）。
      var data = payload;
      final ce = resp.headers.value(HttpHeaders.contentEncodingHeader) ?? '';
      final looksGzip = data.length >= 2 && data[0] == 0x1F && data[1] == 0x8B;
      if (ce.contains('gzip') || looksGzip) {
        try {
          data = gzip.decode(data);
        } on Object {
          // 解不开就保持原样：按原始字节走，交给上层判定
        }
      }

      return HttpReply(
        status: status,
        body: utf8.decode(data, allowMalformed: true),
        headers: headers,
        raw: payload,
      );
    }
    throw const HttpException('重定向次数过多');
  }

  Future<void> close() async {
    try {
      _client.close(force: true);
    } on Object {
      /* ignore */
    }
  }
}

/// 一条 Cookie（含作用域与过期）。
class _CookieEntry {
  _CookieEntry({
    required this.name,
    required this.value,
    required this.domain,
    required this.path,
    required this.expiresAt,
    required this.hostOnly,
    required this.wildcard,
  });

  final String name;
  final String value;

  /// 小写、无前导点；[wildcard] 时无意义。
  final String domain;
  final String path;
  final DateTime? expiresAt;

  /// `true` = 只发给精确 host（Set-Cookie 没带 Domain 时的默认）。
  final bool hostOnly;

  /// `true` = 泛域（手动 `setCookie` 灌入的，发给所有 host）。
  final bool wildcard;

  String get key => '${wildcard ? '*' : domain}|$path|$name';

  bool domainMatches(String host) {
    if (wildcard) return true;
    final h = host.toLowerCase();
    return hostOnly ? h == domain : (h == domain || h.endsWith('.$domain'));
  }

  bool pathMatches(String requestPath) {
    if (path == '/') return true;
    final p = requestPath.isEmpty ? '/' : requestPath;
    return p == path || p.startsWith(path.endsWith('/') ? path : '$path/');
  }

  bool matches(Uri url) => domainMatches(url.host) && pathMatches(url.path);
}
