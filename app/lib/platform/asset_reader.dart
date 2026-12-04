import 'package:flutter/services.dart' show rootBundle;

import '../core/asset_reader.dart';

/// 把全局 [assetReader] 接到 Flutter 的 `rootBundle`（启动时调一次）。
void installRootBundleAssetReader() {
  assetReader = rootBundle.loadString;
}
