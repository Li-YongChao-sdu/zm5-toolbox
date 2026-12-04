import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/tasks/service/dangerous_routes.dart';

/// 危险判定：路由名 + **参数级**（同一按钮选花钱档）。
void main() {
  Plan planWith({required String type, Map<String, Object?> params = const {}}) =>
      Plan(
        id: 'p',
        name: 'P',
        steps: <PlanStep>[
          PlanStep(taskType: type, params: Map<String, Object?>.from(params)),
        ],
      );

  test('联盟贡献不再有参数级危险（点券档已删除）', () {
    final hits = dangerousStepsOf(
      planWith(type: 'union_devote', params: <String, Object?>{'devoteId': 2}),
      spendTicket: const <String>{},
      irreversible: const <String>{},
    );
    expect(hits, isEmpty);
  });

  test('联盟贡献选「灵魂档」→ 不危险', () {
    final hits = dangerousStepsOf(
      planWith(type: 'union_devote', params: <String, Object?>{'devoteId': 1}),
      spendTicket: const <String>{},
      irreversible: const <String>{},
    );
    expect(hits, isEmpty);
  });
}
