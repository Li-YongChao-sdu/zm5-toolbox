import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/services/save_state.dart';
import 'package:zm5/services/toolbox_session.dart';
import 'package:zm5/services/tongtian_river.dart';
import 'package:zm5/tasks/task.dart';

class _Session implements GameSession {
  @override
  int get uid => 1;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Save implements SaveState {
  @override
  final Map<String, Object?> info = {
    'p1': {'level': 50},
    'tongtianRiver': {},
    'everyDaySetting': <String, Object?>{},
  };
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const target = (name: '目标', tier: 1, level: 50, id: '2_r1', start: 100000);
  for (final scenario in ['success', 'changed', 'timeout', 'stop']) {
    test('抢船 $scenario', () async {
      final save = _Save();
      final calls = <String>[];
      var stopped = scenario == 'stop';
      final task = TaskContext(
        log: Logger(),
        shouldStop: () => stopped,
        onRequest: (route, body) async {
          calls.add(route.split('.').last);
          if (route.endsWith('getEscortList')) {
            return {
              'code': 200, 'serverTime': 200000,
              'list': [{
                'uid': '2_r1', 'goodId': 1001,
                'startTime': scenario == 'changed' ? 90000 : 100000,
                'endTime': 1000000,
                'userdata': {'name': '目标', 'level': 50},
              }],
            };
          }
          if (route.endsWith('beginAttack')) {
            if (scenario == 'timeout') throw StateError('timeout');
            stopped = true; // 停止后，已入场的一局仍需结算。
            return {'code': 200, 'escortData': {'uid': '2_r1'}};
          }
          expect(body, {'targetId': '2_r1', 'win': 1});
          (save.info['everyDaySetting'] as Map)['tongtianRiverRobNum'] = 1;
          return {'code': 200, 'give': <Object>[]};
        },
      );
      final river = TongtianRiver(ToolboxSessionContext(
        task: task, session: _Session(), save: save,
        checkActor: () {}, bindingMatches: () => true,
      ));
      final result = river.rob(target, waitSeconds: 1);
      if (scenario == 'success') {
        expect(await result, contains('剩余 3 次'));
        expect(calls, ['getEscortList', 'beginAttack', 'endAttack']);
      } else {
        await expectLater(result, throwsStateError);
        expect(calls.where((call) => call == 'endAttack'), isEmpty);
        expect(calls.where((call) => call == 'beginAttack').length,
            scenario == 'timeout' ? 1 : 0);
      }
    });
  }
}
