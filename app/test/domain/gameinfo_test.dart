import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/gameinfo.dart';

/// `domain/gameinfo.dart`：配置表更新的进度 / 状态值对象（纯数据）。
///
/// 原 `services/gameinfo_status.dart` 门面已删 —— 类型下沉 `domain/` 后，UI 直接
/// import `domain/gameinfo.dart`（A7）。
void main() {
  test('GameInfoUpdate / GameInfoStage 可用（纯数据）', () {
    const u = GameInfoUpdate();
    expect(u.stage, GameInfoStage.idle);
    expect(u.busy, isFalse);
    expect(u.failed, isFalse);
    expect(
      const GameInfoUpdate(stage: GameInfoStage.downloading, fraction: 0.5).busy,
      isTrue,
    );
  });

  test('GameInfoState 可用（toJson/fromJson 往返）', () {
    final s = GameInfoState(
      version: '4750',
      display: 'V47.5',
      resourceDate: '20261016',
      swfName: 'v4750.swf',
      fetchedAt: DateTime(2026, 10, 16),
    );
    expect(s.display, 'V47.5');
    expect(GameInfoState.fromJson(s.toJson())?.version, '4750');
  });
}
