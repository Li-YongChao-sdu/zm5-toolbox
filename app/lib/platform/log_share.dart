/// 安卓日志导出分享（A3：平台差异收口在 platform/）。
library;

import 'package:flutter/services.dart';

/// 日志分享通道（原生侧 MainActivity 用 FileProvider + ACTION_SEND 实现）。
const MethodChannel _channel = MethodChannel('zm5/logshare');

/// 把日志文件（含上一份 `.1`）交给系统分享面板（微信 / QQ / 邮件等）。
///
/// [path] 当前日志路径；[prevPath] 上一份日志路径（可为 null）；
/// [version] 应用版本号（写进日志头部，原生侧不生成 BuildConfig）。
/// 成功返回 true；文件不存在 / 通道失败返回 false。不抛异常。
Future<bool> shareLogFile({
  required String path,
  String? prevPath,
  String? version,
}) async {
  try {
    final ok = await _channel.invokeMethod<bool>(
      'shareLog',
      <String, Object?>{
        'path': path,
        'prevPath': prevPath,
        'version': version,
      },
    );
    return ok ?? false;
  } on Object {
    return false;
  }
}
