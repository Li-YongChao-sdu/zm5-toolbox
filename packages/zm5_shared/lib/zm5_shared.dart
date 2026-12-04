/// zm5 公共模块。
///
/// 收进来的是「同一份事实被写了两遍」的东西 —— 协议字节格式、路由字典、
/// 副本名表、脱敏名单。**只收这类**：不掺业务流程、不碰网络与 UI、不 import
/// Flutter（`test/architecture_test.dart` 钉住了这条）。
///
/// 依赖方向单向：`zm5_shared` ← `app/`，`zm5_shared` ← `tools/route-sniffer/`，
/// 反向一律不许。
library;

export 'src/game_tables/game_tables.dart';
export 'src/pomelo/pomelo.dart';
export 'src/redact/redact.dart';
export 'src/route_dict/route_dictionary.dart';
