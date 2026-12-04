// 仓库根定位工具（测试专用）：不把盘符写死在测试里。
//
// 两个根：
//   * 工作区根（repoRoot）：当前代码所在的那份检出。优先用 scripts\env.ps1 注入的
//     ZM5_ROOT；没有就向上找含 .git 的那一层。
//   * 共享根（sharedRoot）：重依赖与可再生的域数据（toolchain / ref / swf 数据 …）
//     所在的主检出。优先用 ZM5_SHARED（scripts\env.ps1 注入）；没有就回落到工作区根。
//     这样多个并行工作区共用同一份数据，不各自复制。
// 找不到时回落到当前目录 —— 调用方随后按「目录不存在就静默跳过」处理。
import 'dart:io';
import 'package:path/path.dart' as p;

Directory repoRoot() {
  final fromEnv = Platform.environment['ZM5_ROOT'];
  if (fromEnv != null && fromEnv.trim().isNotEmpty) {
    final dir = Directory(fromEnv.trim());
    if (dir.existsSync()) return dir;
  }
  var dir = Directory.current;
  while (true) {
    final gitDir = Directory(p.join(dir.path, '.git'));
    final gitFile = File(p.join(dir.path, '.git'));
    if (gitDir.existsSync() || gitFile.existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) return Directory.current;
    dir = parent;
  }
}

Directory sharedRoot() {
  final fromEnv = Platform.environment['ZM5_SHARED'];
  if (fromEnv != null && fromEnv.trim().isNotEmpty) {
    final dir = Directory(fromEnv.trim());
    if (dir.existsSync()) return dir;
  }
  return repoRoot();
}

/// 共享根下的子目录，如 repoSub('swf/downloads')。
Directory repoSub(String relative) =>
    Directory(p.joinAll([sharedRoot().path, ...relative.split('/')]));
