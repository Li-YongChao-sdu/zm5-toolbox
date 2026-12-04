import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/apprentice_data.dart';
import 'package:zm5/tasks/task.dart';

/// 师徒学艺（修正后 ③）：档位**按师值自动挑**、免费次数用「配置上限 − 存档已用」
/// 判断，**不再**执行时现拉 `getApprenticeshipSimpleData`、也不再手填档位。
///
/// 官方依据：
/// * 挑档 `TSManager.teacherLearnVo`（按 `TeacherLearn` id 升序取首个
///   `likingAll >= myTeacherLikingAll` 的行，`TSManager.as:283-296`）；
/// * 师值 `myTeacherLikingAll` = `master.userdata` 各兄弟 `apprentice[uid].liking` 之和
///   （`TSManager.as:135-165`）；
/// * 上限 `Teacher.learnNum_free` − 存档 `everyDaySetting.personFreeLearnNum`
///   = `remainLearnFreeNum`（`TeacherVo.as:63`）；
/// * 发 `{type:0, id}`（`LearnMediator.as:26-30`）。
void main() {
  final teacherLearn = <String, Object?>{
    '1': <String, Object?>{'id': 1, 'likingAll': '499'},
    '2': <String, Object?>{'id': 2, 'likingAll': '1249'},
    '3': <String, Object?>{'id': 3, 'likingAll': '99999999'},
  };
  final teacher = <String, Object?>{
    '1': <String, Object?>{'id': 1, 'learnNum_free': 1},
  };

  Object? tablesOf(String t) => switch (t) {
        'TeacherLearn' => teacherLearn,
        'Teacher' => teacher,
        _ => null,
      };

  DailyContext dailyOf(Map<String, Object?> everyDay) => DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 1, 1),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        everyDay: everyDay,
      );

  /// 造一个「完整师徒数据」回包：兄弟师值之和 = [likings] 各值相加。
  Map<String, Object?> masterResp(List<int> likings) {
    final userdata = <String, Object?>{};
    final apprentice = <String, Object?>{};
    for (var i = 0; i < likings.length; i++) {
      final uid = 1001 + i;
      userdata['$uid'] = <String, Object?>{'uid': uid};
      apprentice['$uid'] = <String, Object?>{'liking': likings[i]};
    }
    return <String, Object?>{
      'code': 200,
      'my': <String, Object?>{},
      'master': <String, Object?>{'userdata': userdata, 'apprentice': apprentice},
    };
  }

  Future<(TaskResult, List<(String, Object?)>)> run({
    Object? Function(String)? tables,
    Map<String, Object?>? everyDay,
    Object? dataResp,
  }) async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('getApprenticeshipData')) {
          return dataResp ?? masterResp(const <int>[600]);
        }
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      daily: dailyOf(everyDay ?? const <String, Object?>{}),
      tables: tables ?? tablesOf,
    );
    final res = await ApprenticeDataTask().run(ctx);
    return (res, calls);
  }

  test('师值 600 → 挑 id 2；只发「完整数据 + getBuffer」，不再发简单数据', () async {
    final (res, calls) = await run(dataResp: masterResp(const <int>[600]));
    expect(res.ok, isTrue, reason: res.message);
    expect(
      calls.map((c) => c.$1).toList(),
      <String>[
        'scene.apprenticeshipHandler.getApprenticeshipData',
        'scene.apprenticeshipHandler.getBuffer',
      ],
    );
    expect(calls.first.$2, <String, Object?>{});
    expect(calls.last.$2, <String, Object?>{'type': 0, 'id': 2});
  });

  test('师值是各兄弟之和：300+300=600 → id 2', () async {
    final (_, calls) = await run(dataResp: masterResp(const <int>[300, 300]));
    expect(calls.last.$2, <String, Object?>{'type': 0, 'id': 2});
  });

  test('边界：师值 499（含）→ id 1；500 → id 2', () async {
    expect((await run(dataResp: masterResp(const <int>[499]))).$2.last.$2,
        <String, Object?>{'type': 0, 'id': 1});
    expect((await run(dataResp: masterResp(const <int>[500]))).$2.last.$2,
        <String, Object?>{'type': 0, 'id': 2});
  });

  test('师值超过最大档（100000000 > 99999999）→ 失败、不发 getBuffer', () async {
    final (res, calls) = await run(
      dataResp: masterResp(const <int>[100000000]),
    );
    expect(res.ok, isFalse);
    expect(calls.map((c) => c.$1).toList(),
        <String>['scene.apprenticeshipHandler.getApprenticeshipData']);
  });

  test('免费次数用尽（personFreeLearnNum=1，上限 1）→ 不发 getBuffer、算成功', () async {
    final (res, calls) = await run(
      everyDay: const <String, Object?>{'personFreeLearnNum': 1},
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(calls.map((c) => c.$1).toList(),
        <String>['scene.apprenticeshipHandler.getApprenticeshipData']);
  });

  test('缺 Teacher 配置表 → 失败、不发 getBuffer', () async {
    final (res, calls) = await run(
      tables: (t) => t == 'TeacherLearn' ? teacherLearn : null,
    );
    expect(res.ok, isFalse);
    expect(calls.map((c) => c.$1).toList(),
        <String>['scene.apprenticeshipHandler.getApprenticeshipData']);
  });

  test('取不到师徒数据（服务端非 200）→ 失败、不发 getBuffer', () async {
    final (res, calls) = await run(dataResp: <String, Object?>{'code': 500});
    expect(res.ok, isFalse);
    expect(calls.map((c) => c.$1).toList(),
        <String>['scene.apprenticeshipHandler.getApprenticeshipData']);
  });

  test('info 不再暴露手填档位参数', () {
    expect(ApprenticeDataTask().info.params, isEmpty);
  });
}
