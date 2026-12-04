import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/multiplayer.dart';
import 'package:zm5/domain/teacher_trial.dart';
import 'package:zm5/protocol/codec.dart';
import 'package:zm5/services/teacher_trial/protocol.dart';
import 'package:zm5/services/teacher_trial/runner.dart';

TeacherTrialConfig config({int times = 2}) => TeacherTrialConfig(
  teacher: const TeacherTrialTarget('teacher', 6),
  student: const TeacherTrialTarget('student', 0),
  times: times,
  intervalSeconds: 0,
);

TeacherTrialPreview snapshot({
  int used = 0,
  int money = 10,
  Object identity = 'same',
}) {
  final teacher = TeacherTrialStatus(
    uid: 1,
    name: '师尊',
    used: used,
    money: money,
    reward: TeacherTrialReward.teacher,
  );
  return TeacherTrialPreview(
    teacher: teacher,
    student: const TeacherTrialStatus(
      uid: 2,
      name: '徒弟',
      used: 0,
      money: 0,
      reward: TeacherTrialReward.student,
    ),
    owner: teacher,
    identity: identity,
  );
}

OnlineCopyInfo instance({
  String id = 'instance',
  List<int> uids = const [1, 2],
}) => OnlineCopyInfo(
  ip: 'test',
  port: 1,
  instId: id,
  password: 'secret',
  dungeonId: teacherTrialDungeon,
  players: [
    for (final uid in uids)
      OnlineCopyPlayer(uid: uid, playerId: uid, name: '', hp: 5, campId: 1),
  ],
);

void main() {
  test('配置拒绝同账号、非法槽位及超过周上限的次数', () {
    expect(
      const TeacherTrialConfig(
        teacher: TeacherTrialTarget('same', 0),
        student: TeacherTrialTarget('same', 1),
      ).validate(),
      isNotNull,
    );
    expect(
      const TeacherTrialConfig(
        teacher: TeacherTrialTarget('a', 8),
        student: TeacherTrialTarget('b', 0),
      ).validate(),
      isNotNull,
    );
    expect(config(times: 19).validate(), isNotNull);
  });
  test('周计数缺键为0，但整周资料、余额及身份未知时拒绝', () {
    expect(
      TeacherTrialStatus.from({
        'uid': '1',
        'teacherMoney': '10',
        'everyWeekSetting': {},
      }, TeacherTrialReward.teacher).used,
      0,
    );
    for (final raw in [
      null,
      {'uid': 1, 'teacherMoney': 10},
      {'uid': 1, 'everyWeekSetting': {}},
      {
        'uid': 1,
        'teacherMoney': 10,
        'everyWeekSetting': {'teacherChallengeWeekNum': 'bad'},
      },
    ]) {
      expect(
        () => TeacherTrialStatus.from(raw, TeacherTrialReward.teacher),
        throwsFormatException,
      );
    }
  });
  test('关系读取明确UID，不用昵称推断', () {
    expect(
      teacherUidOf({
        'data': {
          'master': {'uid': '123'},
        },
      }),
      123,
    );
    expect(
      teacherUidOf({
        'master': {'name': '师尊'},
      }),
      isNull,
    );
  });
  test('只执行实际剩余次数，每局核对券余额及次数', () async {
    var used = 17;
    var money = 10;
    var fights = 0;
    var claims = 0;
    final runner = TeacherTrialRunner(
      read: () async => snapshot(used: used, money: money),
      fight: () async {
        fights++;
      },
      claim: () async {
        claims++;
        used++;
        money += 5;
      },
      sleep: (_) async {},
      shouldStop: () => false,
      note: (_) {},
    );
    final result = await runner.run(config(times: 5));
    expect(result.ok, isTrue);
    expect((fights, claims, result.succeeded), (1, 1, 1));
    expect((result.initialMoney, result.finalMoney), (10, 15));
  });
  test('次数用尽不开房不领奖', () async {
    final runner = TeacherTrialRunner(
      read: () async => snapshot(used: 18),
      fight: () async => fail('不应开房'),
      claim: () async => fail('不应领奖'),
      sleep: (_) async {},
      shouldStop: () => false,
      note: (_) {},
    );
    expect((await runner.run(config())).attempted, 0);
  });
  test('查询后的连接变化不开房', () async {
    final runner = TeacherTrialRunner(
      read: () async => snapshot(identity: 'new'),
      fight: () async => fail('不应开房'),
      claim: () async => fail('不应领奖'),
      sleep: (_) async {},
      shouldStop: () => false,
      note: (_) {},
    );
    final result = await runner.run(config(), expectedIdentity: 'old');
    expect(result.ok, isFalse);
    expect(result.attempted, 0);
  });
  test('结算异常结果未确认，整批停止且不重发', () async {
    var fights = 0;
    var claims = 0;
    final runner = TeacherTrialRunner(
      read: () async => snapshot(),
      fight: () async {
        fights++;
        throw TimeoutException('结算超时');
      },
      claim: () async {
        claims++;
      },
      sleep: (_) async {},
      shouldStop: () => false,
      note: (_) {},
    );
    final result = await runner.run(config());
    expect(result.unconfirmed, isTrue);
    expect((fights, claims, result.succeeded), (1, 0, 0));
  });
  test('领奖回成功但次数或余额未变化，不当作成功也不发下一局', () async {
    var fights = 0;
    var claims = 0;
    final runner = TeacherTrialRunner(
      read: () async => snapshot(),
      fight: () async {
        fights++;
      },
      claim: () async {
        claims++;
      },
      sleep: (_) async {},
      shouldStop: () => false,
      note: (_) {},
    );
    final result = await runner.run(config());
    expect(result.ok, isFalse);
    expect(result.unconfirmed, isTrue);
    expect((fights, claims, result.succeeded), (1, 1, 0));
  });
  test('当前局完成再停止，不开始下一局', () async {
    var used = 0;
    var stopped = false;
    var fights = 0;
    final runner = TeacherTrialRunner(
      read: () async => snapshot(used: used, money: 10 + used),
      fight: () async {
        fights++;
        stopped = true;
      },
      claim: () async {
        used++;
      },
      sleep: (_) async => fail('停止后不等待新局'),
      shouldStop: () => stopped,
      note: (_) {},
    );
    final result = await runner.run(config());
    expect(result.ok, isTrue);
    expect(result.stopped, isTrue);
    expect((fights, result.succeeded), (1, 1));
  });
  test('实例必须一致且只有所选两个不同UID', () {
    validateTrialInstances(instance(), instance(), 1, 2);
    expect(
      () => validateTrialInstances(instance(), instance(id: 'other'), 1, 2),
      throwsStateError,
    );
    expect(
      () => validateTrialInstances(instance(uids: [1, 3]), instance(), 1, 2),
      throwsStateError,
    );
    expect(
      () => validateTrialInstances(instance(uids: [1, 2, 3]), instance(), 1, 2),
      throwsStateError,
    );
  });
  test('请求成功必须有code200，无效或错误回包不放行', () {
    expect(checkedTrialReply({'code': '200'}, '测试'), {'code': '200'});
    for (final raw in [
      null,
      {},
      {'code': 200, 'error': '失败'},
      {'code': 500},
    ]) {
      expect(() => checkedTrialReply(raw, '测试'), throwsStateError);
    }
  });
  test('推送提前到达仍可读取，信封解包且断线后不死等', () async {
    final source = StreamController<Msg>.broadcast(sync: true);
    final inbox = TrialInbox(source.stream);
    source.add(
      const Msg(
        type: 3,
        id: 0,
        route: 'push',
        body: {
          'type': 'onCreateOnlineCopy',
          'message': {'instId': 'first'},
        },
      ),
    );
    expect(await inbox.take('onCreateOnlineCopy'), {'instId': 'first'});
    await source.close();
    await expectLater(inbox.take('onAllLoadComplete'), throwsStateError);
    await inbox.close();
  });
}
