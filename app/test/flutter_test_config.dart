import 'dart:async';

import 'package:zm5/platform/asset_reader.dart';

/// 跑测试前把全局 assets 读取器接到真实的 `rootBundle`
/// （服务层已不再直接依赖 Flutter，读 assets 走 [assetReader]）。
///
/// **刻意不在这里 `TestWidgetsFlutterBinding.ensureInitialized()`**：那会给所有测试
/// 装上 `flutter_test` 的 `HttpClient` 覆盖（所有请求返回 400），让依赖**真实本地
/// HttpServer** 的测试（`auth/http_session_test`）失效。需要 binding 的测试自己
/// `ensureInitialized()`（读 assets 的测试都已这么做）。
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  installRootBundleAssetReader();
  await testMain();
}
