import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/game/archive.dart';
import 'package:zm5/gameinfo/service.dart';
import 'package:zm5/services/function_open_catalog.dart';

import '../gameinfo/local_config.dart';

late GameInfoService config;
Object? Function(String) outTables() => config.table;

/// 回归（线上）：日常任务被误报「需通关副本 12/3」—— 根因是解锁检查
/// 用错了数据源（`chapter.levelType` 章节福利集合，而非通关记录）。
/// 官方（P0）：`ChapterRoleManager.as:48` / `StartGameCmd.as:84`
/// 把 `chapter.dungeon` / `info.dungeon` 灌进 LevelModelManager，
/// `Unify.checkOpen` 用 `isPassLevel` → `passNum > 0` 判定通关。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    config = await loadLocalConfig();
  });

  group('passedLevelsOf（已通关副本提取）', () {
    test('chapter.dungeon 的 passNum>0 才算出通关', () {
      final info = <String, Object?>{
        'chapter': {
          'dungeon': {
            '12': {'passNum': 1},
            '3': {'passNum': 0},
          },
        },
      };
      final p = passedLevelsOf(info)!;
      expect(p[12], 1);
      expect(p[3], 0);
    });

    test('顶层 dungeon 与 chapter.dungeon 合并；chapter.levelType 不算通关', () {
      final info = <String, Object?>{
        'dungeon': {
          '5': {'passNum': 2},
        },
        'chapter': {
          'levelType': {'1': 1},
          'dungeon': {
            '3': {'passNum': 1},
          },
        },
      };
      final p = passedLevelsOf(info)!;
      expect(p[5], 2);
      expect(p[3], 1);
      expect(p.containsKey(1), isFalse, reason: 'chapter.levelType 不是通关记录');
    });

    test('list 形式（旧结构）也能解析', () {
      final info = <String, Object?>{
        'dungeon': [
          {'id': 12, 'passNum': 1},
          {'id': 13, 'passNum': 0},
        ],
      };
      final p = passedLevelsOf(info)!;
      expect(p[12], 1);
      expect(p[13], 0);
    });

    test('无 info → null（未知）；空 info → 空 map（确实一个没打）', () {
      expect(passedLevelsOf(null), isNull);
      expect(passedLevelsOf(<String, Object?>{}), isEmpty);
    });
  });

  group('execContextOf（服务端数值字段容错，修 String is not int 崩溃）', () {
    test('quest.id / serverTime / liveness / passNum 是字符串也不炸', () {
      final ctx = execContextOf(<String, Object?>{
        'quest': [
          {'id': '1', 'status': 2},
          {'id': '2', 'status': 1},
        ],
        'serverTime': '1790668043317',
        'liveness': '42',
        'chapter': {
          'dungeon': {
            '12': {'passNum': '1'},
          },
        },
        'league': {'leagueId': 'abc'},
        'masterUid': '852463946',
        'everyDaySetting': {
          'leagueDevote': {'1': 1},
        },
      });
      expect(ctx.questMap.keys.toSet(), {1, 2});
      expect(ctx.serverTime.millisecondsSinceEpoch, 1790668043317);
      expect(ctx.liveness, 42);
      expect(ctx.passedLevels?[12], 1);
      expect(ctx.inUnion, isTrue);
      expect(ctx.hasTeacher, isTrue, reason: 'masterUid 非空 = 有师父');
      expect(ctx.everyDay['leagueDevote'], {'1': 1});
    });

    test('无 info / 畸形 quest 不炸', () {
      expect(execContextOf(null).questMap, isEmpty);
      expect(execContextOf(null).passedLevels, isNull);
      expect(
        execContextOf(<String, Object?>{'quest': 'nope'}).questMap,
        isEmpty,
      );
      expect(
        execContextOf(<String, Object?>{
          'quest': [123, null],
        }).questMap,
        isEmpty,
      );
    });
  });

  group('FunctionOpen 解锁（通关副本走 dungeon / passNum）', () {
    late FunctionOpenCatalog cat;

    setUpAll(() async {
      cat = FunctionOpenCatalog();
      await cat.load(liveTables: outTables());
    });

    UnlockResult check({
      required String name,
      required int level,
      Map<int, int>? passed,
      bool inUnion = false,
      Map<int, dynamic> quest = const {
        1: {'status': 3},
      },
    }) => cat.checkUnlocked(
      functionOpenName: name,
      activityId: null,
      roleLevel: level,
      monthCardData: null,
      serverTime: DateTime(2026, 1, 1),
      questMap: quest,
      passedLevels: passed,
      inUnion: inUnion,
    );

    test('union：33 级 + 通关副本 12 → 解锁', () {
      final r = check(name: 'union', level: 33, passed: {12: 1});
      expect(r.unlocked, isTrue, reason: r.reason);
    });

    test('union：在联盟里 → 无视副本/等级直接解锁（官方 override）', () {
      final r = check(name: 'union', level: 1, passed: const {}, inUnion: true);
      expect(r.unlocked, isTrue, reason: r.reason);
    });

    test('union：缺副本 12 记录 → 锁定「需通关「瑶池宫」」（裸 id 已映射成关卡名）', () {
      final r = check(name: 'union', level: 33, passed: {11: 1});
      expect(r.unlocked, isFalse);
      expect(r.reason, contains('需通关「瑶池宫」'));
      expect(r.reason, isNot(contains('12')), reason: '不许出现裸 id');
    });

    test('union：副本 12 记录 passNum=0 → 仍锁定（0 = 没通关）', () {
      final r = check(name: 'union', level: 33, passed: {12: 0});
      expect(r.unlocked, isFalse);
    });

    test('teacherStudent：20 级 + 通关副本 3 → 解锁', () {
      final r = check(name: 'teacherStudent', level: 20, passed: {3: 1});
      expect(r.unlocked, isTrue, reason: r.reason);
    });

    test('teacherStudent：19 级 → 需 20 级（等级问题优先）', () {
      final r = check(name: 'teacherStudent', level: 19, passed: {3: 1});
      expect(r.unlocked, isFalse);
      expect(r.reason, contains('20 级'));
    });

    // 回归 2026-11-09：等级读不到（0）时不许拿 0 去比，也不要编一个「需 55 级」
    // —— 九十多级的号被判「等级不足」，用户看到的原因完全是假的。
    test('等级读不到（roleLevel = 0）→「数据未就绪：读不到角色等级」', () {
      final r = check(name: 'teacherStudent', level: 0, passed: {3: 1});
      expect(r.unlocked, isFalse);
      expect(r.reason, '数据未就绪：读不到角色等级');
    });

    test('任务门控：quest status=3 才算完成（官方 completeDic），status=2 锁定', () {
      final ok = check(
        name: 'teacherStudent',
        level: 33,
        passed: {3: 1},
        quest: const {
          1: {'status': 3},
        },
      );
      expect(ok.unlocked, isTrue, reason: ok.reason);
      final locked = check(
        name: 'teacherStudent',
        level: 33,
        passed: {3: 1},
        quest: const {
          1: {'status': 2},
        },
      );
      expect(locked.unlocked, isFalse);
      expect(locked.reason, contains('需完成任务「天庭之危」'), reason: '裸 id 1 已映射成任务名');
    });

    test('无 entry 数据（passedLevels=null）→ 讲状态（需先登录读存档），不谎报副本', () {
      final r = check(name: 'union', level: 33, passed: null);
      expect(r.unlocked, isFalse);
      expect(r.reason, contains('需先登录读存档'));
      expect(r.reason, isNot(contains('通关副本')));
      expect(r.reason, isNot(contains('请先')), reason: '面向用户的文案不提「怎么操作」');
    });
  });

  group('月卡（monthCard）解锁 —— 日期用官方 getFullDate()（年/月/日，不补零）', () {
    late FunctionOpenCatalog cat;
    setUpAll(() async {
      cat = FunctionOpenCatalog();
      await cat.load(liveTables: outTables());
    });

    final now = DateTime(2026, 10, 11, 12);
    // `expiredTime` 是**毫秒**时间戳（官方 `Game.as` / `DateModelManager.getRemainDay`）。
    final nowMs = now.millisecondsSinceEpoch;

    UnlockResult check(Map<String, dynamic> monthCardData) => cat.checkUnlocked(
      functionOpenName: 'monthCard',
      activityId: null,
      roleLevel: 1,
      monthCardData: monthCardData,
      serverTime: now,
      questMap: const {
        1: {'status': 3},
      },
      passedLevels: const {1: 1},
      inUnion: false,
    );

    test('有效卡且今日未领 → 解锁', () {
      final r = check({
        '1': {
          'expiredTime': nowMs + 86400000,
          'history': {'2026/10/10': true},
        },
      });
      expect(r.unlocked, isTrue, reason: r.reason);
    });

    test('history 含官方「不补零」日期 2026/10/11 → 锁定（今日已领）', () {
      final r = check({
        '1': {
          'expiredTime': nowMs + 86400000,
          'history': {'2026/10/11': true},
        },
      });
      expect(r.unlocked, isFalse);
      expect(r.reason, contains('已领取'));
    });

    test('已过期 → 锁定', () {
      final r = check({
        '1': {'expiredTime': nowMs - 1},
      });
      expect(r.unlocked, isFalse);
    });
  });

  group('活动时间窗 ActivityEntry.isActive（修 DateTime.parse 吞异常）', () {
    // Activity 2066（重阳节·登高采菊）的真实配置值；官方时间串是
    // `YYYY/M/D-HH:MM:SS`（月/日不补零、日期与时间用 `-` 分隔）。
    ActivityEntry make({
      String shelf = '2026/10/9-23:59:59',
      String under = '2026/11/1-23:59:59',
      String weekDay = '0;1;2;3;4;5;6',
    }) => ActivityEntry(
      id: 2066,
      name: '登高采菊',
      shelfTime: shelf,
      underTime: under,
      weekDay: weekDay,
      posName: '',
    );

    test('2026-10-14 在窗内 → true（旧 DateTime.parse 会抛异常判 false）', () {
      expect(make().isActive(DateTime(2026, 10, 14, 12)), isTrue);
    });

    test('窗口外（早于 shelfTime / 晚于 underTime）→ false', () {
      expect(make().isActive(DateTime(2026, 10, 1, 12)), isFalse);
      expect(make().isActive(DateTime(2026, 11, 5, 12)), isFalse);
    });

    test('weekDay 不含当天 → false', () {
      // 2026-10-14 是周三（weekday % 7 = 3）；weekDay 只有 1/2 → 不含。
      expect(
        make(weekDay: '1;2').isActive(DateTime(2026, 10, 14, 12)),
        isFalse,
      );
    });

    test('时间串为空 / -1 / 垃圾串 → false（不猜）', () {
      expect(make(shelf: '').isActive(DateTime(2026, 10, 14, 12)), isFalse);
      expect(make(under: '-1').isActive(DateTime(2026, 10, 14, 12)), isFalse);
      expect(make(shelf: 'abc').isActive(DateTime(2026, 10, 14, 12)), isFalse);
    });

    test('边界：等于结束时间仍开放；结束时间后 1 秒即结束', () {
      final act = make(under: '2026/11/1-23:59:59');
      final end = DateTime(2026, 11, 1, 23, 59, 59);
      expect(act.inDateWindow(end), isTrue, reason: '含端点');
      expect(act.isActive(end), isTrue);
      expect(act.endedAt(end), isFalse);
      expect(act.inDateWindow(end.add(const Duration(seconds: 1))), isFalse);
      expect(act.endedAt(end.add(const Duration(seconds: 1))), isTrue);
      // 等于开始时间也开放
      final start = DateTime(2026, 10, 9, 23, 59, 59);
      expect(act.inDateWindow(start), isTrue);
      expect(act.endedAt(start), isFalse);
    });

    test('showShelfTime / showUnderTime 优先于旧字段', () {
      final act = ActivityEntry(
        id: 1,
        name: 'x',
        shelfTime: '2026/1/1-00:00:00',
        underTime: '2026/12/31-23:59:59',
        showShelfTime: '2026/10/1-00:00:00',
        showUnderTime: '2026/10/18-23:59:59',
        weekDay: '0;1;2;3;4;5;6',
        posName: '',
      );
      expect(act.startAt, DateTime(2026, 10, 1));
      expect(act.endAt, DateTime(2026, 10, 18, 23, 59, 59));
      expect(act.endedAt(DateTime(2026, 10, 19, 12)), isTrue);
    });

    test('endedAt / inDateWindow 在时间串解不出时都不猜', () {
      final bad = make(shelf: 'abc', under: 'abc');
      expect(bad.startAt, isNull);
      expect(bad.endAt, isNull);
      expect(bad.endedAt(DateTime(2026, 10, 14)), isFalse);
      expect(bad.inDateWindow(DateTime(2026, 10, 14)), isFalse);
    });
  });

  group('活动窗口原因文案（checkUnlocked 走 activityId / FunctionOpen.activityId）', () {
    late FunctionOpenCatalog cat;
    setUpAll(() async {
      cat = FunctionOpenCatalog();
      await cat.load(liveTables: outTables());
    });

    UnlockResult at(DateTime now, {String? name, int? id}) => cat.checkUnlocked(
      functionOpenName: name,
      activityId: id,
      roleLevel: 100,
      monthCardData: null,
      serverTime: now,
      // 先过掉等级 / 副本 / 任务门槛，才能验证到活动窗这一段。
      questMap: const {
        1: {'status': 3},
      },
      passedLevels: const {1: 1, 2: 1, 3: 1, 30030: 1},
      inUnion: false,
    );

    test('已过结束时间 → 「活动已结束」', () {
      final r = at(DateTime(2026, 12, 1, 12), id: 2066); // 2066 到 2026-11-1
      expect(r.unlocked, isFalse);
      expect(r.reason, '活动已结束');
    });

    test('还没开始 → 「活动未开放」', () {
      final r = at(DateTime(2026, 10, 1, 12), id: 2066); // 2066 从 2026-10-9 开始
      expect(r.unlocked, isFalse);
      expect(r.reason, '活动未开放');
    });

    test('日期窗口内 + 非开放日 → 「仅周末开放」', () {
      // 230（周末在线奖励）：0;5;6，2019→2119；2026-10-19 是周一。
      final r = at(DateTime(2026, 10, 19, 12), id: 230);
      expect(r.unlocked, isFalse);
      expect(r.reason, '仅周末开放');
    });

    test('FunctionOpen 自带的 activityId 也要用上（moLong → 2043 已结束）', () {
      final r = at(DateTime(2026, 10, 19, 12), name: 'moLong');
      expect(r.unlocked, isFalse);
      expect(r.reason, '活动已结束');
    });

    test('配置整表加载成功时 loadFailed=false', () {
      expect(cat.loadFailed, isFalse);
      expect(cat.loadError, isNull);
    });
  });

  group('weekDay 宽容解析（畸形串不再抛 FormatException）', () {
    test('空串 / 连着的分号 / 空格 / 非数字段都安全', () {
      expect(parseWeekDays(''), isEmpty);
      expect(parseWeekDays(';;;'), isEmpty);
      expect(parseWeekDays('0;1;'), <int>{0, 1});
      expect(parseWeekDays(' 0 ; x ;6 '), <int>{0, 6});
    });

    test('ActivityEntry.isActive 遇到畸形 weekDay 不炸（旧实现 int.parse 会抛）', () {
      final act = ActivityEntry(
        id: 1,
        name: 'x',
        shelfTime: '2026/1/1-00:00:00',
        underTime: '2026/12/31-23:59:59',
        weekDay: '0;;',
        posName: '',
      );
      final sunday = DateTime(2026, 6, 7);
      expect(() => act.isActive(sunday), returnsNormally);
      expect(act.isActive(sunday), isTrue, reason: '0 = 周日');
      expect(act.isActive(DateTime(2026, 6, 8)), isFalse, reason: '周一不在集合里');
    });
  });
}
