/// 纯文本脱敏：给**日志**用。
///
/// 日志和导出是两条落地路径：导出走结构化删除（`redactJson`），日志是自由文本，
/// 只能靠正则把凭据形状抹掉。两边共用同一份「什么算身份」的认知（`droppedKeys`），
/// 但手段不同 —— 日志里删字段没法删，只能打码。
library;

import 'keys.dart';

final List<RegExp> _secretKeys = <RegExp>[
  RegExp(
    r'''(password|passwd|pwd|secret|authorization)\s*["']?\s*[:=]\s*["']?[^&\s"',}]+''',
    caseSensitive: false,
  ),
  RegExp(
    r'''(token|cookie|sign|sig|key|session)\s*["']?\s*[:=]\s*["']?[^&\s"',}]+''',
    caseSensitive: false,
  ),
];

/// token 形如 `1711481427|yrcaaaaaa|boxer_721395064pc|1790667873741|b866...`
final RegExp _tokenShape =
    RegExp(r'''\b\d{6,}\|[^\s"']{4,}\|[^\s"']{3,}\|\d{10,}\|[0-9a-f]{16,}''');

/// 把 [input] 里的凭据替换成 `***`。
String redactCredentials(String input) {
  if (input.isEmpty) return input;
  var out = input.replaceAllMapped(
    _tokenShape,
    (match) => '${match.group(0)!.split('|').first}|****|****|****|****',
  );
  for (final re in _secretKeys) {
    out = out.replaceAllMapped(re, (match) => '${match.group(1)!}=***');
  }
  return out;
}

/// 把 `43.143.246.102` 打成 `43.143.*.*`。
///
/// 抓包导出的 `endpoints` 里带着真实服务器地址：留着能看出「是不是同一个机房」，
/// 但也足够拼出完整地址，所以默认遮掉后两段。回环地址保留原样 ——
/// `127.0.0.1:13010` 是中继自己，不是隐私。
String maskHost(String host, {RedactionMode mode = RedactionMode.standard}) {
  if (mode == RedactionMode.off) return host;
  final parts = host.split('.');
  if (parts.length != 4) return host;
  if (parts[0] == '127' || parts[0] == '0') return host;
  return '${parts[0]}.${parts[1]}.*.*';
}
