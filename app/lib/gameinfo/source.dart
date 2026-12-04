/// 配置来源的网络层：**只读**，不碰游戏协议。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'version.dart';

/// 取配置时的失败（网络 / 防盗链 / 格式）。
class GameInfoException implements Exception {
  const GameInfoException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 单次请求的下载进度回调（`total` 为 -1 表示服务端没给 `Content-Length`）。
typedef DownloadProgress = void Function(int received, int total);

class GameInfoSource {
  GameInfoSource({HttpClient? client, this.timeout = const Duration(seconds: 60)})
      : _client = client ?? HttpClient() {
    _client.userAgent = _userAgent;
  }

  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  final HttpClient _client;
  final Duration timeout;

  /// GET 一个 URL 并返回全部字节。
  ///
  /// 一律带 `Referer`（防盗链）；`sda.4399.com` 的 `.swf` 不带会返回一个
  /// 23,832 字节的通用存根，调用方用 [expectSwf] 兜住。
  Future<Uint8List> get(String url, {DownloadProgress? onProgress}) async {
    final uri = Uri.parse(url);
    HttpClientRequest? request;
    try {
      request = await _client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.refererHeader, kReferer);
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw GameInfoException('HTTP ${response.statusCode}：$url');
      }
      final total = response.contentLength;
      final bytes = BytesBuilder(copy: false);
      var received = 0;
      await for (final chunk in response.timeout(timeout)) {
        bytes.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      return bytes.takeBytes();
    } on Object {
      // 超时 / 失败：**主动 abort**，别把半开的连接留到 `dispose` 才收。
      request?.abort();
      rethrow;
    }
  }

  /// GET 文本（HTML / XML）。**按 UTF-8 解码**（页面有中文，`fromCharCodes`
  /// 会把多字节拆成乱码）。
  Future<String> getText(String url) async =>
      utf8.decode(await get(url), allowMalformed: true);

  /// 校验拿到的是**真的 SWF**（不是防盗链存根）。
  static void expectSwf(Uint8List bytes, String url) {
    if (bytes.length == kHotlinkStubLength) {
      throw GameInfoException('防盗链存根（Referer 未生效）：$url');
    }
    if (bytes.length < 8) {
      throw GameInfoException('SWF 太短：$url');
    }
    final magic = String.fromCharCodes(bytes, 0, 3);
    if (magic != 'FWS' && magic != 'CWS' && magic != 'ZWS') {
      throw GameInfoException('不是 SWF（魔数 $magic）：$url');
    }
  }

  void close() => _client.close(force: true);
}
