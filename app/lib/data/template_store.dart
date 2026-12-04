import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../domain/template.dart';

/// 模板的落盘目录（**一类一目录、一个模板一个文件**）。
///
/// ```
/// <数据目录>/templates/
///   plans/<名称>.json       方案模板
///   defaults/<名称>.json    默认值模板（用户自建）
/// ```
///
/// * 文件名 = 模板名称（非法字符换成 `_`；重名时补 `-1`、`-2`…），打开目录就能认出来；
/// * 文件内容 = 导出用的同一种信封（`TemplateDocument.toJson()`），
///   所以「导出」不需要另做转换，**拷贝这个文件**就行；
/// * 内置模板不在这里 —— 它们是随包发布的只读资产，放在
///   `assets/templates/defaults/` 目录下（一个文件一个模板），由 bootstrap 扫描加载。
///
/// 写入走 `tmp + rename`（与 `JsonStore` 同一套原子替换思路），避免半截文件。
class TemplateStore {
  TemplateStore(this.rootDir, {String? tmpDir})
    : tmpDir = tmpDir ?? rootDir;

  /// `<数据目录>/templates`。
  final String rootDir;

  /// 写盘暂存目录（`.tmp` 落这里，写完 rename 回目标文件）。
  final String tmpDir;

  Directory dirOf(TemplateKind kind) =>
      Directory(p.join(rootDir, kind == TemplateKind.plan ? 'plans' : 'defaults'));

  /// 某类模板的全部已落盘信封（按文件名排序）。
  ///
  /// 读不到的坏文件跳过（不因一个手改坏的文件让整页打不开）。
  List<Map<String, Object?>> all(TemplateKind kind) {
    final dir = dirOf(kind);
    if (!dir.existsSync()) return const <Map<String, Object?>>[];
    final files = <File>[
      for (final e in dir.listSync())
        if (e is File && e.path.endsWith('.json')) e,
    ]..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    final out = <Map<String, Object?>>[];
    for (final f in files) {
      try {
        final decoded = jsonDecode(f.readAsStringSync());
        if (decoded is Map) out.add(Map<String, Object?>.from(decoded));
      } on Object {
        // 坏文件跳过（用户手改坏时不阻断整页）。
      }
    }
    return out;
  }

  /// 名称是否已被同类模板占用（[exceptId] = 改名时排除自己）。
  bool nameTaken(TemplateKind kind, String name, {String? exceptId}) {
    final want = _safe(name);
    for (final j in all(kind)) {
      final id = '${j['id']}';
      if (id == exceptId) continue;
      if (_safe('${j['name'] ?? ''}') == want) return true;
    }
    return false;
  }

  /// 写入 / 覆盖一个模板：**按 id 认人，按名称命名文件**；改名会移动文件。
  Future<void> put(TemplateKind kind, Map<String, Object?> json) async {
    final id = '${json['id']}';
    final name = '${json['name'] ?? ''}';
    dirOf(kind).createSync(recursive: true);
    final old = _fileById(kind, id);
    final target = _targetPath(kind, name, id: id);
    final tmp = File(p.join(tmpDir, '${p.basename(target)}.tmp'));
    await tmp.parent.create(recursive: true);
    await tmp.writeAsString(jsonEncode(json), flush: true);
    try {
      await tmp.rename(target);
    } on Object {
      // Windows 上目标被占用时 rename 会失败 → 退化成直接覆盖写。
      await File(target).writeAsString(jsonEncode(json), flush: true);
      try {
        await tmp.delete();
      } on Object {
        /* 无所谓 */
      }
    }
    if (old != null && old != target) {
      try {
        await File(old).delete();
      } on Object {
        /* 删不掉就留着（下次读会因 id 冲突取先读到的） */
      }
    }
  }

  /// 某模板的落盘原文与文件名（导出时直接拷这份文件，不再另做转换）。
  ({String fileName, String content})? fileOf(TemplateKind kind, String id) {
    final path = _fileById(kind, id);
    if (path == null) return null;
    try {
      return (fileName: p.basename(path), content: File(path).readAsStringSync());
    } on Object {
      return null;
    }
  }

  /// 按 id 删除；找不到 → 什么都不做。
  Future<void> remove(TemplateKind kind, String id) async {
    final f = _fileById(kind, id);
    if (f == null) return;
    try {
      await File(f).delete();
    } on Object {
      /* 删不掉就算了 */
    }
  }

  /// 列出模板文件（含内容，用于按 id 找文件）。
  Iterable<File> _files(TemplateKind kind) {
    final dir = dirOf(kind);
    if (!dir.existsSync()) return const <File>[];
    return dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'));
  }

  String? _fileById(TemplateKind kind, String id) {
    for (final f in _files(kind)) {
      try {
        final decoded = jsonDecode(f.readAsStringSync());
        if (decoded is Map && '${decoded['id']}' == id) return f.path;
      } on Object {
        /* 坏文件跳过 */
      }
    }
    return null;
  }

  /// 目标文件路径：`<dir>/<名称>.json`；被别的 id 占了就补 `-1`、`-2`…
  String _targetPath(TemplateKind kind, String name, {required String id}) {
    final base = _safe(name);
    var path = p.join(dirOf(kind).path, '$base.json');
    var n = 1;
    while (true) {
      final owner = _idOfPath(path);
      if (owner == null || owner == id) return path;
      path = p.join(dirOf(kind).path, '$base-$n.json');
      n++;
    }
  }

  String? _idOfPath(String path) {
    try {
      final decoded = jsonDecode(File(path).readAsStringSync());
      if (decoded is Map) return '${decoded['id']}';
    } on Object {
      /* 读不到 / 坏文件 = 当作没占用（覆盖写） */
    }
    return null;
  }

  /// 文件名安全化（与导出文件名同一规则）。
  String _safe(String name) {
    final s = name.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return s.isEmpty ? 'template' : s;
  }
}
