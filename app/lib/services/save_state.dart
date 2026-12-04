// 会话存档镜像导出入口：实现按职责拆到 `save_state/` 子目录。
//
// 本文件保留原路径（`services/save_state.dart`），调用方 import 路径不变；
// 公开符号（`SaveState` / `dailyContextOf`）都由下面这份实现重新导出。
export 'save_state/core.dart';
