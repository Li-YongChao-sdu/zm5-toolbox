import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/save_state.dart';

/// **同步链性能基准** —— 只打印数字，**不断言耗时**（防 flaky）。
///
/// 量的是「一处存档数据变了，通知一次要花多少钱」这条链上的三段：
/// * A 账号列表重建 —— `repos.accounts()`（**已退役**：2026-10-17 起存档变更
///   不再借道账号表，这里留着作对照，看旧路径值多少）；
/// * A2 收一个成功回包 —— 新口径（版本号 +1 + 发通知，**不判断"变了没"**）；
/// * B 页面重算 —— `SaveState.buildContext`（日常页/背包页读镜像后现算）；
/// * C 旧路径的每步落盘 —— `putAccount`（含 `store.save()` 真写文件；已删的投影链）。
///
/// 口径：A/B 的 warm 路径**不碰磁盘**（`accounts()` 从内存里的 store.data 反序列化），
/// 所以 A 的真实含义 = 「内存 JSON → Account 对象 + 贴回元数据」。
/// 跑法：`flutter test test/services/sync_bench_test.dart`。
void main() {
  test('基准：列表重建 / 页面重算 / 旧路径落盘', () async {
    final tmp = Directory.systemTemp.createTempSync('zm5_bench');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on Object {
        /* Windows 偶发占用 */
      }
    });
    final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final repos = JsonRepos(store);
    final log = Logger()..minLevel = LogLevel.error;

    // ---- 造一份"像真机"的数据：10 个账号 × 10 个档（档里有元数据 + 一份方案）----
    for (var i = 0; i < 10; i++) {
      final a = Account(id: 'acc$i', label: '号$i', username: 'u$i');
      for (var s = 0; s < 10; s++) {
        a.ensureSlot(s)
          ..status = 1
          ..roleName = '角色$s'
          ..roleLevel = 60 + s
          ..hasStudent = s.isEven;
      }
      await repos.putAccount(a);
    }

    final sw = Stopwatch();
    int usPerCall(void Function() body, {int n = 1000}) {
      body(); // 预热
      sw.reset();
      sw.start();
      for (var i = 0; i < n; i++) {
        body();
      }
      sw.stop();
      return sw.elapsedMicroseconds ~/ n;
    }

    // ---- A：账号列表重建（**已退役**的旧路径，留作对照；不碰磁盘）----
    var listLen = 0;
    final aUs = usPerCall(() {
      listLen = repos.accounts().length;
    });

    // ---- 整档（一份"像真机"的存档：任务 / 副本 / 背包 / 设置 / 货币）----
    final info = <String, Object?>{
      'serverTime': DateTime(2026, 10, 17, 12).millisecondsSinceEpoch,
      'ticket': 12000,
      'yuanbao': 300,
      'energy': 240,
      'spirit': 88,
      'vip': {'level': 6},
      'p1': {'name': '悟空', 'level': 88},
      'quest': [
        for (var i = 0; i < 60; i++)
          {
            'id': 970000 + i,
            'status': i % 3,
            'progress': {'0': i, '1': i * 2},
          },
      ],
      'everyDaySetting': {
        'leagueDevote': 3,
        'dailyQuestCnt': 5,
        'landformChallengeCnt': 2,
      },
      'everyWeekSetting': {
        'timeEnergy': {'2': 3, '6': 1},
        'arenaSetting': {'week': 4},
      },
      'dungeonTreasure': {'1400200': {'remainCnt': 1}},
      'demonTower': {'count': 3, 'cur': {'layer': 12}},
      'shop': {'301': {'buyCount': 2}},
      'chapter': {
        'dungeon': {
          for (var i = 0; i < 300; i++) '${100000 + i}': {'passNum': 1, 'star': 3},
        },
      },
      'dungeon': {
        for (var i = 0; i < 300; i++)
          '${100000 + i}': {'id': 100000 + i, 'passNum': 1, 'dailyCount': 0},
      },
      'bag': {
        'item': {
          for (var i = 0; i < 200; i++)
            '${310001 + i}': {'id': '${310001 + i}', 'count': i + 1},
        },
        'itemBagMax': 300,
      },
    };

    final entry = <String, Object?>{
      'code': 200,
      'info': info,
    };

    // ---- B：页面重算（读镜像现算 DailyContext）----
    final save = SaveState(const SystemClock(), log: log);
    save.enter(0, entry);
    final bUs = usPerCall(() {
      save.buildContext(
        slotInfo: SlotInfo(index: 0),
        catalog: _EmptyCatalog(),
        hasStudent: false,
      );
    });

    // ---- A2：新口径下「收一个成功回包」的成本（版本号 +1 + 发通知，不判断变更）----
    final save2 = SaveState(const SystemClock(), log: log)..enter(0, entry);
    final emptyResp = <String, Object?>{'code': 200};
    final a2Us = usPerCall(() {
      save2.applyResponse('scene.foo.bar', emptyResp);
    });

    // ---- C：旧路径的每步落盘（已删的投影链：putAccount → store.save 真写文件）----
    final victim = repos.account('acc0')!;
    await repos.putAccount(victim); // 预热一次
    sw.reset();
    sw.start();
    const nC = 200;
    for (var i = 0; i < nC; i++) {
      await repos.putAccount(victim);
    }
    sw.stop();
    final cUs = sw.elapsedMicroseconds ~/ nC;

    // 跑图默认每 200ms 一个包 → 5 次/秒（设在 5 次/秒下的每秒开销 = us × 5）。
    void report(String label, int usPer, {int rate = 5}) {
      final perSecUs = usPer * rate;
      // ignore: avoid_print -- 基准只打印数字（用户要看实数）
      print('[bench] $label: $usPerµs/次  '
          '→ $rate 次/秒时 ${(perSecUs / 1000).toStringAsFixed(2)}ms/秒 '
          '(${(perSecUs / 1000000 * 100).toStringAsFixed(2)}% CPU)');
    }

    // ignore: avoid_print
    print('[bench] 规模：账号 ${repos.accounts().length} 个（读回 $listLen）× 存档 10 档；'
        '整档 quest 60 / dungeon 300 / bag 200');
    report('A 旧路径账号列表重建（repos.accounts，已退役）', aUs);
    report('A2 收一个成功回包（版本号 +1 + 通知）', a2Us);
    report('B 页面重算（SaveState.buildContext，读镜像现算）', bUs);
    report('C 旧路径每步落盘（putAccount → store.save 真写文件）', cUs);
    // ignore: avoid_print
    print('[bench] 新链一次包 = A2 + B = ${((a2Us + bUs) / 1000).toStringAsFixed(3)}ms/次；'
        '旧链同口径还多一段 A（${(aUs / 1000).toStringAsFixed(3)}ms）；'
        'C（已删）单次 ${(cUs / 1000).toStringAsFixed(3)}ms');
  });
}

/// 空功能目录（`buildContext` 要求，业务无关）。
class _EmptyCatalog implements FunctionOpenCatalogBase {
  @override
  Future<void> load() async {}

  @override
  UnlockResult checkUnlocked({
    required String? functionOpenName,
    required int? activityId,
    required int roleLevel,
    required Map<String, dynamic>? monthCardData,
    required DateTime serverTime,
    required Map<int, dynamic>? questMap,
    required Map<int, int>? passedLevels,
    required bool inUnion,
  }) =>
      UnlockResult.success();

  @override
  ActivityEntry? getActivity(int activityId) => null;
}
