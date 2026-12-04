/// 模板文件的导入 / 导出（A3：平台差异收口在 platform/）。
///
/// * 导入：系统文件选择器多选，读文本（桌面 / 移动都支持 `openFiles`）。
/// * 导出：桌面走「另存为」；移动端系统保存框不支持时，落到应用数据目录
///   `<data>/exports/`（路径回给界面提示）。
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;

import 'paths.dart';

const XTypeGroup _jsonType = XTypeGroup(
  label: '模板 JSON',
  extensions: <String>['json'],
);

/// 选一个或多个模板文件，返回读到的文本（取消 = 空列表）。
Future<List<String>> pickTemplateFiles() async {
  final files = await openFiles(acceptedTypeGroups: <XTypeGroup>[_jsonType]);
  final out = <String>[];
  for (final f in files) {
    out.add(await f.readAsString());
  }
  return out;
}

/// 保存一个模板文件。
///
/// 返回保存的位置（给界面提示）；用户取消 → null。
Future<String?> saveTemplateFile({
  required String suggestedName,
  required String content,
}) async {
  try {
    final loc = await getSaveLocation(
      suggestedName: suggestedName,
      acceptedTypeGroups: <XTypeGroup>[_jsonType],
    );
    if (loc == null) return null;
    final file = File(loc.path);
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
    return file.path;
  } on Object {
    // 移动端没有「另存为」实现（Android 插件未提供）：退到应用数据目录。
    final dir = Directory(p.join(await dataDir(), 'exports'));
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, suggestedName));
    await file.writeAsString(content);
    return file.path;
  }
}

/// **一次导出多个模板**：只弹一次「选目录」，每个模板在目录里各写一个文件。
///
/// 文件名取 [files] 里的名字；同名自动加 `(2)`、`(3)` 后缀，绝不覆盖已有文件。
/// 返回实际写出的路径（取消 = 空列表）。
Future<List<String>> exportTemplateDirectory({
  required List<({String fileName, String content})> files,
}) async {
  final dirPath = await getDirectoryPath(confirmButtonText: '导出到此处');
  if (dirPath == null) return const <String>[];
  final dir = Directory(dirPath);
  await dir.create(recursive: true);
  final used = <String>{};
  final out = <String>[];
  for (final f in files) {
    final base = p.basenameWithoutExtension(f.fileName);
    var name = '${base.isEmpty ? 'template' : base}.json';
    var i = 2;
    while (!used.add(name)) {
      name = '${base.isEmpty ? 'template' : base}($i).json';
      i++;
    }
    final file = File(p.join(dir.path, name));
    await file.writeAsString(f.content);
    out.add(file.path);
  }
  return out;
}
