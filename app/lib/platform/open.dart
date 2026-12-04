/// 在系统里打开目录 / 文件（A3：平台判断只在这里出现）。
library;

import 'dart:io';

/// 在系统默认浏览器里打开 [url]。失败返回 false，不抛。
Future<bool> openUrl(String url) async {
  try {
    if (Platform.isWindows) {
      // 不走 cmd/start（url 里的 & 会被 cmd 当命令分隔符），rundll32 直连。
      await Process.start('rundll32', ['url.dll,FileProtocolHandler', url]);
    } else if (Platform.isMacOS) {
      await Process.start('open', [url]);
    } else {
      await Process.start('xdg-open', [url]);
    }
    return true;
  } on Object {
    return false;
  }
}

/// 打开 [path]（目录打开文件管理器，文件选中它）。失败返回 false，不抛。
Future<bool> openPath(String path) async {
  try {
    if (Platform.isWindows) {
      // explorer 对目录是打开、对文件是选中；路径统一成反斜杠。
      await Process.start('explorer', [path.replaceAll('/', r'\')]);
    } else if (Platform.isMacOS) {
      await Process.start('open', [path]);
    } else {
      await Process.start('xdg-open', [path]);
    }
    return true;
  } on Object {
    return false;
  }
}
