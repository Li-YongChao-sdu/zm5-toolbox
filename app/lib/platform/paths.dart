/// 平台相关路径 —— 与 `capability.dart` 一样，是平台判断的收口处（A3）。
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 应用数据目录。
///
/// * Windows/Linux/macOS（桌面）：`<可执行文件目录>/data`（store.json、logs\ 等）
/// * Android/iOS（移动端）：应用私有容器下的 `data`
///
/// **为什么移动端不能用 exe 相对路径**：Android 上 `Platform.resolvedExecutable`
/// 返回的是系统解释器 `/system/bin/app_process64` —— **不是我们的程序**。按「exe
/// 旁边」算会拼出 `/system/bin/data`，落在只读系统分区，bootstrap 抛
/// `FileSystemException`，**App 卡在启动画面**（2026-10-12 实测，见 SETUP-ANDROID.md §9.6）。
/// iOS 更进一步：整个 bundle 只读，同样必须走容器目录。
///
/// 开发阶段不做任何旧位置迁移。
Future<String> dataDir({String? root}) async {
  if (root != null) {
    await Directory(root).create(recursive: true);
    return root;
  }
  final String dir;
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    dir = dataDirOf(isDesktop: true, executablePath: Platform.resolvedExecutable);
  } else {
    // 移动端：应用私有可写目录（Android = /data/user/0/<包名>/files）。
    // 用 Support 而非 Documents：iOS 上前者不进 iCloud 备份，符合「本地产物」语义。
    final container = await getApplicationSupportDirectory();
    dir = dataDirOf(isDesktop: false, containerPath: container.path);
  }
  await Directory(dir).create(recursive: true);
  return dir;
}

/// 数据目录算法（纯函数，单独可测 —— 与 `webview_env.dart` 的 `userDataDirOf` 同风格）。
///
/// * [isDesktop] = true → `<exe 所在目录>/data`，须给 [executablePath]
/// * [isDesktop] = false → `<容器目录>/data`，须给 [containerPath]
///
/// 缺对应入参直接 [ArgumentError] —— **宁可报错也不静默算到错误位置**：
/// 算错 = 写进只读分区 = 启动崩溃，而崩溃点离原因极远，很难查。
String dataDirOf({
  required bool isDesktop,
  String? executablePath,
  String? containerPath,
}) {
  if (isDesktop) {
    final exe = executablePath;
    if (exe == null) {
      throw ArgumentError('桌面端必须提供 executablePath（exe 路径）');
    }
    return p.join(p.dirname(exe), 'data');
  }
  final container = containerPath;
  if (container == null) {
    throw ArgumentError('移动端必须提供 containerPath（应用容器目录）');
  }
  return p.join(container, 'data');
}
