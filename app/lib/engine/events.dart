import 'dart:async';

import '../domain/run_events.dart';

/// 引擎事件类型（`RunPhase` / `EngineEvent`）已下移到 `domain/run_events.dart` ——
/// 它们是**纯数据**（被 UI 与 services 读），按 DEV.md §3.1 放到最底层合适。
/// 这里 re-export 保持既有调用方（`engine/`、`services/`、`test/`）零改动；
/// UI 侧改从 `domain/run_events.dart` 引用即可不 import `engine/`。
export '../domain/run_events.dart';

/// 引擎事件总线（广播流，多个 UI 页面可同时订阅）。
///
/// 不是框架：就是一个 `StreamController.broadcast()`。
class EngineEvents {
  final StreamController<EngineEvent> _c =
      StreamController<EngineEvent>.broadcast();

  Stream<EngineEvent> get stream => _c.stream;

  void emit(EngineEvent e) {
    if (!_c.isClosed) _c.add(e);
  }

  Future<void> close() async {
    await _c.close();
  }
}
