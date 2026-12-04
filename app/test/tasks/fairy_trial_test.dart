import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/fairy_trial.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/fairy_trial.dart';
import 'package:zm5/tasks/task.dart';

/// 幻兽试炼（官方「幻兽派遣」）的执行流：
/// **先领 → 判 → 派/刷**，串行（后台开）派一单就收手、并行（后台关）派满。
///
/// 策略口径（2026-10-27 用户拍板）见 `docs/mech/activity.md`。这里只钉死**发什么包**：
/// * 领奖 `getCollectReward {pos}`（免费，领完换一条新任务）；
/// * 派遣 `collect {pos, ids}`；
/// * 刷新 `refreshCollectTask {type: 0}` —— **绝不发 `type: 1`**（花点券）。
const int _nowMs = 1792723655219; // 2026-10-23 09:27 前后，离 0 点还很远。

/// 一条 S（4h，给一级宝石盒）、一条 A（2h，妖元 / 幻之精华）、一条 B（1h，天清气）、
/// 一条 C（0.5h，土灵参）。
final Map<String, Object?> _fairySend = <String, Object?>{
  '1001': <String, Object?>{
    'id': 1001,
    'name': 'S任务',
    'level': 4,
    'cd': 240,
    'rewardId': '8001',
    'condition_1': '190040001_1',
    'condition_2': '1',
  },
  '1002': <String, Object?>{
    'id': 1002,
    'name': 'A任务',
    'level': 3,
    'cd': 120,
    'rewardId': '8002;8003',
    'condition_1': '190040001_1',
    'condition_2': '1',
  },
  '1003': <String, Object?>{
    'id': 1003,
    'name': 'B任务',
    'level': 2,
    'cd': 60,
    'rewardId': '8004',
    'condition_1': '190040001_1',
    'condition_2': '1',
  },
  '1004': <String, Object?>{
    'id': 1004,
    'name': 'C任务',
    'level': 1,
    'cd': 30,
    'rewardId': '8006',
    'condition_1': '190040001_1',
    'condition_2': '1',
  },
};

final Map<String, Object?> _help = <String, Object?>{
  '1': <String, Object?>{
    'stallNum': 3,
    'sendDayNum': 2,
    'refreshDayNum': 2,
    'level': '4;3;2;1',
    'probability': '0.03;0.05;0.13;0.79',
  },
};

final Map<String, Object?> _rewards = <String, Object?>{
  '8001': <String, Object?>{'subType': '101098001,101037001'},
  '8002': <String, Object?>{'subType': '101035001,101037001'},
  '8003': <String, Object?>{'subType': '101035002,101037001'},
  '8004': <String, Object?>{'subType': '101042005,101012001'},
  '8006': <String, Object?>{'subType': '101042001,101012001'},
};

Object? Function(String) _tables() => (t) => switch (t) {
  'FairySend' => _fairySend,
  'FairySendHelp' => _help,
  'Reward' => _rewards,
  _ => null,
};

/// `bag.fairy`：种类 `190040001` 三只（阶 1/2/3）+ 别的种类两只。
Map<String, Object?> _bag() => <String, Object?>{
  'fairy': <String, Object?>{
    'e1': <String, Object?>{'id': '190040001', 'step': 1, 'name': '青龙'},
    'e2': <String, Object?>{'id': '190040001', 'step': 2, 'name': '青龙'},
    'e3': <String, Object?>{'id': '190040001', 'step': 3, 'name': '青龙'},
    'e4': <String, Object?>{'id': '190040002', 'step': 1, 'name': '白虎'},
    'e5': <String, Object?>{'id': '190040002', 'step': 3, 'name': '白虎'},
  },
};

Map<String, Object?> _slot(
  int taskId, {
  String main = '101098001',
  List<String> fairy = const <String>[],
  int expiredTime = 0,
}) => <String, Object?>{
  'id': taskId,
  'reward': <Object?>[
    <String, Object?>{'type': 'item', 'subType': main, 'count': 2},
    <String, Object?>{'type': 'item', 'subType': '101037001', 'count': 4},
  ],
  'fairy': fairy,
  'createTime': _nowMs - 3600 * 1000,
  'expiredTime': expiredTime,
};

/// S 槽（一级宝石盒）、C 槽（土灵参）。
Map<String, Object?> _sSlot({List<String> fairy = const <String>[], int expiredTime = 0}) =>
    _slot(1001, fairy: fairy, expiredTime: expiredTime);
Map<String, Object?> _cSlot({List<String> fairy = const <String>[], int expiredTime = 0}) =>
    _slot(1004, main: '101042001', fairy: fairy, expiredTime: expiredTime);

DailyContext _daily(Map<String, Object?> info) => DailyContext(
  slot: SlotInfo(index: 0),
  serverTime: DateTime.fromMillisecondsSinceEpoch(_nowMs),
  catalog: FunctionOpenCatalog(),
  questMap: const <int, dynamic>{},
  passedLevels: const <int, int>{1: 1},
  monthCardData: null,
  liveness: 0,
  vipLevel: 0,
  rawInfo: info,
  tables: _tables(),
);

class _Server {
  _Server({this.refreshBoard});

  /// 刷新后长这样（默认：换了一批 C）。
  final Map<String, Object?>? refreshBoard;

  final List<String> routes = <String>[];
  final List<Object?> bodies = <Object?>[];

  int _seq = 0;

  Future<Object?> call(String route, Object? body) async {
    routes.add(route);
    bodies.add(body);
    switch (route) {
      case kFairyTrialClaimRoute:
        final pos = '${(body as Map)['pos']}';
        return <String, Object?>{
          'code': 200,
          'fairyCollectData': <String, Object?>{
            pos: _cSlot(),
          },
          'give': <Object?>[
            <String, Object?>{'type': 'item', 'subType': '101098001', 'count': 2},
          ],
        };
      case kFairyTrialCollectRoute:
        final b = body as Map;
        final pos = '${b['pos']}';
        final ids = (b['ids'] as List).cast<String>();
        final taskId = ids.isEmpty ? 1004 : 1001;
        return <String, Object?>{
          'code': 200,
          'fairyCollectData': <String, Object?>{
            pos: _slot(
              taskId,
              main: taskId == 1001 ? '101098001' : '101042001',
              fairy: ids,
              expiredTime: _nowMs + 4 * 3600 * 1000,
            ),
          },
        };
      case kFairyTrialRefreshRoute:
        _seq++;
        return <String, Object?>{
          'code': 200,
          'fairyCollectData':
              refreshBoard ??
              <String, Object?>{'0': _cSlot(), '1': _cSlot(), '2': _cSlot()},
        };
    }
    return <String, Object?>{'code': 200};
  }

  int get refreshCount =>
      routes.where((r) => r == kFairyTrialRefreshRoute).length;
  int get claimCount => routes.where((r) => r == kFairyTrialClaimRoute).length;
  int get collectCount =>
      routes.where((r) => r == kFairyTrialCollectRoute).length;
  int get seq => _seq;
}

Future<(TaskResult, _Server)> _run({
  required Map<String, Object?> info,
  bool? background,
  List<String>? order,
  _Server? server,
  DateTime? serverTime,
  Logger? logger,
}) async {
  final s = server ?? _Server();
  final params = <String, Object?>{
    'rewardPref': <String, Object?>{
      'order': order ?? List<String>.of(kFairyTrialDefaultOrder),
    },
  };
  if (background != null) params['background'] = background;
  final ctx = TaskContext(
    onRequest: s.call,
    log: logger ?? (Logger()..minLevel = LogLevel.error),
    params: params,
    daily: serverTime == null
        ? _daily(info)
        : DailyContext(
            slot: SlotInfo(index: 0),
            serverTime: serverTime,
            catalog: FunctionOpenCatalog(),
            questMap: const <int, dynamic>{},
            passedLevels: const <int, int>{1: 1},
            monthCardData: null,
            liveness: 0,
            vipLevel: 0,
            rawInfo: info,
            tables: _tables(),
          ),
    tables: _tables(),
  );
  final res = await const FairyTrialTask().run(ctx);
  return (res, s);
}

void main() {
  test('先领后派：到点的槽先领（换一条新任务），再派手上最好的一条', () async {
    final info = <String, Object?>{
      'bag': _bag(),
      // 第 1 位到点可领（还占着 e4/e5），第 2 位 S 空闲、第 3 位 C 空闲。
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(fairy: <String>['e4', 'e5'], expiredTime: _nowMs - 1000),
        '1': _sSlot(),
        '2': _cSlot(),
      },
    };
    final (res, server) = await _run(info: info);
    expect(server.routes, <String>[
      kFairyTrialClaimRoute,
      kFairyTrialCollectRoute,
    ]);
    expect((server.bodies.first as Map)['pos'], 0);
    final dispatch = server.bodies.last as Map;
    // 第 2 位的 S 分最高 → 派它；两只幻兽种类不能相同。
    expect(dispatch['pos'], 1);
    final ids = (dispatch['ids'] as List).cast<String>();
    expect(ids, hasLength(2));
    expect(ids.first, 'e1');
    expect(ids.last, isNot('e1'));
    expect(res.ok, isTrue);
    expect(res.message, contains('领取 1 单'));
    expect(res.message, contains('派遣 1 单'));
  });

  test('串行（后台开）：派一单就收手，不把第二次派遣一起用掉', () async {
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(),
        '1': _sSlot(),
        '2': _cSlot(),
      },
    };
    final (res, server) = await _run(info: info, background: true);
    // 两次派遣都在，但这一趟只派一单 —— 留一次等领奖换新任务。
    expect(server.collectCount, 1);
    expect(server.refreshCount, 0);
    expect(res.ok, isTrue);
    expect(res.message, contains('1 单进行中'));
  });

  test('并行（后台关）：剩下的空槽一起派满，两次派遣一次用光', () async {
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(),
        '1': _sSlot(),
        '2': _cSlot(),
      },
    };
    final (res, server) = await _run(info: info, background: false);
    expect(server.collectCount, 2);
    // 第二个位被占用的两只幻兽，不会再分给第二单。
    final first = (server.bodies.first as Map)['ids'] as List;
    final second = (server.bodies.last as Map)['ids'] as List;
    expect(first.toSet().intersection(second.toSet()), isEmpty);
    expect(res.ok, isTrue);
    expect(res.message, contains('派遣 2 单'));
    expect(res.message, contains('2 单进行中'));
  });

  test('棋盘太差 → 先刷新（type: 0，绝不花点券）', () async {
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _cSlot(),
        '1': _cSlot(),
        '2': _cSlot(),
      },
    };
    final server = _Server(
      refreshBoard: <String, Object?>{
        '0': _sSlot(),
        '1': _cSlot(),
        '2': _cSlot(),
      },
    );
    final (res, server2) = await _run(info: info, server: server);
    expect(server2.routes.first, kFairyTrialRefreshRoute);
    expect((server2.bodies.first as Map)['type'], 0);
    expect(server2.refreshCount, greaterThanOrEqualTo(1));
    // 刷到 S 之后就该派了。
    expect(server2.collectCount, 1);
    expect((server2.bodies.last as Map)['pos'], 0);
    expect(res.ok, isTrue);
  });

  test('有单在跑（后台开）→ 什么都不发，只报「N 单进行中」', () async {
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(fairy: <String>['e1', 'e4'], expiredTime: _nowMs + 3600 * 1000),
        '1': _sSlot(),
        '2': _cSlot(),
      },
    };
    final (res, server) = await _run(info: info);
    expect(server.routes, isEmpty);
    expect(res.ok, isTrue);
    expect(res.message, '1 单进行中');
  });

  test('凑不齐幻兽 → 那条任务当没有（S 也一样），报缺什么幻兽', () async {
    final info = <String, Object?>{
      // 只有一只同种类的幻兽，凑不出「不同种类」的第二只。
      'bag': <String, Object?>{
        'fairy': <String, Object?>{
          'e1': <String, Object?>{'id': '190040001', 'step': 3, 'name': '青龙'},
        },
      },
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(),
        '1': _sSlot(),
        '2': _cSlot(),
      },
      'everyDaySetting': <String, Object?>{'fairyRefreshDayNum': 2},
    };
    final (res, server) = await _run(info: info);
    // 刷新次数用完 → 不会靠刷新掩盖过去；S 级也照样不派。
    expect(server.collectCount, 0);
    expect(res.ok, isFalse);
    expect(res.message, contains('缺幻兽'));
    // 说清是哪几个位（日志精简后最多列两条，其余折成「等 N 项」——
    // 见 `fairy_trial.dart` 的 `why.take(2)`）。
    expect(res.message, contains('①S-一级宝石盒'));
    expect(res.message, contains('等 3 项'));
  });

  test('今日派遣次数用完 → 直接报「今日次数已用尽」，不发包', () async {
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(),
        '1': _sSlot(),
        '2': _cSlot(),
      },
      'everyDaySetting': <String, Object?>{'fairySendDayNum': 2},
    };
    final (res, server) = await _run(info: info);
    expect(server.routes, isEmpty);
    expect(res.ok, isFalse);
    expect(res.message, '今日次数已用尽');
  });

  test('临近 0 点跑不完的 S 跳过，但仍把跑得完的 C 派掉（次数不许剩过夜）', () async {
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(), // S = 4 小时，23:00 派出必然跨天 → 跳过
        '1': _cSlot(), // C = 0.5 小时，来得及
        '2': _cSlot(),
      },
      'everyDaySetting': <String, Object?>{'fairyRefreshDayNum': 2},
    };
    final (res, server) = await _run(
      info: info,
      serverTime: DateTime(2026, 10, 23, 23, 0),
    );
    expect(server.collectCount, 1);
    expect((server.bodies.last as Map)['pos'], isNot(0));
    expect(res.ok, isTrue);
  });

  test('全是跑不完的 S → 不派，报「跑不完」并说清是哪条', () async {
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(),
        '1': _sSlot(),
        '2': _sSlot(),
      },
      'everyDaySetting': <String, Object?>{'fairyRefreshDayNum': 2},
    };
    final (res, server) = await _run(
      info: info,
      serverTime: DateTime(2026, 10, 23, 23, 0),
    );
    expect(server.collectCount, 0);
    expect(res.ok, isFalse);
    expect(res.message, contains('跑不完（240 分）'));
  });

  test('奖励全被「不要」→ 不派也不刷（没什么可要的）', () async {
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(),
        '1': _sSlot(),
        '2': _cSlot(),
      },
      'everyDaySetting': <String, Object?>{'fairyRefreshDayNum': 2},
    };
    final (res, server) = await _run(
      info: info,
      // 只留一个棋盘上根本没有的道具 → 每条任务得分都是 0。
      order: <String>['101042004'],
    );
    expect(server.collectCount, 0);
    expect(res.ok, isFalse);
  });

  test('后台关 / 次数用尽 → isFinished 为 true；有可领 / 在跑 → false', () {
    final busy = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(fairy: <String>['e1', 'e4'], expiredTime: _nowMs + 60000),
      },
    };
    expect(fairyTrialFinished(_daily(busy), <String, Object?>{'background': true}), isFalse);

    final claimable = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(fairy: <String>['e1', 'e4'], expiredTime: _nowMs - 1000),
      },
      'everyDaySetting': <String, Object?>{'fairySendDayNum': 2},
    };
    expect(
      fairyTrialFinished(_daily(claimable), <String, Object?>{'background': true}),
      isFalse,
    );

    final done = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': const <String, Object?>{},
      'everyDaySetting': <String, Object?>{'fairySendDayNum': 2},
    };
    expect(fairyTrialFinished(_daily(done), <String, Object?>{'background': true}), isTrue);
    // 后台关 = 「跑一次」，跑完就出队。
    expect(fairyTrialFinished(_daily(busy), <String, Object?>{'background': false}), isTrue);
  });

  test('日志：本盘是哪三条 → 为什么刷 → 刷完是哪三条 → 派的是哪条', () async {
    final logger = Logger()..minLevel = LogLevel.debug;
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _cSlot(),
        '1': _cSlot(),
        '2': _cSlot(),
      },
    };
    final server = _Server(
      refreshBoard: <String, Object?>{
        '0': _sSlot(),
        '1': _cSlot(),
        '2': _cSlot(),
      },
    );
    final (res, _) = await _run(info: info, server: server, logger: logger);
    final lines = logger.recent().map((r) => r.message).join('\n');
    expect(
      lines,
      contains('幻兽试炼：任务 ①C-土灵参 ②C-土灵参 ③C-土灵参'),
    );
    expect(lines, contains('幻兽试炼：最优 C-土灵参 → 刷新'));
    expect(lines, contains('幻兽试炼：任务 ①S-一级宝石盒'));
    expect(lines, contains('幻兽试炼：派遣 ①S-一级宝石盒（'));
    expect(res.ok, isTrue);
  });

  test('只有 1 只幻兽：不烧刷新次数，直接说「配不出任务」', () async {
    final logger = Logger()..minLevel = LogLevel.debug;
    final info = <String, Object?>{
      // 真实案例（瑶瑶号）：`bag.fairy` 里只有 1 只青莲子，凑不出两只不同种类。
      'bag': <String, Object?>{
        'fairy': <String, Object?>{
          'e1': <String, Object?>{'id': '190040001', 'step': 3, 'name': '青龙'},
        },
      },
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(),
        '1': _sSlot(),
        '2': _cSlot(),
      },
    };
    final (res, server) = await _run(info: info, logger: logger);
    // 刷也接不住任何任务 → 一次都不刷（以前会白刷 2 次，日志还只写「刷新 2 次 ✅」）。
    expect(server.refreshCount, 0);
    expect(server.collectCount, 0);
    expect(res.ok, isFalse);
    expect(res.message, contains('缺幻兽'));
    expect(res.message, contains('配不出任务'));
    final lines = logger.recent().map((r) => r.message).join('\n');
    expect(lines, contains('可用幻兽 1 只'));
  });

  test('刷两次还是没有想要的 → 结果与日志都说清，不闷头报 ✅', () async {
    final logger = Logger()..minLevel = LogLevel.debug;
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _cSlot(),
        '1': _cSlot(),
        '2': _cSlot(),
      },
    };
    // 只想要 S（一级宝石盒），盘面与刷新回包全是 C。
    final (res, server) = await _run(
      info: info,
      order: <String>['101098001'],
      logger: logger,
    );
    expect(server.refreshCount, 2);
    expect(server.collectCount, 0);
    expect(res.ok, isFalse);
    expect(res.message, contains('刷新 2 次无可派'));
    expect(res.message, contains('不要'));
    final lines = logger.recent().map((r) => r.message).join('\n');
    expect(lines, contains('，刷新（剩 1 次）'));
    expect(lines, contains('剩 0 次'));
  });

  test('领取也会记一条：领第几位 → 换成了哪条', () async {
    final logger = Logger()..minLevel = LogLevel.debug;
    final info = <String, Object?>{
      'bag': _bag(),
      'fairyCollectData': <String, Object?>{
        '0': _sSlot(fairy: <String>['e4', 'e5'], expiredTime: _nowMs - 1000),
        '1': _sSlot(),
        '2': _cSlot(),
      },
    };
    await _run(info: info, logger: logger);
    final lines = logger.recent().map((r) => r.message).join('\n');
    expect(lines, contains('幻兽试炼：领取 ①S-一级宝石盒 → C-土灵参'));
  });

  test('参数校验：奖励偏好清空 → 弹窗报错', () {
    final ctx = _daily(<String, Object?>{'bag': _bag()});
    expect(
      fairyTrialParamError(<String, Object?>{
        'rewardPref': <String, Object?>{'order': <String>[]},
      }, ctx),
      '至少要留一个奖励',
    );
    expect(
      fairyTrialParamError(<String, Object?>{
        'rewardPref': <String, Object?>{
          'order': <String>['101098001'],
        },
      }, ctx),
      isNull,
    );
  });
}
