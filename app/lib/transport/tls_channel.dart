import 'dart:async';
import 'dart:io';

/// TLS 通道：**与官方一致，握手不发 SNI**。
///
/// 官方客户端的 TLS 实现（`com/hurlant/crypto/tls/TLSEngine.as`）握手时不带任何
/// extension —— 也就是**不发 SNI**。我们同样不传 `host`，让 Dart 不发 SNI。
///
/// 历史：早先按「IP 第三段」自造 `g<三段>.zm5.3304399.net` 当 SNI，源码里查无依据，
/// 现按官方去掉（`sni` 形参保留仅为不改调用方签名，当前未使用）。
abstract final class TlsChannel {
  /// 连接 [host]:[port]（不再使用 [sni]）。
  ///
  /// 服务端是自签/域名不匹配证书，故 `onBadCertificate` 放行（与官方客户端一致）。
  static Future<SecureSocket> connect({
    required String host,
    required int port,
    String? sni,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final raw = await Socket.connect(host, port, timeout: timeout);
    try {
      // 不传 `host:` = 不发 SNI（与官方一致）；证书校验由 onBadCertificate 放行。
      final secure = await SecureSocket.secure(
        raw,
        onBadCertificate: (_) => true,
      ).timeout(timeout);
      return secure;
    } catch (_) {
      raw.destroy();
      rethrow;
    }
  }
}
