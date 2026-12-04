import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../gameinfo/repo_root.dart';

/// `dist\android\run.bat` 的源头是 `scripts\android-dist\run.ps1`（构建时整份拷进
/// `dist\android\`）。PowerShell 5.1 在 `$ErrorActionPreference = 'Stop'` 下会把
/// native 程序的 **stderr 任何一行** 当成致命错误：adb 冷启动时往 stderr 打的
/// "daemon not running; starting now" 就足以让双击 run.bat 立刻失败
/// （2026-10-19 修过：机器刚开机 / 重启后必然复现，第二次跑反而可能正常）。
///
/// 所以 native 工具（adb / emulator）一律走 `Invoke-Native`：它临时把「出错即停」
/// 降级、收下 stdout+stderr、返回退出码，由调用方自己判断成败。
void main() {
  final script = File(
    p.join(repoRoot().path, 'scripts', 'android-dist', 'run.ps1'),
  );

  test('安卓启动器模板存在', () {
    expect(
      script.existsSync(),
      isTrue,
      reason: '缺 scripts\\android-dist\\run.ps1（dist\\android\\ 由它生成）',
    );
  });

  test('native 调用不得直连 adb / emulator（stderr 会把脚本打死）', () {
    expect(script.existsSync(), isTrue);
    final lines = script.readAsLinesSync();
    expect(
      lines.join('\n'),
      contains('function Invoke-Native'),
      reason: '缺 Invoke-Native 包装函数',
    );

    // 直接 `& $adb ...` / `& $emuExe ...` 一律算违规。
    final directCall = RegExp(r'^\s*&\s*\$(adb|emuExe)\b');
    final offenders = <String>[
      for (var i = 0; i < lines.length; i++)
        if (directCall.hasMatch(lines[i])) '${i + 1}: ${lines[i].trim()}',
    ];
    expect(
      offenders,
      isEmpty,
      reason: '这些行会因 adb 的 stderr 中止脚本，改为 Invoke-Native：\n'
          '${offenders.join('\n')}',
    );
  });
}
