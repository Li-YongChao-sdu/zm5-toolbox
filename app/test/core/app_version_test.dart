import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:zm5/core/app_version.dart';

import '../gameinfo/repo_root.dart';

/// 程序版本号：**单一来源**是 `pubspec.yaml` 的 `version:`（构建/打包都用它）。
/// `kAppVersion` 是给 UI 显示的常量 —— 两边飘了就会出现「关于页写 1.0.0、
/// 安装包是 1.0.1」，所以这里钉死一致性。
void main() {
  /// `app/pubspec.yaml` 的原始文本（工作区根 → app/）。
  File pubspecFile() {
    final fromRoot = File(p.join(repoRoot().path, 'app', 'pubspec.yaml'));
    if (fromRoot.existsSync()) return fromRoot;
    return File('pubspec.yaml'); // 兜底：在 app/ 下直接跑
  }

  test('kAppVersion 形如 x.y.z（三段数字）', () {
    expect(kAppVersion, matches(RegExp(r'^\d+\.\d+\.\d+$')));
  });

  test('kAppVersion 与 pubspec.yaml 的 version 一致（剥掉 +build）', () {
    final text = pubspecFile().readAsStringSync();
    final m = RegExp(r'^version:\s*([^\s#]+)', multiLine: true).firstMatch(text);
    expect(m, isNotNull, reason: 'pubspec.yaml 里找不到 version: 行');
    final raw = m!.group(1)!;
    final name = raw.split('+').first.trim();
    expect(kAppVersion, name,
        reason: 'kAppVersion 必须等于 pubspec.yaml 的 version 主版本（+ 前那段）：'
            '两边不一致会导致安装包与「关于」显示不同版本');
  });
}
