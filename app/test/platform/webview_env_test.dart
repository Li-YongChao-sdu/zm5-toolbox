import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:zm5/platform/webview_env.dart';

/// WebView2 的登录态目录**必须**钉在 `<data>/webview2`：
/// 不指定时官方默认位置是 `<exe 所在目录>\<exe 名>.WebView2`，那里是
/// 构建产物区，`scripts/build.ps1` 每次重建整删 —— 登录态会跟着一起没。
void main() {
  test('用户数据目录 = <data>/webview2（跟用户数据走，不跟 exe 走）', () {
    final dir = LoginWebViewEnv.userDataDirOf(r'C:\app\data');
    expect(p.basename(dir), 'webview2');
    expect(p.dirname(dir), p.normalize(r'C:\app\data'));
  });
}
