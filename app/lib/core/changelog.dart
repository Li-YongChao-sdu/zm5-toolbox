/// 历史更新日志（面向用户的版本说明，内置在 `assets/changelog.json`）。
///
/// 纯 Dart（不依赖 Flutter）：从 [assetReader] 读内置资产，解析成 [Release]。
/// **坏输入一律降级成空列表** —— 更新日志是锦上添花，读不出来不能让设置页崩。
library;

import 'dart:convert';

import 'asset_reader.dart';

/// 内置更新日志的资产路径。
const String kChangelogAsset = 'assets/changelog.json';

/// 一个版本的更新说明。**分三节**：新增功能 / bug修复 / 功能优化。
class Release {
  const Release({
    required this.version,
    required this.date,
    required this.title,
    this.features = const <String>[],
    this.fixes = const <String>[],
    this.improvements = const <String>[],
  });

  /// 版本号，形如 `1.0.0`（精确到三段）。
  final String version;

  /// 发布日期（`yyyy-MM-dd`，取自真实提交日期）。
  final String date;

  /// 一句话概括。
  final String title;

  /// 新增了什么功能。
  final List<String> features;

  /// 修了哪些问题（写「之前怎样 → 现在怎样」）。
  final List<String> fixes;

  /// 已有功能哪里变好用了。
  final List<String> improvements;

  /// 三节一共多少条。
  int get totalCount => features.length + fixes.length + improvements.length;
}

/// JSON 文本 → 版本列表（保持文件里的顺序：新 → 旧）。
///
/// 逐条容错：字段缺失/类型不符的条目**跳过**，不影响其余条目。
List<Release> parseChangelog(String text) {
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map) return const <Release>[];
    final raw = decoded['releases'];
    if (raw is! List) return const <Release>[];

    final out = <Release>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final version = e['version'];
      final date = e['date'];
      final title = e['title'];
      if (version is! String || version.trim().isEmpty) continue;
      if (date is! String || date.trim().isEmpty) continue;
      if (title is! String || title.trim().isEmpty) continue;

      out.add(Release(
        version: version.trim(),
        date: date.trim(),
        title: title.trim(),
        features: _stringList(e['features']),
        fixes: _stringList(e['fixes']),
        // 旧版本写的是扁平 items（一堆分不清是新增还是修复），一律算「功能优化」。
        improvements: List<String>.unmodifiable(
          [..._stringList(e['improvements']), ..._stringList(e['items'])],
        ),
      ));
    }
    return List<Release>.unmodifiable(out);
  } on Object {
    return const <Release>[];
  }
}

/// 取一节：不是数组 / 元素不是非空字符串 → 空列表（不让设置页崩）。
List<String> _stringList(Object? raw) {
  if (raw is! List) return const <String>[];
  final out = <String>[];
  for (final i in raw) {
    if (i is String && i.trim().isNotEmpty) out.add(i.trim());
  }
  return List<String>.unmodifiable(out);
}

/// 读内置资产并解析（读不到就空列表）。
Future<List<Release>> loadChangelog() async {
  try {
    return parseChangelog(await readAsset(kChangelogAsset));
  } on Object {
    return const <Release>[];
  }
}
