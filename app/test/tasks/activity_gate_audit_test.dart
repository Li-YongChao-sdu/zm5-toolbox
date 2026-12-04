// ignore_for_file: avoid_print -- 审计测试的产物就是这张表，打印是它的用途。
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/daily_registry.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// **活动门控审计**（只读；不联网、只读本地 assets）。
///
/// 用户口径的「今天」固定为 `2026-10-19 12:00`（周一）。逐条打印每个日常任务：
/// type / 标题 / FunctionOpen 名 / 解析到的 Activity id / 结束时间 / 今天是否 active /
/// 引擎给的四态 + 后缀。最后断言：**没有任何任务的「活动已结束」还能执行**。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final cat = FunctionOpenCatalog();
  final engine = ExecutabilityEngine(cat);
  final now = DateTime(2026, 10, 19, 12);

  setUpAll(() async {
    await cat.load();
  });

  test('活动门控审计表 + 「已结束仍可执行」零容忍', () {
    expect(cat.loadFailed, isFalse, reason: cat.loadError ?? '');

    final rows = <String>[];
    final endedButExecutable = <String>[];

    rows.add('type | title | functionOpen | activityId | underTime | active | state');
    for (final entry in dailyTaskRegistry.entries) {
      final info = entry.value();
      final activityId = _resolvedActivityId(cat, info);
      final act = activityId == null ? null : cat.getActivity(activityId);
      final result = engine.evaluate(info, _ctx(cat, now));
      final active = act?.isActive(now);
      rows.add(
        '${info.type} | ${info.title} | ${info.functionOpenName ?? '-'} | '
        '${activityId ?? '-'} | '
        '${act == null ? '-' : (act.showUnderTime.isNotEmpty ? act.showUnderTime : act.underTime)} | '
        '${active == null ? '-' : (active ? '是' : '否')} | '
        '${result.stateWord} · ${result.suffix}',
      );
      if (act != null && act.endedAt(now) && result.executable) {
        endedButExecutable.add('${info.type}（${info.title}）');
      }
    }

    print('=== 活动门控审计（serverTime=$now）===');
    for (final line in rows) {
      print(line);
    }

    expect(
      endedButExecutable,
      isEmpty,
      reason: '活动已结束却仍可执行：${endedButExecutable.join('、')}',
    );

    // 已知配置事实（2026-10-19）：魔龙 2043 / 龙宫 2044 已结束，GM切磋 2054、
    // 快速养成 1950 仍在窗口内。
    final byType = <String, ExecutabilityResult>{
      for (final e in dailyTaskRegistry.entries) e.key: engine.evaluate(e.value(), _ctx(cat, now)),
    };
    expect(byType['challenge_mo_long']!.suffix, '活动已结束');
    expect(byType['dragon_treasure']!.suffix, '活动已结束');
    expect(byType['gm_spar']!.executable, isTrue);
    expect(byType['speed_grow_boss']!.executable, isTrue);
  });
}

/// 与 `FunctionOpenCatalog.checkUnlocked` 同口径（`_effectiveActivityId`）：
/// **`FunctionOpen.activityId` 优先**（活动返场会把 FunctionOpen 指到新一期），
/// 没指向活动时才退回调用方显式声明的 `activityId`。
int? _resolvedActivityId(FunctionOpenCatalog cat, DailyTaskInfo info) {
  final name = info.functionOpenName;
  if (name != null) {
    final fromFo = cat.getFunctionOpen(name)?.activityId ?? 0;
    if (fromFo > 0 && fromFo != 268435455) return fromFo;
  }
  final explicit = info.activityId;
  if (explicit != null && explicit > 0 && explicit != 268435455) return explicit;
  return null;
}

/// 先把 FunctionOpen 的等级 / 副本 / 任务门槛全部判过，让**活动窗**成为第一道拦路虎
/// （否则「需通关…」会盖住「活动已结束」，审计就看不见真实门控了）。
const Map<int, int> _allPassed = <int, int>{
  1: 1,
  2: 1,
  3: 1,
  6: 1,
  12: 1,
  13: 1,
  24: 1,
  28: 1,
  30: 1,
  36: 1,
  42: 1,
  51: 1,
  61: 1,
  67: 1,
  30030: 1,
  30090: 1,
  100091: 1,
  100204: 1,
  300101: 1,
};

const Map<int, dynamic> _allTasksDone = <int, dynamic>{
  1: <String, Object?>{'status': 3},
  1305: <String, Object?>{'status': 3},
  1306: <String, Object?>{'status': 3},
};

DailyContext _ctx(FunctionOpenCatalog cat, DateTime now) => DailyContext(
      slot: SlotInfo(index: 0, roleLevel: 100),
      serverTime: now,
      catalog: cat,
      questMap: _allTasksDone,
      passedLevels: _allPassed,
      monthCardData: null,
      liveness: 0,
    );
