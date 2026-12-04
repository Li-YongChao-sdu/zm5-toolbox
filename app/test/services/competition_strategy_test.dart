import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/protocol/codec.dart';
import 'package:zm5/services/competition_run.dart';

class _Session implements GameSession {
  @override
  Stream<Msg> get pushes => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final pet in [false, true]) {
    test('${pet ? '灵宠乱斗' : '斗神大会'}匹配被拒时保留原因且不发送取消', () async {
      final routes = <String>[];
      final run = CompetitionRun(
        session: _Session(),
        log: Logger(),
        checkActor: () {},
        send: (route, _) async {
          routes.add(route);
          if (route.endsWith('getPetPVPInfo')) {
            return {
              'code': 200,
              'petPvp': {
                '1': {'total': 0},
              },
            };
          }
          return {'code': 500, 'error': '当前不在匹配时间'};
        },
        readInfo: () async => {
          'pvpSeason': {'win': 0, 'fail': 0},
        },
        shouldStop: () => false,
      );
      await expectLater(
        run.run(
          pet: pet,
          strategy: pet
              ? CompetitionStrategy.idleFour
              : CompetitionStrategy.surrenderSeven,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            '原因',
            contains('当前不在匹配时间'),
          ),
        ),
      );
      expect(routes.where((r) => r.endsWith('matchCancel')), isEmpty);
      expect(routes.where((r) => r.endsWith('matchStart')), hasLength(1));
    });
    test('${pet ? '灵宠乱斗' : '斗神大会'}拒绝不属于本玩法的策略', () async {
      var requests = 0;
      final run = CompetitionRun(
        session: _Session(),
        log: Logger(),
        checkActor: () {},
        send: (_, _) async {
          requests++;
          return {};
        },
        readInfo: () async {
          requests++;
          return {};
        },
        shouldStop: () => true,
      );
      await expectLater(
        run.run(
          pet: pet,
          strategy: pet
              ? CompetitionStrategy.surrenderSeven
              : CompetitionStrategy.idleFour,
        ),
        throwsStateError,
      );
      expect(requests, 0);
    });
    test('${pet ? '灵宠乱斗' : '斗神大会'}允许对应策略，停止时不匹配', () async {
      final run = CompetitionRun(
        session: _Session(),
        log: Logger(),
        checkActor: () {},
        send: (_, _) async => throw StateError('Unexpected request'),
        readInfo: () async => throw StateError('Unexpected read'),
        shouldStop: () => true,
      );
      expect(
        await run.run(
          pet: pet,
          strategy: pet
              ? CompetitionStrategy.idleFour
              : CompetitionStrategy.surrenderSeven,
        ),
        0,
      );
    });
  }
}
