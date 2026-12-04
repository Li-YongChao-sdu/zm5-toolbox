import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:zm5/platform/paths.dart';

/// 数据目录算法（纯函数，单独可测 —— 与 `webview_env.dart` 的 `userDataDirOf` 同风格）。
///
/// **桌面端** = exe 旁边的 `data\`。不能改：`scripts\build.ps1` 每次重建会
/// 「删 `dist\` 里除 `data\` 以外的全部」，数据必须在 exe 旁边才幸存（DEV.md §24）。
///
/// **移动端**不能用 exe 相对路径 —— `Platform.resolvedExecutable` 返回的是系统
/// 解释器 `/system/bin/app_process64`（不是我们的程序），拼出 `/system/bin/data`
/// 落在只读系统分区 → bootstrap 抛 `FileSystemException` → **卡在启动画面**。
/// 必须注入应用私有容器目录（`path_provider` 的 `getApplicationSupportDirectory`）。
void main() {
  test('桌面端：数据目录 = <exe 所在目录>/data（Windows 现有行为）', () {
    final dir = dataDirOf(isDesktop: true, executablePath: r'C:\app\zm5.exe');
    expect(p.basename(dir), 'data');
    expect(p.dirname(dir), p.normalize(r'C:\app'));
  });

  test('桌面端：exe 路径含空格也能算对', () {
    final exe = p.join(r'C:\Program Files', 'zm5', 'zm5.exe');
    final dir = dataDirOf(isDesktop: true, executablePath: exe);
    expect(p.basename(dir), 'data');
    expect(p.dirname(dir), p.normalize(p.join(r'C:\Program Files', 'zm5')));
  });

  test('移动端：数据目录 = <容器目录>/data（不碰 exe 相对路径）', () {
    final dir = dataDirOf(
      isDesktop: false,
      containerPath: '/data/user/0/com.zm5.zm5/files',
    );
    expect(p.basename(dir), 'data');
    // 两边都 normalize：本用例在 Windows 宿主上喂 Unix 风格路径，
    // path 包会保留原样分隔符（/data/...）而 normalize 转成 \data\...，
    // 不归一化会因分隔符不同而误判失败。
    expect(
      p.normalize(p.dirname(dir)),
      p.normalize('/data/user/0/com.zm5.zm5/files'),
    );
  });

  test('参数缺失直接报错，不静默算到错误位置', () {
    expect(() => dataDirOf(isDesktop: true), throwsArgumentError);
    expect(() => dataDirOf(isDesktop: false), throwsArgumentError);
  });
}
