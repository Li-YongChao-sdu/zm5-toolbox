import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// **UI 风格约束**（文档：`docs/UI-STYLE.md`）。
///
/// 与 `arch_test.dart` 同一套做法：只**读源码文本**做断言，不用 analyzer 插件
/// —— 违反了 `flutter test` 立刻红，不用等真跑那一刻。
///
/// 每条规则 ↔ 文档里的一个条目（见每条 `test` 的注释），**一一对应**：
/// 文档说「只能这样写」，这里就守「别的写法会红」。
void main() {
  final uiDir = Directory('lib/ui');
  final files = uiDir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  if (files.isEmpty) {
    fail('找不到 lib/ui 下的源码：本测试必须从 `app/` 目录运行');
  }

  String rel(File f) => f.path.replaceAll(r'\', '/');
  String name(File f) => f.uri.pathSegments.last;

  /// 去掉注释后的代码文本。
  ///
  /// 为什么必须去注释：文档 / 注释里会**引用** `SnackBar`、`IconButton(` 这些
  /// 字样（「替代 showSnackBar」之类），不去注释就会把自己写成违例。
  final code = <String, String>{
    for (final f in files) rel(f): _stripComments(f.readAsStringSync()),
  };

  /// 规则一行的扫描结果，收集成 `文件: 命中内容`。
  List<String> scan(RegExp re, {Set<String> allowFiles = const {}}) {
    final bad = <String>[];
    for (final f in files) {
      final file = name(f);
      if (allowFiles.contains(file)) continue;
      for (final m in re.allMatches(code[rel(f)]!)) {
        bad.add('${rel(f)} → ${m.group(0)!.trim()}');
      }
    }
    return bad;
  }

  /// 同上，但要求命中处**前面不是标识符字符**（`zm5IconButton(` 不算 `IconButton(`）。
  List<String> scanIdent(RegExp re, {Set<String> allowFiles = const {}}) {
    final bad = <String>[];
    for (final f in files) {
      final file = name(f);
      if (allowFiles.contains(file)) continue;
      final text = code[rel(f)]!;
      for (final m in re.allMatches(text)) {
        if (m.start > 0 && _isWordChar(text.codeUnitAt(m.start - 1))) continue;
        bad.add('${rel(f)} → ${m.group(0)!.trim()}');
      }
    }
    return bad;
  }

  // ---------------------------------------------------------------------------
  // UI-1 瞬态反馈只走「顶部轻提示」
  // ---------------------------------------------------------------------------

  test('UI-1 禁止 SnackBar：ui/ 下不得出现 showSnackBar / SnackBar(', () {
    // 文档 §瞬态反馈：底部的 SnackBar 会**盖住日志面板**（用户反馈），
    // 全程序一律改用 `showTopToast`。三种渠道的边界见文档。
    final bad = scan(RegExp(r'showSnackBar|SnackBar\('));
    expect(bad, isEmpty,
        reason: '底部浮层会盖住日志面板 —— 改用 ui/widgets/toast.dart 的 showTopToast：\n'
            '${bad.join('\n')}');
  });

  test('UI-2 轻提示只有一个出处：toast.dart 之外不得自己造 OverlayEntry', () {
    // 文档 §瞬态反馈：样式 / 位置 / 时长**只能**来自 toast.dart 一处，
    // 否则「位置一致」立刻破功（用户原话：位置一致）。
    final bad = scan(RegExp(r'OverlayEntry\('), allowFiles: {'toast.dart'});
    expect(bad, isEmpty,
        reason: '轻提示的样式与位置必须单点（ui/widgets/toast.dart）：\n${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-3 设计令牌
  // ---------------------------------------------------------------------------

  test('UI-3 颜色走令牌：ui/ 下禁止 Colors.<具名色> 与 Color(0x…)（白名单 Colors.transparent）', () {
    // 文档 §设计令牌：颜色走 `context.zc.*` / 主题色 / `tokens.dart`。
    // 为什么拦 `Colors.<具名色>`：具名色不跟随明暗主题，深色底上用 `Colors.black54`
    // 直接看不见。
    // 为什么现在还要拦 `Color(0x…)`：具名色只是「一眼能看出的硬编码」，本轮之前的
    // 硬编码色正是以 `Color(0xFF…)` 的数字写法从这条断言漏过去的 —— 两种写法都脱离
    // 主题，必须一起守。色值唯一事实源是 tokens.dart（语义色）/ theme.dart（主题）。
    const allowFiles = {'tokens.dart', 'theme.dart'};
    final bad = <String>[];
    for (final f in files) {
      final text = code[rel(f)]!;
      // ① `Colors.<具名色>`：`Zm5Colors.dark` 这种是自己类名的一部分，不算；
      //    `Colors.transparent` 白名单（透明本身不是颜色）。
      for (final m in RegExp(r'Colors\.(\w+)').allMatches(text)) {
        final prev = m.start == 0 ? 0 : text.codeUnitAt(m.start - 1);
        if (_isWordChar(prev)) continue;
        final n = m.group(1)!;
        if (n == 'transparent') continue;
        bad.add('${rel(f)} → Colors.$n');
      }
      // ② `Color(0x…)`：只允许出现在 tokens.dart / theme.dart。
      if (!allowFiles.contains(name(f))) {
        for (final m in RegExp(r'Color\(0x[0-9A-Fa-f]+').allMatches(text)) {
          bad.add('${rel(f)} → ${m.group(0)!}');
        }
      }
    }
    expect(bad, isEmpty,
        reason: '写死色值在另一套主题下会读不清 —— 改用 context.zc.* / 主题色 / tokens.dart：\n'
            '${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-4 搜索入口（结构性断言：相似功能 = 同一实现）
  // ---------------------------------------------------------------------------

  test('UI-4 搜索入口只有一个实现：hintText 以「搜索」开头的输入框只准出现在 search_entry.dart',
      () {
    // 文档 §搜索入口：收起小图标 → 就地展开 → 叉号常驻 → 展开不顶高。
    // 这些行为必须收在 `ui/widgets/search_entry.dart` 一处 —— 各页各写一份
    // 就是「相近功能、相似形态却不一致」的根源（原来日常页 / 关卡表头 / 背包
    // 就是三份不同的实现）。
    final bad = scan(RegExp(r"hintText:\s*'搜索"),
        allowFiles: {'search_entry.dart'});
    expect(bad, isEmpty,
        reason: '搜索框必须走共用控件 SearchEntry（ui/widgets/search_entry.dart）：\n'
            '${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-5 行内图标按钮
  // ---------------------------------------------------------------------------

  test('UI-5 行内图标按钮统一走 zm5IconButton（= 自带 tooltip / 紧凑密度 / 26×26）',
      () {
    // 文档 §图标按钮：紧凑密度、无多余 padding、**必须有 tooltip**（置灰要写原因）、
    // 图标 16~17px。三件事都收在 `ui/widgets/zm5_icon_button.dart` 的
    // `zm5IconButton()` 里（`tooltip` 是**必填参数**，编译期就拦）。
    final bad = scanIdent(RegExp(r'IconButton\('),
        allowFiles: {'zm5_icon_button.dart'});
    expect(bad, isEmpty,
        reason: '裸 IconButton 各写一套 constraints / padding，且容易漏 tooltip —— '
            '改用 zm5IconButton()：\n${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-6 空状态
  // ---------------------------------------------------------------------------

  test('UI-6 空状态只有一个实现：ui/ 下不得出现直接包 Text 的 Center', () {
    // 文档 §列表 / 行 / 空状态：一律走 `EmptyState`（图标 + 说明 + 可选动作）。
    // 各页自己 `Center(child: Text('…'))` 会得到三种不同的字号 / 留白。
    final bad = scan(RegExp(r'Center\(\s*child:\s*Text\('),
        allowFiles: {'empty_state.dart'});
    expect(bad, isEmpty,
        reason: '空状态改用 EmptyState（ui/widgets/empty_state.dart）：\n${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-7 区块标题 / 可折叠区
  // ---------------------------------------------------------------------------

  test('UI-7 折叠区标题只有一个实现：`? 收起 : 展开` 只准出现在 section_header.dart', () {
    // 文档 §区块标题 / 分组：「高级」这类可折叠区**整行可点**，右侧常驻
    // 「展开 / 收起」，全程序同一条带子（原来刷图编辑器 36 高、设置页 38 高、
    // 字号 12.5 / 13 各写一份）。
    final bad = scan(RegExp(r"'\s*收起\s*'\s*:\s*'\s*展开\s*'"),
        allowFiles: {'section_header.dart'});
    expect(bad, isEmpty,
        reason: '折叠区标题必须走 CollapsibleHeader（ui/widgets/section_header.dart）：\n'
            '${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-8 标签行高
  // ---------------------------------------------------------------------------

  test('UI-8 Tab 本体高度统一走 Rows.tab（禁止 Tab(height: <数字>)）', () {
    // 文档 §列表 / 行 / 空状态：`Tab` 28 + 2px 指示条 = 标签行 30（`Rows.tabRow`）。
    // 原来账号页 34、背包 36 / 30、日常页 28 三种高度，同一个程序里三套 tab。
    final bad = scan(RegExp(r'Tab\(\s*height:\s*\d'));
    expect(bad, isEmpty,
        reason: '标签行高度统一走 Rows.tab / Rows.tabRow（ui/tokens.dart）：\n${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-9 紧凑密度：禁止硬编码过宽的弹窗 / 控件
  // ---------------------------------------------------------------------------

  test('UI-9 紧凑密度：不得硬编码 width ≥ 430（过宽弹窗 / 控件）', () {
    // 文档 §紧凑密度：桌面整屏 1200+ dp，确认 / 选择类弹窗拉到 500+ 时左右
    // 全是空白。弹窗内容宽度走 `Density.dialogContentMaxWidth`（420）。
    // 复杂编辑面（刷图编辑器整块工作台）是另一回事 —— 它不是弹窗，不在此列。
    //
    // dialogs.dart / bag_pane.dart / dungeon_editor.dart 已收紧（confirmDangerSteps
    // 改走 Density 令牌，且无其它过宽硬编码），不再豁免；仅 daily_page.dart 里的
    // 刷图编辑器是整块工作台（宽 760，属编辑面而非弹窗），单独放行。
    final bad = scan(RegExp(r'width:\s*(4[3-9]\d|[5-9]\d\d|\d{4,})'),
        allowFiles: {
          'daily_page.dart',
        });
    expect(bad, isEmpty,
        reason: '过宽控件 / 弹窗 —— 收窄到 Density.dialogContentMaxWidth（420）以内：\n'
            '${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-10 字号走令牌（只拦高频的 5 档，不做「禁一切 fontSize 魔数」）
  // ---------------------------------------------------------------------------

  test('UI-10 字号走令牌：ui/ 下禁止 fontSize 硬编码 11 / 11.5 / 12 / 12.5 / 13（白名单 tokens.dart）',
      () {
    // 文档 §设计令牌：字号走 `Zm5Text.*`（ui/tokens.dart）。
    // 只收这 5 个高频值 —— 一次性 / 低频的字面量（10.5 / 13.5 / 14 / 15…）
    // 不在本轮范围（P3：不过度设计），故**只拦这几个具体值**，不是禁一切 fontSize 数字。
    final bad = scan(RegExp(r'fontSize:\s*(?:11(?:\.5)?|12(?:\.5)?|13)[^0-9.]'),
        allowFiles: {'tokens.dart'});
    expect(bad, isEmpty,
        reason: '字号硬编码 —— 改用 Zm5Text.*（ui/tokens.dart）：\n${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-11 详情弹层表格（结构性断言：同名同形态必须同一实现）
  // ---------------------------------------------------------------------------

  test('UI-11 详情弹层表格只有一个实现：ui/ 下除 task_detail_popup.dart 外不得引用 DetailTable', () {
    // 文档 §13：表格只在 ui/widgets/daily/task_detail_popup.dart 渲染
    // （§0.1 / §0.2）。数据模型 DetailTable 在 tasks/ 下（不在 ui/ 扫描范围），
    // 故 ui/ 里出现 DetailTable 字面量 = 在此复制了第二份表格渲染 —— 等宽列 /
    // 表头细线 / 字号令牌 / tones 上色会立刻分叉。扫的是去注释后的代码，
    // 注释里引用该名字不会误伤。
    final bad = scan(RegExp(r'DetailTable'),
        allowFiles: {'task_detail_popup.dart'});
    expect(bad, isEmpty,
        reason: '详情弹层表格必须走唯一实现（ui/widgets/daily/task_detail_popup.dart），'
            '不许在别处复制第二份表格渲染（文档 §13）：$bad');
  });

  // ---------------------------------------------------------------------------
  // UI-12 按钮
  // ---------------------------------------------------------------------------

  test('UI-12 按钮统一走 Zm5Button：ui/ 下禁止裸 FilledButton / TextButton / OutlinedButton', () {
    // 文档 §5.1：按钮只有 `ui/widgets/zm5_button.dart` 一种实现。
    // 例外：`rule_dialog.dart` 里的「品质范围」小色块是**可选档位**（TextButton
    // 只为拿手势与主题字色，不是动作按钮），保留原样（用户 2026-11-09：
    // 不合适的先不改）。
    final bad = scan(
      RegExp(r'\b(FilledButton|TextButton|OutlinedButton|ElevatedButton)\b'),
      allowFiles: {'zm5_button.dart', 'rule_dialog.dart'},
    );
    expect(bad, isEmpty,
        reason: '按钮必须走 Zm5Button（ui/widgets/zm5_button.dart），'
            '不要再用 Material 默认按钮：\n${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-13 开关
  // ---------------------------------------------------------------------------

  test('UI-13 开关统一走 Zm5Switch：ui/ 下禁止裸 Switch / SwitchListTile', () {
    // 文档 §14：开关只有 `ui/widgets/zm5_switch.dart` 一种实现（42×26 自定义
    // 配色；`Zm5SwitchTile` 替代 SwitchListTile）。
    final bad = scan(
      RegExp(r'\bSwitchListTile\(|\bSwitch\(|\bSwitch\.adaptive'),
      allowFiles: {'zm5_switch.dart'},
    );
    expect(bad, isEmpty,
        reason: '开关必须走 Zm5Switch / Zm5SwitchTile'
            '（ui/widgets/zm5_switch.dart）：\n${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-14 下拉框
  // ---------------------------------------------------------------------------

  test('UI-14 下拉框统一走 Zm5Select：ui/ 下禁止原生 DropdownButton 系列', () {
    // 文档 §15：下拉只有 `ui/widgets/zm5_dropdown.dart` 一种实现。
    // 原生 DropdownButton 强制菜单行高 ≥48，和本项目的紧凑行不搭。
    final bad = scan(
      RegExp(
        r'\b(DropdownButton|DropdownButtonFormField|DropdownMenuItem|DropdownMenu)\b',
      ),
      allowFiles: {'zm5_dropdown.dart'},
    );
    expect(bad, isEmpty,
        reason: '下拉框必须走 Zm5Select / Zm5SelectFormField'
            '（ui/widgets/zm5_dropdown.dart）：\n${bad.join('\n')}');
  });

  // ---------------------------------------------------------------------------
  // UI-15 多选框
  // ---------------------------------------------------------------------------

  test('UI-15 多选框统一走 Zm5Checkbox：ui/ 下禁止裸 Checkbox', () {
    // 文档 §17：多选框只有 `ui/widgets/zm5_checkbox.dart` 一种实现
    // （圆角小方框 + 主题色填充；`Zm5CheckRow` = 框 + 标签整行可点）。
    final bad = scan(
      RegExp(r'\bCheckbox\('),
      allowFiles: {'zm5_checkbox.dart'},
    );
    expect(bad, isEmpty,
        reason: '多选框必须走 Zm5Checkbox / Zm5CheckRow'
            '（ui/widgets/zm5_checkbox.dart）：\n${bad.join('\n')}');
  });
}

/// 去掉 `//` 行注释与 `/* */` 块注释（保留换行，字符串里的 `//` 不动）。
String _stripComments(String s) {
  final out = StringBuffer();
  var i = 0;
  var inStr = false;
  var inLine = false;
  var inBlock = false;
  var quote = '';
  while (i < s.length) {
    final c = s[i];
    final n = i + 1 < s.length ? s[i + 1] : '';
    if (inLine) {
      if (c == '\n') {
        inLine = false;
        out.write(c);
      } else {
        out.write(' ');
      }
      i++;
      continue;
    }
    if (inBlock) {
      if (c == '*' && n == '/') {
        out.write('  ');
        i += 2;
        inBlock = false;
        continue;
      }
      out.write(c == '\n' ? '\n' : ' ');
      i++;
      continue;
    }
    if (inStr) {
      out.write(c);
      if (c == r'\' && n.isNotEmpty) {
        out.write(n);
        i += 2;
        continue;
      }
      if (c == quote) inStr = false;
      i++;
      continue;
    }
    if (c == '/' && n == '/') {
      inLine = true;
      out.write('  ');
      i += 2;
      continue;
    }
    if (c == '/' && n == '*') {
      inBlock = true;
      out.write('  ');
      i += 2;
      continue;
    }
    if (c == '"' || c == "'") {
      inStr = true;
      quote = c;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

bool _isWordChar(int c) =>
    (c >= 0x30 && c <= 0x39) || // 0-9
    (c >= 0x41 && c <= 0x5A) || // A-Z
    (c >= 0x61 && c <= 0x7A) || // a-z
    c == 0x5F || // _
    c == 0x24; // $
