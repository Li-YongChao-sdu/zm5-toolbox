import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../domain/template.dart';
import '../../../platform/template_files.dart';
import '../../../services/template_service.dart';
import '../toast.dart';

/// 导出一个模板：用户模板就是把落盘那个文件**拷出去**（文件名同落盘名）。
Future<void> exportTemplate(
  BuildContext context,
  TemplateService svc,
  TemplateDocument doc,
) async {
  final f = svc.exportFile(doc);
  final path = await saveTemplateFile(
    suggestedName: f.fileName,
    content: f.content,
  );
  if (!context.mounted) return;
  if (path == null) return;
  showTopToast(context, '已导出到 $path');
}

/// 一次导出多个模板（每个一个文件）：只选一次目录，全部写进去。
/// 返回实际写出的个数。
Future<int> exportTemplates(
  BuildContext context,
  TemplateService svc,
  Iterable<TemplateDocument> docs,
) async {
  final files = <({String fileName, String content})>[
    for (final d in docs) svc.exportFile(d),
  ];
  final paths = await exportTemplateDirectory(files: files);
  final n = paths.length;
  if (!context.mounted) return n;
  if (n > 0) {
    final where = p.dirname(paths.first);
    showTopToast(context, '已导出 $n 个模板到 $where');
  }
  return n;
}

/// 选文件并解析（坏文件跳过并提示）；返回解析成功的文档。
Future<List<TemplateDocument>> importTemplates(
  BuildContext context,
  TemplateService svc,
) async {
  final texts = await pickTemplateFiles();
  if (texts.isEmpty) return const <TemplateDocument>[];
  final docs = <TemplateDocument>[];
  var bad = 0;
  for (final t in texts) {
    try {
      docs.add(svc.parseImport(t));
    } on Object {
      bad++;
    }
  }
  if (!context.mounted) return docs;
  if (bad > 0) {
    showTopToast(context, '$bad 个文件不是合法的模板 JSON，已跳过', danger: true);
  }
  return docs;
}
