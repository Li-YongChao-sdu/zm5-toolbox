/// 读取内置 assets 的**可注入**入口（纯 Dart，不依赖 Flutter）。
///
/// 服务层（catalog / gameinfo）要读 `assets/...`，但不该直接 import Flutter
/// （否则单测必须拖起界面环境）。启动时由 `platform/asset_reader.dart` 把它接到
/// Flutter 的 `rootBundle`；测试可替换成内存版。
library;

/// 读一个 assets 路径的文本。
typedef AssetReader = Future<String> Function(String path);

/// 全局读取器。生产在启动时设成 `rootBundle.loadString`；测试可覆盖。
AssetReader? assetReader;

/// 读 assets 文本（未初始化即报错——启动流程应已安装）。
Future<String> readAsset(String path) {
  final r = assetReader;
  if (r == null) {
    throw StateError('assetReader 未初始化（应在启动时安装 rootBundle 读取器）');
  }
  return r(path);
}
