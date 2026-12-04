import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/tasks/apprentice_lesson.dart';
import 'package:zm5/tasks/task.dart';

/// 师徒授课（批次 2 #8，**核对**）：官方 `TeachMediator.btnSure` →
/// `proxy.teach({})` → `scene.apprenticeshipHandler.giveLessons {}`
/// （**空 body**，`TeachMediator.as:26`）。无偏差 → 保持现有。
void main() {
  test('giveLessons 空 body', () async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
    );
    final res = await ApprenticeLessonTask().run(ctx);
    expect(res.ok, isTrue, reason: res.message);
    expect(calls.single.$1, 'scene.apprenticeshipHandler.giveLessons');
    expect(calls.single.$2, <String, Object?>{});
  });
}
